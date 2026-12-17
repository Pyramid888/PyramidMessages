import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bluetooth_link.dart';
import 'engine.dart';
import 'models.dart';

/// État global : liste des conversations + préférences. Se rafraîchit à chaque changement natif.
class AppState extends ChangeNotifier {
  final Engine engine;
  AppState(this.engine);

  List<Conversation> conversations = [];
  bool isDefault = false;
  bool ready = false;
  SharedPreferences? prefs;
  Timer? _debounce;
  StreamSubscription? _sub;
  StreamSubscription? _linkSub;
  final Set<String> _publishedIncoming = {};
  bool _publishingIncoming = false;

  bool get windowsBluetoothLinkEnabled => prefs?.getBool('windowsBluetoothLink') ?? false;

  Future<void> setWindowsBluetoothLink(bool enabled) async {
    await prefs?.setBool('windowsBluetoothLink', enabled);
    if (enabled) {
      await BluetoothLink.instance.startPhone(onCommand: _handleWindowsCommand);
    } else {
      await BluetoothLink.instance.stopPhone();
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>> _linkedPayload(Msg message) async {
    final payload = message.toMap();
    final path = message.mediaPath;
    if (message.isMms && path != null) {
      try {
        final file = File(path);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty && bytes.length <= 160 * 1024) {
            payload['mediaData'] = base64Encode(bytes);
          }
        }
      } catch (_) {}
    }
    return payload;
  }

  Future<Map<String, dynamic>> _handleWindowsCommand(Map<String, dynamic> command) async {
    try {
      switch (command['type']) {
        case 'sendText':
          final address = command['address']?.toString().trim() ?? '';
          final body = command['body']?.toString() ?? '';
          if (address.isEmpty || body.trim().isEmpty) {
            return {'ok': false, 'error': 'Destinataire ou message manquant.'};
          }
          await engine.sendText(address, body);
          return {'ok': true};

        case 'sendMedia':
          final address = command['address']?.toString().trim() ?? '';
          final path = command['path']?.toString() ?? '';
          final mime = command['mime']?.toString() ?? 'application/octet-stream';
          if (address.isEmpty || path.isEmpty) {
            return {'ok': false, 'error': 'Destinataire ou pièce jointe manquant.'};
          }
          await engine.sendMedia(address, path, mime,
              caption: command['caption']?.toString() ?? '');
          return {'ok': true};

        case 'syncRecent':
          final conversations = await engine.conversations();
          final messages = <Msg>[];
          for (final conversation in conversations.take(30)) {
            final thread = await engine.thread(conversation.key);
            messages.addAll(thread.reversed.take(20));
          }
          messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
          var sent = 0;
          for (final message in messages.take(100)) {
            final ok = await BluetoothLink.instance.sendEvent({
              'event': 'message',
              'message': await _linkedPayload(message),
            });
            if (ok) sent++;
          }
          return {'ok': true, 'count': sent};

        default:
          return {'ok': false, 'error': 'Commande Windows inconnue.'};
      }
    } catch (error) {
      return {'ok': false, 'error': error.toString()};
    }
  }

  Future<void> _publishLatestIncoming() async {
    if (!BluetoothLink.instance.isPhoneAdvertising || _publishingIncoming) return;
    _publishingIncoming = true;
    try {
      final conversations = await engine.conversations();
      for (final conversation in conversations.take(30)) {
        final messages = await engine.thread(conversation.key);
        for (final message in messages.reversed.take(12)) {
          final key = '${message.address}|${message.timestamp}|${message.body.hashCode}|${message.outgoing}|${message.status}';
          if (_publishedIncoming.contains(key)) continue;
          final sent = await BluetoothLink.instance.sendEvent({
            'event': 'message',
            'message': await _linkedPayload(message),
          });
          if (sent) {
            _publishedIncoming.add(key);
            if (_publishedIncoming.length > 2000) _publishedIncoming.clear();
          }
        }
      }
    } catch (_) {
    } finally {
      _publishingIncoming = false;
    }
  }

  // Préférences (réglages « Chat settings »)
  bool get reactBySms => prefs?.getBool('reactBySms') ?? true;
  bool get useBulleKeyboard => prefs?.getBool('bulleKb') ?? true;
  bool get hapticKeys => prefs?.getBool('haptic') ?? true;
  bool get autoCorrect => prefs?.getBool('autocorrect') ?? true;
  bool get funEffects => prefs?.getBool('fun') ?? true;
  bool get chatFeatures => prefs?.getBool('chatFeatures') ?? false;
  bool get readReceipts => prefs?.getBool('readReceipts') ?? true;

