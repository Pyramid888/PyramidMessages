import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'map_phone_bridge.dart';
import 'models.dart';
import 'wire.dart';

/// Contrat entre l'interface Flutter et le moteur SMS/MMS de la plateforme.
abstract class Engine {
  static Engine create() => Platform.isAndroid ? AndroidEngine() : LocalEngine();
  Stream<void> get changes;

  /// Adresses à ouvrir (clic sur une notification, lien sms:).
  Stream<String> get openAddress;

  /// Vrai si l'application peut recevoir des SMS et envoyer sans confirmation (Android).
  bool get isFullSmsApp;

  /// Les MMS / messages vocaux / photos sont-ils envoyables ?
  bool get canSendMedia;

  /// « android » ou « other » (pour les textes d'aide).
  String get platform;

  Future<void> init();
  Future<List<Conversation>> conversations();
  Future<List<Msg>> thread(String key);
  Future<List<Reaction>> reactions(String key);
  Future<String> keyFor(String address);

  /// [at] : envoi programmé (ms depuis 1970).
  Future<void> sendText(String address, String body, {int? replyToId, int? at});
  Future<void> sendMedia(String address, String path, String mime,
      {String caption = '', int? durationMs, int? replyToId, int? at});
  Future<void> react(int id, String emoji, {bool alsoBySms = true});
  Future<void> retry(int id);
  Future<void> deleteMessage(int id);
  Future<void> deleteThread(String key);
  Future<void> markRead(String key);
  Future<void> markAllRead();
  Future<void> setOpenThread(String? key);

  Future<bool> isDefaultSmsApp();
  Future<bool> requestDefaultSmsApp();
  Future<List<ContactHit>> searchContacts(String q);
  Future<void> importHistory();
  Future<void> flushQueue();

  /// Listes partagées avec le natif (numéros bloqués, conversations en sourdine).
  Future<void> setPrefList(String name, List<String> values);

  /// Android : ouvre Google Messages pré-rempli (la seule appli qui sait envoyer en RCS).
  Future<bool> openInGoogleMessages(String address, String body, {String? path, String? mime});

  /// Android : demande le rôle SMS par défaut.
  Future<void> openDefaultAppSettings();

  /// Appelé au retour au premier plan.
  Future<void> onResume();

}

class UnsupportedOnPlatform implements Exception {
  final String message;
  UnsupportedOnPlatform(this.message);
  @override
  String toString() => message;
}

// ---------------------------------------------------------------------------
// Android : moteur natif Kotlin (SmsManager, WorkManager, MMS, base SQLite).
// ---------------------------------------------------------------------------
class AndroidEngine implements Engine {
  static const _ch = MethodChannel('fr.lastapps.bulle/engine');
  static const _ev = EventChannel('fr.lastapps.bulle/changes');
  final _open = StreamController<String>.broadcast();
  Stream<void>? _changes;

  @override
  bool get isFullSmsApp => true;
  @override
  bool get canSendMedia => true;
  @override
  String get platform => 'android';

  @override
  Stream<void> get changes => _changes ??= _ev.receiveBroadcastStream().map((_) {});

  @override
  Stream<String> get openAddress => _open.stream;

