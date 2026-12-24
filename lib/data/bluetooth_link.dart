import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BluetoothPhone {
  final Peripheral peripheral;
  final String id;
  final String name;
  final int rssi;
  const BluetoothPhone({required this.peripheral, required this.id, required this.name, required this.rssi});
}

typedef PhoneCommandHandler = Future<Map<String, dynamic>> Function(Map<String, dynamic> command);

class _MediaUpload {
  final String address;
  final String mime;
  final String caption;
  final String fileName;
  final int expectedLength;
  final BytesBuilder bytes = BytesBuilder(copy: false);
  _MediaUpload({required this.address, required this.mime, required this.caption, required this.fileName, required this.expectedLength});
}

class _FrameAssembly {
  final int total;
  final List<Uint8List?> parts;
  _FrameAssembly(this.total) : parts = List<Uint8List?>.filled(total, null);
}

class BluetoothLink extends ChangeNotifier {
  BluetoothLink._() {
    _central.discovered.listen(_onDiscovered);
    _central.characteristicNotified.listen(_onNotification);
    _central.connectionStateChanged.listen((event) {
      if (_peripheralDevice?.uuid == event.peripheral.uuid && event.state == ConnectionState.disconnected) {
        _clearClientConnection();
      }
    });
    _peripheral.characteristicWriteRequested.listen(_onPhoneWrite);
  }

  static final BluetoothLink instance = BluetoothLink._();
  static final UUID _serviceUuid = UUID.fromString('89f0b4d2-8d3c-4f66-9f4d-10a81234a001');
  static final UUID _dataUuid = UUID.fromString('89f0b4d2-8d3c-4f66-9f4d-10a81234a002');

  final CentralManager _central = CentralManager();
  final PeripheralManager _peripheral = PeripheralManager();
  final Map<String, BluetoothPhone> _devices = {};
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  final Map<int, _FrameAssembly> _frames = {};
  final Map<int, _FrameAssembly> _writeFrames = {};
  final Map<String, _MediaUpload> _uploads = {};
  final StreamController<Map<String, dynamic>> _events = StreamController<Map<String, dynamic>>.broadcast();

  GATTCharacteristic? _phoneDataCharacteristic;
  GATTCharacteristic? _clientDataCharacteristic;
  Peripheral? _peripheralDevice;
  Central? _activeCentral;
  PhoneCommandHandler? _phoneCommandHandler;
  String? _phonePin;
  DateTime? _phonePinExpiry;
  String? _phoneToken;
  String? _remoteToken;
  bool _phoneAdvertising = false;
  bool _scanning = false;
  bool _connected = false;
  bool _paired = false;
  int _requestCounter = 0;
  int _frameCounter = 0;
  int _writeFrameCounter = 0;

  bool get isPhoneAdvertising => _phoneAdvertising;
  bool get isScanning => _scanning;
  bool get isConnected => _connected;
  bool get isPaired => _paired;
  String? get pairingCode => _phonePin;
  List<BluetoothPhone> get devices => _devices.values.toList()..sort((a, b) => b.rssi.compareTo(a.rssi));
  Stream<Map<String, dynamic>> get events => _events.stream;

  String _randomHex(int byteCount) {
    final random = Random.secure();
    return List<int>.generate(byteCount, (_) => random.nextInt(256))
        .map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> startPhone({required PhoneCommandHandler onCommand}) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      throw UnsupportedError('La liaison téléphone est disponible sur Android et iPhone.');
    }
    _phoneCommandHandler = onCommand;
    if (_phoneAdvertising) {
      notifyListeners();
      return;
    }
    if (Platform.isAndroid && !await _peripheral.authorize()) {
      throw StateError('Autorisation Bluetooth refusée.');
    }

    final prefs = await SharedPreferences.getInstance();
    _phoneToken = prefs.getString('pyramid_ble_phone_token');
    _phonePin = (10000000 + Random.secure().nextInt(90000000)).toString();
    _phonePinExpiry = DateTime.now().add(const Duration(minutes: 5));

    final characteristic = GATTCharacteristic.mutable(
      uuid: _dataUuid,
      properties: const [GATTCharacteristicProperty.write, GATTCharacteristicProperty.notify],
      permissions: const [GATTCharacteristicPermission.writeEncrypted],
      descriptors: const [],
    );
    final service = GATTService(
      uuid: _serviceUuid,
      isPrimary: true,
      includedServices: const [],
      characteristics: [characteristic],
    );