  // Apparence
  /// 'oneui' (Samsung, par défaut) ou 'material' (Material You, comme Google Messages sous Android 16).
  String get uiStyle => prefs?.getString('uiStyle') ?? 'oneui';
  /// 'system' | 'light' | 'dark'
  String get themeMode => prefs?.getString('themeMode') ?? 'system';
  double get textScale => prefs?.getDouble('textScale') ?? 1.0;
  bool get bigEmoji => prefs?.getBool('bigEmoji') ?? true;
  bool get otpChips => prefs?.getBool('otpChips') ?? true;
  bool get undoSend => prefs?.getBool('undoSend') ?? false;
  bool get preferRcs => prefs?.getBool('preferRcs') ?? true;

  Future<void> setDouble(String k, double v) async {
    await prefs?.setDouble(k, v);
    notifyListeners();
  }

  // Fonds d'écran : 'default' | 'g:<i>' | 'c:<argb>' | 'img:<chemin>' ; un fond par conversation possible.
  String get wallpaper => prefs?.getString('wall') ?? 'default';
  String wallpaperFor(String key) => prefs?.getString('wall_$key') ?? wallpaper;
  double get wallDim => prefs?.getDouble('wallDim') ?? 0.0;

  // Listes : épinglées, sourdine, favoris, bloqués
  Set<String> _set(String k) => (prefs?.getStringList(k) ?? const <String>[]).toSet();
  void touch() => notifyListeners();

  Set<String> get pinned => _set('pinned');
  Set<String> get muted => _set('muted');
  Set<String> get blocked => _set('blocked');
  Set<String> get starred => _set('starred'); // ids de messages

  Future<void> toggleInList(String k, String v) async {
    final s = _set(k);
    s.contains(v) ? s.remove(v) : s.add(v);
    await prefs?.setStringList(k, s.toList());
    if (k == 'muted' || k == 'blocked') await engine.setPrefList(k, s.toList());
    notifyListeners();
  }

  Future<void> addToList(String k, String v) async {
    final s = _set(k)..add(v);
    await prefs?.setStringList(k, s.toList());
    if (k == 'muted' || k == 'blocked') await engine.setPrefList(k, s.toList());
    notifyListeners();
  }
  String get kbLang => prefs?.getString('kbLang') ?? 'fr';
  List<String> get kbLangs => prefs?.getStringList('kbLangs') ?? ['fr', 'en'];

  Future<void> setBool(String k, bool v) async {
    await prefs?.setBool(k, v);
    notifyListeners();
  }

  Future<void> setString(String k, String v) async {
    await prefs?.setString(k, v);
    notifyListeners();
  }

  Future<void> setStringList(String k, List<String> v) async {
    await prefs?.setStringList(k, v);
    notifyListeners();
  }

  Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    await engine.init();
    _sub = engine.changes.listen((_) {
      _schedule();
      if (Platform.isAndroid || Platform.isIOS) unawaited(_publishLatestIncoming());
    });
    if (Platform.isWindows) {
      _linkSub = BluetoothLink.instance.events.listen((event) {
        if (event['event'] == 'message' && event['message'] is Map && engine is LocalEngine) {
          unawaited((engine as LocalEngine).importLinkedMessage(
            Map<String, dynamic>.from(event['message'] as Map),
          ));
        }
      });
    } else if ((Platform.isAndroid || Platform.isIOS) && windowsBluetoothLinkEnabled) {
      try {
        await BluetoothLink.instance.startPhone(onCommand: _handleWindowsCommand);
      } catch (_) {}
    }
    engine.preferRcs = preferRcs;
    await engine.setPrefList('muted', muted.toList());
    await engine.setPrefList('blocked', blocked.toList());
    isDefault = await engine.isDefaultSmsApp();
    await refresh();
    ready = true;
    notifyListeners();
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 60), refresh);
  }

  Future<void> refresh() async {
    final l = await engine.conversations();
    final pin = pinned;
    // Les conversations épinglées restent en haut.
    l.sort((a, b) {
      final pa = pin.contains(a.key) ? 0 : 1, pb = pin.contains(b.key) ? 0 : 1;
      return pa != pb ? pa - pb : b.last.timestamp.compareTo(a.last.timestamp);
    });
    conversations = l;
    notifyListeners();
  }

  /// Appelé quand les permissions SMS viennent d'être accordées.
  Future<void> onPermissionsGranted() async {
    await engine.importHistory();
    await engine.flushQueue();
    await refresh();
  }

  Future<bool> becomeDefault() async {
    isDefault = await engine.requestDefaultSmsApp();
    notifyListeners();
    return isDefault;
  }

  int get totalUnread => conversations.fold(0, (a, c) => a + c.unread);

  @override
  void dispose() {
    _sub?.cancel();
    _linkSub?.cancel();
    _debounce?.cancel();
    super.dispose();
  }
}