  @override
  Future<void> init() async {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'openAddress') _open.add(call.arguments as String);
    });
  }

  Future<T?> _c<T>(String m, [Map<String, dynamic>? a]) => _ch.invokeMethod<T>(m, a);

  @override
  Future<List<Conversation>> conversations() async =>
      ((await _c<List>('getConversations')) ?? []).map((e) => Conversation.fromMap(e as Map)).toList();

  @override
  Future<List<Msg>> thread(String key) async =>
      ((await _c<List>('getThread', {'key': key})) ?? []).map((e) => Msg.fromMap(e as Map)).toList();

  @override
  Future<List<Reaction>> reactions(String key) async =>
      ((await _c<List>('getReactions', {'key': key})) ?? []).map((e) => Reaction.fromMap(e as Map)).toList();

  @override
  Future<String> keyFor(String address) async => (await _c<String>('keyFor', {'address': address})) ?? address;

  @override
  Future<void> sendText(String address, String body, {int? replyToId, int? at}) =>
      _c('sendText', {'address': address, 'body': body, 'replyToId': replyToId, 'at': at});

  @override
  Future<void> sendMedia(String address, String path, String mime,
          {String caption = '', int? durationMs, int? replyToId, int? at}) =>
      _c('sendMedia', {
        'address': address, 'path': path, 'mime': mime, 'caption': caption,
        'durationMs': durationMs, 'replyToId': replyToId, 'at': at,
      });

  @override
  Future<void> react(int id, String emoji, {bool alsoBySms = true}) =>
      _c('react', {'id': id, 'emoji': emoji, 'sms': alsoBySms});

  @override
  Future<void> retry(int id) => _c('retry', {'id': id});
  @override
  Future<void> deleteMessage(int id) => _c('deleteMessage', {'id': id});
  @override
  Future<void> deleteThread(String key) => _c('deleteThread', {'key': key});
  @override
  Future<void> markRead(String key) => _c('markRead', {'key': key});
  @override
  Future<void> markAllRead() => _c('markAllRead');
  @override
  Future<void> setOpenThread(String? key) => _c('setOpenThread', {'key': key});
  @override
  Future<bool> isDefaultSmsApp() async => (await _c<bool>('isDefaultSmsApp')) ?? false;
  @override
  Future<bool> requestDefaultSmsApp() async => (await _c<bool>('requestDefaultSmsApp')) ?? false;

  @override
  Future<List<ContactHit>> searchContacts(String q) async =>
      ((await _c<List>('searchContacts', {'q': q})) ?? [])
          .map((e) => ContactHit((e as Map)['name'] as String, e['number'] as String))
          .toList();

  @override
  Future<void> importHistory() => _c('importHistory');
  @override
  Future<void> flushQueue() => _c('flushQueue');
  @override
  Future<void> setPrefList(String name, List<String> values) => _c('setPrefList', {'name': name, 'values': values});
  @override
  Future<bool> openInGoogleMessages(String address, String body, {String? path, String? mime}) async =>
      (await _c<bool>('openInGoogleMessages', {'address': address, 'body': body, 'path': path, 'mime': mime})) ?? false;
  @override
  Future<void> openDefaultAppSettings() async => requestDefaultSmsApp();
  @override
  Future<void> onResume() async {}
}

class LocalEngine implements Engine {
  final _changes = StreamController<void>.broadcast();
  final _open = StreamController<String>.broadcast();
  final List<Msg> _msgs = [];
  final List<Reaction> _reacts = [];
  int _nextId = 1;
  SharedPreferences? _p;
  Timer? _timer;
  Timer? _mapSyncTimer;
  bool _mapSyncRunning = false;

  @override
  bool get isFullSmsApp => false;
  @override
  bool get canSendMedia => false;
  @override
  String get platform => 'other';
  @override
  Stream<void> get changes => _changes.stream;
  @override
  Stream<String> get openAddress => _open.stream;