    await _peripheral.removeAllServices();
    await _peripheral.addService(service);
    _phoneDataCharacteristic = characteristic;
    await _peripheral.startAdvertising(Advertisement(
      name: Platform.isIOS ? null : 'StrasseMessages',
      serviceUUIDs: [_serviceUuid],
    ));
    _phoneAdvertising = true;
    notifyListeners();
  }

  Future<void> stopPhone() async {
    if (!_phoneAdvertising) return;
    await _peripheral.stopAdvertising();
    await _peripheral.removeAllServices();
    _phoneAdvertising = false;
    _phonePin = null;
    _phonePinExpiry = null;
    _activeCentral = null;
    _uploads.clear();
    notifyListeners();
  }

  Future<void> startScan() async {
    if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
      throw UnsupportedError('La recherche d’un téléphone est disponible sur Windows.');
    }
    _devices.clear();
    _scanning = true;
    notifyListeners();
    try {
      await _central.startDiscovery(serviceUUIDs: [_serviceUuid]);
    } catch (_) {
      _scanning = false;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> stopScan() async {
    if (!_scanning) return;
    await _central.stopDiscovery();
    _scanning = false;
    notifyListeners();
  }

  void _onDiscovered(DiscoveredEventArgs event) {
    final id = event.peripheral.uuid.toString();
    final name = event.advertisement.name?.trim();
    _devices[id] = BluetoothPhone(
      peripheral: event.peripheral,
      id: id,
      name: name == null || name.isEmpty ? 'Téléphone détecté' : name,
      rssi: event.rssi,
    );
    notifyListeners();
  }

  Future<void> connectTo(BluetoothPhone phone) async {
    await stopScan();
    await disconnect();
    _peripheralDevice = phone.peripheral;
    await _central.connect(phone.peripheral);
    final services = await _central.discoverGATT(phone.peripheral);
    GATTCharacteristic? characteristic;
    for (final service in services) {
      if (service.uuid != _serviceUuid) continue;
      for (final item in service.characteristics) {
        if (item.uuid == _dataUuid) {
          characteristic = item;
          break;
        }
      }
    }
    if (characteristic == null) {
      await _central.disconnect(phone.peripheral);
      _peripheralDevice = null;
      throw StateError('Le service StrasseMessages est introuvable sur ce téléphone.');
    }

    _clientDataCharacteristic = characteristic;
    await _central.setCharacteristicNotifyState(phone.peripheral, characteristic, state: true);
    _connected = true;
    _paired = false;

    final prefs = await SharedPreferences.getInstance();
    _remoteToken = prefs.getString('pyramid_ble_remote_token');
    if (_remoteToken != null) {
      try {
        final response = await _request({'type': 'auth', 'token': _remoteToken}, timeout: const Duration(seconds: 8));
        _paired = response['ok'] == true;
      } catch (_) {
        _paired = false;
      }
    }
    notifyListeners();
    if (_paired) {
      try {
        await request({'type': 'syncRecent'});
      } catch (_) {}
    }
  }

  Future<void> pairWithCode(String pin) async {
    if (!_connected) throw StateError('Connectez d’abord le téléphone.');
    final response = await _request({'type': 'pair', 'pin': pin.trim()}, timeout: const Duration(seconds: 12));
    if (response['ok'] != true || response['token'] is! String) {
      throw StateError(response['error'] as String? ?? 'Code de liaison incorrect ou expiré.');
    }
    _remoteToken = response['token'] as String;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pyramid_ble_remote_token', _remoteToken!);
    final authenticated = await _request({'type': 'auth', 'token': _remoteToken});
    if (authenticated['ok'] != true) {
      await prefs.remove('pyramid_ble_remote_token');
      _remoteToken = null;
      throw StateError('L’association Bluetooth n’a pas pu être validée.');
    }
    _paired = true;
    notifyListeners();
    await request({'type': 'syncRecent'});
  }

  Future<void> disconnect() async {
    final peripheral = _peripheralDevice;
    if (peripheral != null) {
      try {
        if (_clientDataCharacteristic != null) {
          await _central.setCharacteristicNotifyState(peripheral, _clientDataCharacteristic!, state: false);
        }
      } catch (_) {}
      try {
        await _central.disconnect(peripheral);
      } catch (_) {}
    }
    _clearClientConnection();
  }

  Future<void> forgetPhone() async {
    await disconnect();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pyramid_ble_remote_token');
    _remoteToken = null;
    _paired = false;
    notifyListeners();
  }

  void _clearClientConnection() {
    _peripheralDevice = null;
    _clientDataCharacteristic = null;
    _connected = false;
    _paired = false;
    for (final entry in _pending.values) {
      if (!entry.isCompleted) entry.completeError(StateError('La connexion Bluetooth a été interrompue.'));
    }
    _pending.clear();
    notifyListeners();
  }

  Future<Map<String, dynamic>> request(Map<String, dynamic> command) async {
    if (!_connected || !_paired || _remoteToken == null) {
      throw StateError('Aucun téléphone associé n’est connecté.');
    }
    return _request({...command, 'token': _remoteToken});
  }

  Future<Map<String, dynamic>> _request(Map<String, dynamic> command, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final peripheral = _peripheralDevice;
    final characteristic = _clientDataCharacteristic;
    if (peripheral == null || characteristic == null) throw StateError('Aucun téléphone connecté.');

    final id = '${DateTime.now().microsecondsSinceEpoch}-${_requestCounter++}';
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    try {
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode({...command, 'requestId': id})));
      final maximum = await _central.getMaximumWriteLength(
        peripheral,
        type: GATTCharacteristicWriteType.withResponse,
      );
      final chunkSize = max(1, maximum - 9);
      final total = (bytes.length / chunkSize).ceil();
      if (total > 65535) throw StateError('Commande Bluetooth trop volumineuse.');
      final frameId = _writeFrameCounter++ & 0xffff;
      for (var part = 0; part < total; part++) {
        final start = part * chunkSize;
        final end = min(start + chunkSize, bytes.length);
        final packet = Uint8List(9 + end - start);
        packet[0] = 0x50;
        packet[1] = 0x4d;
        packet[2] = 0x57;
        packet[3] = (frameId >> 8) & 0xff;
        packet[4] = frameId & 0xff;
        packet[5] = (part >> 8) & 0xff;
        packet[6] = part & 0xff;
        packet[7] = (total >> 8) & 0xff;
        packet[8] = total & 0xff;
        packet.setRange(9, packet.length, bytes, start);
        await _central.writeCharacteristic(
          peripheral,
          characteristic,
          value: packet,
          type: GATTCharacteristicWriteType.withResponse,
        );
      }
      return await completer.future.timeout(timeout);
    } finally {
      _pending.remove(id);
    }
  }

  Future<void> sendText(String address, String body) async {
    final result = await request({'type': 'sendText', 'address': address, 'body': body});
    if (result['ok'] != true) {
      throw StateError(result['error'] as String? ?? 'Le téléphone n’a pas accepté le SMS.');
    }
  }

  Future<void> sendMediaFile({
    required String address,
    required String path,
    required String mime,
    required String caption,
  }) async {
    final file = File(path);
    if (!await file.exists()) throw StateError('Le fichier à envoyer est introuvable.');
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > 160 * 1024) {
      throw StateError('La pièce jointe doit peser entre 1 octet et 160 Ko pour le transfert Bluetooth.');
    }

    final transferId = _randomHex(8);
    await request({
      'type': 'mediaStart',
      'transferId': transferId,
      'address': address,
      'mime': mime,
      'caption': caption,
      'fileName': file.uri.pathSegments.isEmpty ? 'media.bin' : file.uri.pathSegments.last,
      'length': bytes.length,
    });

    const chunkLength = 220;
    for (var offset = 0; offset < bytes.length; offset += chunkLength) {
      final end = min(offset + chunkLength, bytes.length);
      await request({
        'type': 'mediaChunk',
        'transferId': transferId,
        'data': base64Encode(bytes.sublist(offset, end)),
      });
    }
    final result = await request({'type': 'mediaFinish', 'transferId': transferId});
    if (result['ok'] != true) {
      throw StateError(result['error'] as String? ?? 'Le téléphone n’a pas accepté le MMS.');
    }
  }

  Uint8List? _collectWriteFragment(Uint8List bytes) {
    if (bytes.length < 9 || bytes[0] != 0x50 || bytes[1] != 0x4d || bytes[2] != 0x57) {
      return null;
    }
    final id = (bytes[3] << 8) | bytes[4];
    final part = (bytes[5] << 8) | bytes[6];
    final total = (bytes[7] << 8) | bytes[8];
    if (total == 0 || part >= total) return null;
    final frame = _writeFrames.putIfAbsent(id, () => _FrameAssembly(total));
    if (frame.total != total) {
      _writeFrames.remove(id);
      return null;
    }
    frame.parts[part] = Uint8List.fromList(bytes.sublist(9));
    if (frame.parts.any((item) => item == null)) return null;
    _writeFrames.remove(id);
    final builder = BytesBuilder(copy: false);
    for (final item in frame.parts) {
      builder.add(item!);
    }
    return builder.takeBytes();
  }

  Future<void> _onPhoneWrite(GATTCharacteristicWriteRequestedEventArgs event) async {
    if (!_phoneAdvertising || _phoneDataCharacteristic == null || event.characteristic.uuid != _dataUuid) return;
    Map<String, dynamic>? data;
    try {
      await _peripheral.respondWriteRequest(event.request);
      final bytes = _collectWriteFragment(event.request.value);
      if (bytes == null) return;
      final command = jsonDecode(utf8.decode(bytes));
      if (command is! Map) return;
      data = Map<String, dynamic>.from(command);
      final requestId = data['requestId']?.toString();
      if (requestId == null) return;
      _activeCentral = event.central;
      final response = await _handlePhoneCommand(data);
      await _notifyJson(event.central, {'requestId': requestId, ...response});
    } catch (error) {
      final requestId = data?['requestId']?.toString();
      if (requestId != null) {
        try {
          await _notifyJson(event.central, {'requestId': requestId, 'ok': false, 'error': error.toString()});
        } catch (_) {}
      }
    }
  }

  Future<Map<String, dynamic>> _handlePhoneCommand(Map<String, dynamic> command) async {
    final type = command['type'];
    if (type == 'pair') {
      final pin = command['pin']?.toString();
      if (_phonePin == null || _phonePinExpiry == null ||
          DateTime.now().isAfter(_phonePinExpiry!) || pin != _phonePin) {
        return {'ok': false, 'error': 'Code de liaison incorrect ou expiré.'};
      }
      final token = _randomHex(32);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('pyramid_ble_phone_token', token);
      _phoneToken = token;
      _phonePin = null;
      _phonePinExpiry = null;
      return {'ok': true, 'token': token};
    }

    if (type == 'auth') {
      final token = command['token']?.toString();
      final valid = _phoneToken != null && _constantTimeEquals(token, _phoneToken);
      return {'ok': valid};
    }

    if (_phoneToken == null || !_constantTimeEquals(command['token']?.toString(), _phoneToken)) {
      return {'ok': false, 'error': 'Cet ordinateur n’est pas associé.'};
    }

    if (type == 'mediaStart') {
      final id = command['transferId']?.toString();
      final address = command['address']?.toString();
      final mime = command['mime']?.toString();
      final length = command['length'];
      if (id == null || address == null || mime == null || length is! int || length < 1 || length > 160 * 1024) {
        return {'ok': false, 'error': 'Informations de pièce jointe invalides.'};
      }
      _uploads[id] = _MediaUpload(
        address: address,
        mime: mime,
        caption: command['caption']?.toString() ?? '',
        fileName: command['fileName']?.toString() ?? 'media.bin',
        expectedLength: length,
      );
      return {'ok': true};
    }

    if (type == 'mediaChunk') {
      final id = command['transferId']?.toString();
      final upload = id == null ? null : _uploads[id];
      if (upload == null) return {'ok': false, 'error': 'Transfert introuvable.'};
      final encoded = command['data']?.toString();
      if (encoded == null) return {'ok': false, 'error': 'Bloc de données manquant.'};
      final chunk = base64Decode(encoded);
      if (upload.bytes.length + chunk.length > upload.expectedLength) {
        _uploads.remove(id);
        return {'ok': false, 'error': 'Taille de pièce jointe incorrecte.'};
      }
      upload.bytes.add(chunk);
      return {'ok': true};
    }

    if (type == 'mediaFinish') {
      final id = command['transferId']?.toString();
      final upload = id == null ? null : _uploads.remove(id);
      if (upload == null || upload.bytes.length != upload.expectedLength) {
        return {'ok': false, 'error': 'La pièce jointe reçue est incomplète.'};
      }
      final directory = await getApplicationDocumentsDirectory();
      final mediaDirectory = Directory('${directory.path}/windows_relay_media');
      await mediaDirectory.create(recursive: true);
      final safeName = upload.fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final file = File('${mediaDirectory.path}/${_randomHex(6)}_$safeName');
      await file.writeAsBytes(upload.bytes.takeBytes(), flush: true);
      final handler = _phoneCommandHandler;
      if (handler == null) return {'ok': false, 'error': 'Moteur de messagerie indisponible.'};
      return handler({
        'type': 'sendMedia',
        'address': upload.address,
        'path': file.path,
        'mime': upload.mime,
        'caption': upload.caption,
      });
    }

    final handler = _phoneCommandHandler;
    if (handler == null) return {'ok': false, 'error': 'Moteur de messagerie indisponible.'};
    return handler(command);
  }

  bool _constantTimeEquals(String? left, String? right) {
    if (left == null || right == null || left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < right.length; index++) {
      difference |= left.codeUnitAt(index) ^ right.codeUnitAt(index);
    }
    return difference == 0;
  }

  Future<void> _notifyJson(Central central, Map<String, dynamic> value) async {
    final characteristic = _phoneDataCharacteristic;
    if (characteristic == null) return;
    final bytes = utf8.encode(jsonEncode(value));
    final maximum = await _peripheral.getMaximumNotifyLength(central);
    final chunkSize = max(1, maximum - 9);
    final total = (bytes.length / chunkSize).ceil();
    if (total > 65535) throw StateError('Réponse Bluetooth trop volumineuse.');
    final id = _frameCounter++ & 0xffff;
    for (var part = 0; part < total; part++) {
      final start = part * chunkSize;
      final end = min(start + chunkSize, bytes.length);
      final packet = Uint8List(9 + end - start);
      packet[0] = 0x50;
      packet[1] = 0x4d;
      packet[2] = 0x4e;
      packet[3] = (id >> 8) & 0xff;
      packet[4] = id & 0xff;
      packet[5] = (part >> 8) & 0xff;
      packet[6] = part & 0xff;
      packet[7] = (total >> 8) & 0xff;
      packet[8] = total & 0xff;
      packet.setRange(9, packet.length, bytes, start);
      await _peripheral.notifyCharacteristic(central, characteristic, value: packet);
    }
  }

  void _onNotification(GATTCharacteristicNotifiedEventArgs event) {
    if (_peripheralDevice?.uuid != event.peripheral.uuid ||
        _clientDataCharacteristic?.uuid != event.characteristic.uuid) return;
    final bytes = event.value;
    if (bytes.length < 9 || bytes[0] != 0x50 || bytes[1] != 0x4d || bytes[2] != 0x4e) return;
    final id = (bytes[3] << 8) | bytes[4];
    final part = (bytes[5] << 8) | bytes[6];
    final total = (bytes[7] << 8) | bytes[8];
    if (total == 0 || part >= total) return;
    final frame = _frames.putIfAbsent(id, () => _FrameAssembly(total));
    if (frame.total != total) {
      _frames.remove(id);
      return;
    }
    frame.parts[part] = Uint8List.fromList(bytes.sublist(9));
    if (frame.parts.any((item) => item == null)) return;

    _frames.remove(id);
    final builder = BytesBuilder(copy: false);
    for (final item in frame.parts) {
      builder.add(item!);
    }
    try {
      final decoded = jsonDecode(utf8.decode(builder.takeBytes()));
      if (decoded is! Map) return;
      final value = Map<String, dynamic>.from(decoded);
      final requestId = value['requestId']?.toString();
      if (requestId != null) {
        final completer = _pending[requestId];
        if (completer != null && !completer.isCompleted) completer.complete(value);
      } else if (value['event'] != null) {
        _events.add(value);
      }
    } catch (_) {}
  }

  Future<bool> sendEvent(Map<String, dynamic> value) async {
    final central = _activeCentral;
    if (central == null || !_phoneAdvertising) return false;
    try {
      await _notifyJson(central, value);
      return true;
    } catch (_) {
      return false;
    }
  }
}
