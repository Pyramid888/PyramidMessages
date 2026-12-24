import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

class MapPhoneDevice {
  final String id;
  final String name;
  final bool isAppleDevice;

  const MapPhoneDevice({
    required this.id,
    required this.name,
    required this.isAppleDevice,
  });

  factory MapPhoneDevice.fromMap(Map<String, dynamic> map) => MapPhoneDevice(
        id: map['id']?.toString() ?? '',
        name: map['name']?.toString() ?? 'Téléphone Bluetooth',
        isAppleDevice: map['isAppleDevice'] == true,
      );
}

class MapPhoneBridge extends ChangeNotifier {
  MapPhoneBridge._();

  static final MapPhoneBridge instance = MapPhoneBridge._();

  static const Duration _requestTimeout = Duration(seconds: 120);
  static const Duration _startupTimeout = Duration(seconds: 20);

  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 3)
    ..idleTimeout = const Duration(seconds: 15);

  Process? _process;
  String? _token;
  int? _port;
  bool _starting = false;
  bool _scanning = false;
  bool _connecting = false;
  bool _connected = false;
  bool _canSendMessages = false;
  bool _isAppleDevice = false;
  String? _deviceName;
  String? _error;
  List<MapPhoneDevice> _devices = const [];

  bool get isStarting => _starting;
  bool get isScanning => _scanning;
  bool get isConnecting => _connecting;
  bool get isConnected => _connected;
  bool get canSendMessages => _connected && _canSendMessages;
  bool get isAppleDevice => _isAppleDevice;
  String? get deviceName => _deviceName;
  String? get error => _error;
  List<MapPhoneDevice> get devices => List.unmodifiable(_devices);

  Future<void> start() async {
    if (!Platform.isWindows) return;
    if (_starting) return;
    if (_token != null && _port != null) {
      try {
        await _get('/health');
        return;
      } catch (_) {
        _token = null;
        _port = null;
      }
    }

    _starting = true;
    _error = null;
    notifyListeners();

    try {
      final executableDirectory = File(Platform.resolvedExecutable).parent.path;
      final bridgePath = executableDirectory +
          Platform.pathSeparator +
          'phone-bridge' +
          Platform.pathSeparator +
          'StrasseMessages.PhoneBridge.exe';
      if (!await File(bridgePath).exists()) {
        throw StateError(
          'Le composant Bluetooth MAP est absent. Installez StrasseMessages avec le Setup Windows complet.',
        );
      }

      final reservation = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = reservation.port;
      await reservation.close();

      final random = Random.secure();
      final token = List<int>.generate(32, (_) => random.nextInt(256))
          .map((value) => value.toRadixString(16).padLeft(2, '0'))
          .join();

      final process = await Process.start(
        bridgePath,
        const [],
        mode: ProcessStartMode.detached,
        environment: {
          'STRASSE_MESSAGES_BRIDGE_PORT': port.toString(),
          'STRASSE_MESSAGES_BRIDGE_TOKEN': token,
        },
      );

      _port = port;
      _token = token;
      _process = process;

      final deadline = DateTime.now().add(_startupTimeout);
      Object? lastError;
      while (DateTime.now().isBefore(deadline)) {
        try {
          await _get('/health');
          _error = null;
          return;
        } catch (error) {
          lastError = error;
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
      }

      _token = null;
      _port = null;
      try {
        process.kill();
      } catch (_) {}
      throw StateError('Le service Bluetooth MAP n’a pas démarré : ' + lastError.toString());
    } catch (error) {
      _error = error.toString();
      rethrow;
    } finally {
      _starting = false;
      notifyListeners();
    }
  }

  Future<List<MapPhoneDevice>> discover() async {
    _scanning = true;
    _error = null;
    notifyListeners();
    try {
      await start();
      final response = await _get('/devices');
      final values = response['devices'];
      if (values is! List) {
        throw const FormatException('Réponse de recherche Bluetooth invalide.');
      }
      _devices = values
          .whereType<Map>()
          .map((item) => MapPhoneDevice.fromMap(Map<String, dynamic>.from(item)))
          .where((item) => item.id.isNotEmpty)
          .toList(growable: false);
      return devices;
    } catch (error) {
      _error = error.toString();
      rethrow;
    } finally {
      _scanning = false;
      notifyListeners();
    }
  }

  Future<void> connectTo(MapPhoneDevice device) async {
    _connecting = true;
    _error = null;
    notifyListeners();
    try {
      await start();
      final response = await _post('/connect', {'deviceId': device.id});
      final selected = response['device'];
      _deviceName = selected is Map
          ? selected['name']?.toString() ?? device.name
          : device.name;
      _canSendMessages = response['canSendMessages'] == true;
      _isAppleDevice = selected is Map && selected['isAppleDevice'] == true;
      _connected = response['ok'] == true;
      if (!_connected) {
        throw StateError(response['note']?.toString() ?? 'La connexion MAP a échoué.');
      }
    } catch (error) {
      _connected = false;
      _deviceName = null;
      _canSendMessages = false;
      _isAppleDevice = false;
      _error = error.toString();
      rethrow;
    } finally {
      _connecting = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    try {
      await _post('/disconnect', const {});
    } finally {
      _connected = false;
      _canSendMessages = false;
      _isAppleDevice = false;
      _deviceName = null;
      notifyListeners();
    }
  }

  Future<List<Map<String, dynamic>>> syncMessages({int limit = 40}) async {
    await start();
    if (!_connected) {
      throw StateError('Associez et connectez d’abord un téléphone compatible MAP.');
    }
    final response = await _post('/sync', {'limit': limit});
    final values = response['messages'];
    if (values is! List) {
      throw const FormatException('Réponse de synchronisation MAP invalide.');
    }
    return values
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<void> sendText(String recipient, String body) async {
    await start();
    if (!_connected) {
      throw StateError('Aucun téléphone MAP n’est connecté.');
    }
    if (!_canSendMessages) {
      throw StateError(
        'Ce téléphone permet la synchronisation MAP, mais n’autorise pas l’envoi de messages par ce profil.',
      );
    }
    final response = await _post('/send', {'recipient': recipient, 'body': body});
    if (response['ok'] != true) {
      throw StateError(response['message']?.toString() ?? 'Le téléphone a refusé le message.');
    }
  }

  Future<Map<String, dynamic>> _get(String path) async {
    final port = _port;
    final token = _token;
    if (port == null || token == null) {
      throw StateError('Le relais Bluetooth MAP n’est pas démarré.');
    }
    final request = await _http.getUrl(Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: port,
      path: path,
    )).timeout(_requestTimeout);
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ' + token);
    final response = await request.close().timeout(_requestTimeout);
    return _decodeResponse(response);
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> payload) async {
    final port = _port;
    final token = _token;
    if (port == null || token == null) {
      throw StateError('Le relais Bluetooth MAP n’est pas démarré.');
    }
    final request = await _http.postUrl(Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: port,
      path: path,
    )).timeout(_requestTimeout);
    request.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer ' + token)
      ..contentType = ContentType.json;
    request.write(jsonEncode(payload));
    final response = await request.close().timeout(_requestTimeout);
    return _decodeResponse(response);
  }

  Future<Map<String, dynamic>> _decodeResponse(HttpClientResponse response) async {
    final body = await utf8.decoder.bind(response).join();
    dynamic decoded;
    try {
      decoded = body.isEmpty ? <String, dynamic>{} : jsonDecode(body);
    } on FormatException {
      throw FormatException('Le relais Bluetooth a renvoyé une réponse illisible : ' + body);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map
          ? decoded['error']?.toString() ?? decoded['detail']?.toString() ?? decoded['message']?.toString()
          : null;
      throw HttpException(
        message ?? 'Erreur du relais Bluetooth (' + response.statusCode.toString() + ').',
      );
    }
    if (decoded is! Map) {
      throw const FormatException('Réponse du relais Bluetooth invalide.');
    }
    return Map<String, dynamic>.from(decoded);
  }


  Future<void> shutdown() async {
    final token = _token;
    final port = _port;
    if (token != null && port != null && _connected) {
      try {
        await _post('/disconnect', const {});
      } catch (_) {}
    }
    final process = _process;
    if (process != null) {
      try {
        Process.killPid(process.pid);
      } catch (_) {}
    }
    _process = null;
    _token = null;
    _port = null;
    _connected = false;
    _canSendMessages = false;
    _isAppleDevice = false;
    _deviceName = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _http.close(force: true);
    super.dispose();
  }
}