  @override
  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    final raw = _p!.getString('local_msgs');
    if (raw != null) {
      for (final e in jsonDecode(raw) as List) {
        _msgs.add(Msg.fromMap(e as Map));
      }
      _nextId = (_msgs.map((m) => m.id).fold<int>(0, (a, b) => a > b ? a : b)) + 1;
    }
    final r = _p!.getString('local_reacts');
    if (r != null) {
      for (final e in jsonDecode(r) as List) {
        _reacts.add(Reaction((e['m'] as num).toInt(), e['f'] as bool, e['e'] as String));
      }
    }
    if (Platform.isWindows) {
      try {
        await MapPhoneBridge.instance.start();
      } catch (_) {}
      _mapSyncTimer = Timer.periodic(
        const Duration(seconds: 45),
        (_) => unawaited(_syncMapMessages()),
      );
    }
    await onResume();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => flushQueue());
  }

  @override
  Future<void> onResume() async {
    await flushQueue();
    if (Platform.isWindows) await _syncMapMessages();
  }

  Future<void> _save() async {
    await _p?.setString('local_msgs', jsonEncode(_msgs.map((m) => m.toMap()).toList()));
    await _p?.setString('local_reacts',
        jsonEncode(_reacts.map((r) => {'m': r.messageId, 'f': r.fromMe, 'e': r.emoji}).toList()));
    _changes.add(null);
  }

  int _mapMessageId(String folder, String handle) {
    var hash = 2166136261;
    for (final unit in (folder + '|' + handle).codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return 1000000000 + (hash % 900000000);
  }

  Future<void> _syncMapMessages() async {
    if (!Platform.isWindows || _mapSyncRunning || !MapPhoneBridge.instance.isConnected) return;
    _mapSyncRunning = true;
    try {
      final remoteMessages = await MapPhoneBridge.instance.syncMessages(limit: 20);
      var changed = false;
      for (final remote in remoteMessages) {
        final handle = remote['handle']?.toString() ?? '';
        final folder = remote['folder']?.toString().toLowerCase() ?? 'inbox';
        final address = remote['address']?.toString().trim() ?? '';
        final timestampValue = remote['timestamp'];
        if (handle.isEmpty || address.isEmpty || timestampValue is! num) continue;

        final bodyValue = remote['body']?.toString() ?? '';
        final subject = remote['subject']?.toString() ?? '';
        final body = bodyValue.trim().isEmpty ? subject : bodyValue;
        final timestamp = timestampValue.toInt();
        final outgoing = remote['outgoing'] == true;
        final read = remote['read'] == true;
        final id = _mapMessageId(folder, handle);
        final status = outgoing ? St.sent : St.received;
        var index = _msgs.indexWhere((message) => message.id == id);
        if (index < 0) {
          index = _msgs.indexWhere((message) =>
              message.address == address &&
              message.outgoing == outgoing &&
              message.body == body &&
              (message.timestamp - timestamp).abs() <= 30000);
        }

        if (index >= 0) {
          final current = _msgs[index];
          final updated = Msg(
            id: current.id,
            threadKey: current.threadKey,
            address: address,
            body: body,
            timestamp: timestamp,
            outgoing: outgoing,
            status: status,
            isMms: current.isMms,
            mediaPath: current.mediaPath,
            mediaMime: current.mediaMime,
            durationMs: current.durationMs,
            replyToId: current.replyToId,
            replyPreview: current.replyPreview,
            read: read,
          );
          if (current.address != updated.address ||
              current.body != updated.body ||
              current.timestamp != updated.timestamp ||
              current.status != updated.status ||
              current.read != updated.read) {
            _msgs[index] = updated;
            changed = true;
          }
        } else {
          _msgs.add(Msg(
            id: id,
            threadKey: Wire.key(address),
            address: address,
            body: body,
            timestamp: timestamp,
            outgoing: outgoing,
            status: status,
            read: read,
          ));
          changed = true;
        }
      }

      if (changed) {
        _msgs.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        await _save();
      }
    } catch (_) {
    } finally {
      _mapSyncRunning = false;
    }
  }

  @override
  Future<String> keyFor(String address) async => Wire.key(address);

  @override
  Future<List<Conversation>> conversations() async {
    final byKey = <String, Msg>{};
    final unread = <String, int>{};
    for (final m in _msgs) {
      final cur = byKey[m.threadKey];
      if (cur == null || m.timestamp > cur.timestamp) byKey[m.threadKey] = m;
      if (!m.outgoing && !m.read) unread[m.threadKey] = (unread[m.threadKey] ?? 0) + 1;
    }
    return byKey.values.map((m) => Conversation(m, null, unread[m.threadKey] ?? 0)).toList()
      ..sort((a, b) => b.last.timestamp.compareTo(a.last.timestamp));
  }

  @override
  Future<List<Msg>> thread(String key) async =>
      (_msgs.where((m) => m.threadKey == key).toList()..sort((a, b) => a.timestamp.compareTo(b.timestamp)));

  @override
  Future<List<Reaction>> reactions(String key) async {
    final ids = _msgs.where((m) => m.threadKey == key).map((m) => m.id).toSet();
    return _reacts.where((r) => ids.contains(r.messageId)).toList();
  }

  /// Envoi effectif d'un texte. Retourne vrai si la plateforme l'a pris en charge.
  Future<bool> _dispatch(String address, String wire, int id) async {
    if (Platform.isWindows) {
      try {
        await MapPhoneBridge.instance.sendText(address, wire);
        return true;
      } catch (_) {
        return false;
      }
    }
    final uri = Uri(scheme: 'sms', path: address, queryParameters: {'body': wire});
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> importLinkedMessage(Map<String, dynamic> raw) async {
    final remote = Msg.fromMap(raw);
    final exact = _msgs.indexWhere((message) =>
        message.address == remote.address &&
        message.timestamp == remote.timestamp &&
        message.outgoing == remote.outgoing &&
        message.body == remote.body);
    final match = exact >= 0
        ? exact
        : _msgs.indexWhere((message) =>
            message.address == remote.address &&
            message.outgoing == remote.outgoing &&
            message.body == remote.body &&
            (message.timestamp - remote.timestamp).abs() <= 5000);

    String? receivedMediaPath;
    final mediaData = raw['mediaData'];
    if (mediaData is String && (match < 0 || _msgs[match].mediaPath == null)) {
      try {
        final bytes = base64Decode(mediaData);
        if (bytes.isNotEmpty && bytes.length <= 160 * 1024) {
          final root = await getApplicationDocumentsDirectory();
          final directory = Directory('${root.path}/linked_media');
          await directory.create(recursive: true);
          final extension = switch (remote.mediaMime) {
            'image/png' => '.png',
            'image/webp' => '.webp',
            'image/gif' => '.gif',
            'audio/mp4' => '.m4a',
            'audio/amr' => '.amr',
            'audio/aac' => '.aac',
            _ => '.jpg',
          };
          final file = File('${directory.path}/${DateTime.now().microsecondsSinceEpoch}$extension');
          await file.writeAsBytes(bytes, flush: true);
          receivedMediaPath = file.path;
        }
      } catch (_) {}
    }

    if (match >= 0) {
      final current = _msgs[match];
      final next = Msg(
        id: current.id,
        threadKey: current.threadKey,
        address: current.address,
        body: remote.body,
        timestamp: current.timestamp,
        outgoing: remote.outgoing,
        status: remote.status,
        isMms: receivedMediaPath != null || current.isMms,
        mediaPath: receivedMediaPath ?? current.mediaPath,
        mediaMime: receivedMediaPath != null ? remote.mediaMime : current.mediaMime,
        durationMs: remote.durationMs == 0 ? current.durationMs : remote.durationMs,
        replyToId: current.replyToId,
        replyPreview: remote.replyPreview ?? current.replyPreview,
        read: remote.read,
      );
      if (current.status == next.status &&
          current.isMms == next.isMms &&
          current.mediaPath == next.mediaPath &&
          current.read == next.read) return;
      _msgs[match] = next;
    } else {
      _msgs.add(Msg(
        id: _nextId++,
        threadKey: remote.threadKey,
        address: remote.address,
        body: remote.body,
        timestamp: remote.timestamp,
        outgoing: remote.outgoing,
        status: remote.status,
        isMms: receivedMediaPath != null,
        mediaPath: receivedMediaPath,
        mediaMime: receivedMediaPath == null ? null : remote.mediaMime,
        durationMs: remote.durationMs,
        replyToId: null,
        replyPreview: remote.replyPreview,
        read: remote.read,
      ));
    }
    await _save();
  }

  @override
  Future<void> sendText(String address, String body, {int? replyToId, int? at}) async {
    if (!Platform.isWindows) {
      throw UnsupportedOnPlatform("L'envoi de SMS cellulaires n'est pas disponible sur cette plateforme.");
    }
    if (Platform.isWindows && !MapPhoneBridge.instance.isConnected) {
      throw UnsupportedOnPlatform("Connectez d’abord un téléphone compatible MAP dans les réglages Bluetooth de PyramidMessages.");
    }
    final text = body.trim();
    if (text.isEmpty) return;
    Msg? target;
    if (replyToId != null) target = _msgs.where((m) => m.id == replyToId).firstOrNull;
    final q = target == null ? null : Wire.quoteFor(target);
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = _nextId++;
    _msgs.add(Msg(
      id: id, threadKey: Wire.key(address), address: address, body: text, timestamp: at ?? now,
      outgoing: true, status: St.queued, replyToId: replyToId, replyPreview: q,
    ));
    await _save();
    if (at == null || at <= now) await _sendQueued(id);
  }

  Future<void> _sendQueued(int id) async {
    final i = _msgs.indexWhere((m) => m.id == id);
    if (i < 0) return;
    final m = _msgs[i];
    _set(id, St.sending);
    if (m.isMms && m.mediaPath != null) {
      _set(id, St.failed);
      await _save();
      return;
    }
    final wire = m.replyPreview == null ? m.body : Wire.encodeReply(m.replyPreview!, m.body);
    final ok = await _dispatch(m.address, wire, id);
    _set(id, ok ? St.sent : St.failed);
    await _save();
  }

  void _set(int id, int st) {
    final i = _msgs.indexWhere((m) => m.id == id);
    if (i < 0) return;
    final m = _msgs[i];
    _msgs[i] = Msg(
      id: m.id, threadKey: m.threadKey, address: m.address, body: m.body, timestamp: m.timestamp,
      outgoing: m.outgoing, status: st, isMms: m.isMms, mediaPath: m.mediaPath, mediaMime: m.mediaMime,
      durationMs: m.durationMs, replyToId: m.replyToId, replyPreview: m.replyPreview, read: m.read,
    );
  }

  @override
  Future<void> flushQueue() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final due = _msgs.where((m) => m.outgoing && m.status == St.queued && m.timestamp <= now).map((m) => m.id).toList();
    for (final id in due) {
      await _sendQueued(id);
    }
  }

  @override
  Future<void> sendMedia(String address, String path, String mime,
      {String caption = '', int? durationMs, int? replyToId, int? at}) async {
    if (Platform.isWindows) {
      throw UnsupportedOnPlatform("L’envoi de photos et de MMS n’est pas pris en charge par le profil Bluetooth MAP.");
    }
    throw UnsupportedOnPlatform("Photos et vocaux non disponibles sur cette plateforme.");
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = _nextId++;
    _msgs.add(Msg(
      id: id, threadKey: Wire.key(address), address: address, body: caption, timestamp: at ?? now,
      outgoing: true, status: St.queued, isMms: true, mediaPath: path, mediaMime: mime,
      durationMs: durationMs ?? 0, replyToId: replyToId,
    ));
    await _save();
    if (at == null || at <= now) await _sendQueued(id);
  }

  @override
  Future<void> react(int id, String emoji, {bool alsoBySms = true}) async {
    final i = _reacts.indexWhere((r) => r.messageId == id && r.fromMe);
    var removing = false;
    if (i >= 0) {
      removing = _reacts[i].emoji == emoji;
      _reacts.removeAt(i);
    }
    if (!removing) _reacts.add(Reaction(id, true, emoji));
    await _save();
  }

  @override
  Future<void> retry(int id) async {
    _set(id, St.queued);
    await _sendQueued(id);
  }

  @override
  Future<void> deleteMessage(int id) async {
    _msgs.removeWhere((m) => m.id == id);
    _reacts.removeWhere((r) => r.messageId == id);
    await _save();
  }

  @override
  Future<void> deleteThread(String key) async {
    final ids = _msgs.where((m) => m.threadKey == key).map((m) => m.id).toSet();
    _msgs.removeWhere((m) => m.threadKey == key);
    _reacts.removeWhere((r) => ids.contains(r.messageId));
    await _save();
  }

  @override
  Future<void> markRead(String key) async {
    var ch = false;
    for (var i = 0; i < _msgs.length; i++) {
      final m = _msgs[i];
      if (m.threadKey == key && !m.outgoing && !m.read) {
        _msgs[i] = Msg(
            id: m.id, threadKey: m.threadKey, address: m.address, body: m.body, timestamp: m.timestamp,
            outgoing: false, status: m.status, replyToId: m.replyToId, replyPreview: m.replyPreview, read: true);
        ch = true;
      }
    }
    if (ch) await _save();
  }

  @override
  Future<void> markAllRead() async {
    for (final k in _msgs.map((m) => m.threadKey).toSet()) {
      await markRead(k);
    }
  }

  @override
  Future<void> setOpenThread(String? key) async {}
  @override
  Future<bool> isDefaultSmsApp() async => false;
  @override
  Future<bool> requestDefaultSmsApp() async => false;

  @override
  Future<void> openDefaultAppSettings() async {}

  @override
  Future<List<ContactHit>> searchContacts(String q) async => [];

  @override
  Future<void> importHistory() async {
    if (Platform.isWindows) await _syncMapMessages();
  }
  @override
  Future<void> setPrefList(String name, List<String> values) async {}
  @override
  Future<bool> openInGoogleMessages(String address, String body, {String? path, String? mime}) async => false;
}
