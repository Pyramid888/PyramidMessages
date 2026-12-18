import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bluetooth_link.dart';
import 'models.dart';
import 'wire.dart';

/// Contrat entre l'interface Flutter et le moteur SMS/MMS de la plateforme.
abstract class Engine {
  static Engine create() => Platform.isAndroid ? AndroidEngine() : LocalEngine();

  /// Émet à chaque modification de la base (message reçu, statut changé…).
  Stream<void> get changes;

  /// Adresses à ouvrir (clic sur une notification, lien sms:).
  Stream<String> get openAddress;

  /// Vrai si l'appli peut recevoir des SMS / envoyer sans confirmation
  /// (Android, ou iPhone en UE où l'appli est la messagerie par défaut).
  bool get isFullSmsApp;

  /// Les MMS / messages vocaux / photos sont-ils envoyables ?
  bool get canSendMedia;

  /// « ios », « android » ou « other » (pour les textes d'aide).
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

  /// iOS UE : ouvre Réglages ▸ Apps par défaut. Android : demande le rôle SMS.
  Future<void> openDefaultAppSettings();

  /// Appelé au retour au premier plan.
  Future<void> onResume();

  /// RCS utilisable depuis l'appli ? (iPhone UE avec la messagerie par défaut.)
  bool get rcsAvailable;
  bool preferRcs = true;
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
  bool get rcsAvailable => false;
  @override
  bool preferRcs = true;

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

// ---------------------------------------------------------------------------
// iPhone / autres : historique local + deux modes d'envoi.
//  • iPhone en UE, iOS 26+, appli choisie comme « Messagerie » par défaut : envoi et réception
//    réels (SMS, RCS texte) via TelephonyMessagingKit (pont Swift `fr.lastapps.bulle/ios`).
//  • Sinon : feuille d'envoi du système (sms:), validation manuelle, pas de réception.
// ---------------------------------------------------------------------------
class LocalEngine implements Engine {
  static const _ios = MethodChannel('fr.lastapps.bulle/ios');
  final _changes = StreamController<void>.broadcast();
  final _open = StreamController<String>.broadcast();
  final List<Msg> _msgs = [];
  final List<Reaction> _reacts = [];
  int _nextId = 1;
  SharedPreferences? _p;
  bool _carrier = false;
  Timer? _timer;

  @override
  bool preferRcs = true;
  @override
  bool get isFullSmsApp => _carrier;
  @override
  bool get canSendMedia => Platform.isIOS || Platform.isWindows;
  @override
  String get platform => Platform.isIOS ? 'ios' : 'other';
  @override
  bool get rcsAvailable => _carrier;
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
    if (Platform.isIOS) {
      _ios.setMethodCallHandler((c) async {
        if (c.method == 'inboxChanged') {
          await _drain();
        } else if (c.method == 'openMessagingURL' && c.arguments is String) {
          final address = (c.arguments as String).trim();
          if (address.isNotEmpty) _open.add(address);
        }
      });
    }
    await onResume();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => flushQueue());
  }

  @override
  Future<void> onResume() async {
    if (Platform.isIOS) {
      try {
        _carrier = (await _ios.invokeMethod<bool>('isCarrierDefault')) ?? false;
      } catch (_) {
        _carrier = false;
      }
      if (_carrier) await _drain();
    }
    await flushQueue();
  }

  Future<void> _drain() async {
    try {
      final l = (await _ios.invokeMethod<List>('drainInbox')) ?? [];
      for (final e in l) {
        _ingest(e['address'] as String, e['body'] as String, (e['ts'] as num).toInt(),
            mediaPath: e['path'] as String?, mime: e['mime'] as String?);
      }
      if (l.isNotEmpty) await _save();
    } catch (_) {}
  }

  /// Message reçu : décode réponses / réactions comme sur Android.
  void _ingest(String address, String body, int ts, {String? mediaPath, String? mime}) {
    final key = Wire.key(address);
    if (mediaPath != null) {
      _msgs.add(Msg(
          id: _nextId++, threadKey: key, address: address, body: body, timestamp: ts, outgoing: false,
          status: St.received, isMms: true, mediaPath: mediaPath, mediaMime: mime, read: false));
      return;
    }
    final r = Wire.decodeReaction(body);
    if (r != null) {
      final target = _msgs.reversed.where((m) => m.threadKey == key && m.body.startsWith(r.$2)).firstOrNull;
      if (target != null) {
        _reacts.removeWhere((x) => x.messageId == target.id && !x.fromMe);
        if (!r.$3) _reacts.add(Reaction(target.id, false, r.$1));
        return;
      }
    }
    var text = body;
    String? quote;
    int? replyId;
    final rp = Wire.decodeReply(body);
    if (rp != null) {
      quote = rp.$1;
      text = rp.$2;
      replyId = _msgs.reversed.where((m) => m.threadKey == key && m.body.startsWith(rp.$1)).firstOrNull?.id;
    }
    _msgs.add(Msg(
        id: _nextId++, threadKey: key, address: address, body: text, timestamp: ts, outgoing: false,
        status: St.received, replyPreview: quote, replyToId: replyId, read: false));
  }

  Future<void> _save() async {
    await _p?.setString('local_msgs', jsonEncode(_msgs.map((m) => m.toMap()).toList()));
    await _p?.setString('local_reacts',
        jsonEncode(_reacts.map((r) => {'m': r.messageId, 'f': r.fromMe, 'e': r.emoji}).toList()));
    _changes.add(null);
  }

  @override
  Future<String> keyFor(String address) async => Wire.key(address);

  @override
  Future<List<Conversation>> conversations() async {
    final byKey = <String, Msg>{};
    final unread = <String, int>{};
    for (final m in _msgs) {
      final cur = byKey[m.threadKey];
      if (cur == null || m.id > cur.id) byKey[m.threadKey] = m;
      if (!m.outgoing && !m.read) unread[m.threadKey] = (unread[m.threadKey] ?? 0) + 1;
    }
    if (_names.isEmpty && Platform.isIOS) await _loadContacts();
    return byKey.values.map((m) => Conversation(m, _names[m.threadKey], unread[m.threadKey] ?? 0)).toList()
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
        await BluetoothLink.instance.sendText(address, wire);
        return true;
      } catch (_) {
        return false;
      }
    }
    if (_carrier) {
      try {
        return (await _ios.invokeMethod<bool>('send',
                {'address': address, 'body': wire, 'id': 'bulle-$id', 'preferRcs': preferRcs})) ??
            false;
      } catch (_) {
        return false;
      }
    }
    if (Platform.isIOS) {
      try {
        final r = await _ios.invokeMethod<String>('compose', {'address': address, 'body': wire});
        if (r == 'sent') return true;
        if (r == 'cancelled') return false;
      } catch (_) {}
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
    if (!Platform.isIOS && !Platform.isWindows) {
      throw UnsupportedOnPlatform("L'envoi de SMS cellulaires n'est pas disponible sur cette plateforme.");
    }
    if (Platform.isWindows && !BluetoothLink.instance.isPaired) {
      throw UnsupportedOnPlatform("Associez d'abord un téléphone dans les réglages Bluetooth de PyramidMessages.");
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
      bool okm = false;
      try {
        if (Platform.isWindows) {
          await BluetoothLink.instance.sendMediaFile(
            address: m.address,
            path: m.mediaPath!,
            mime: m.mediaMime ?? 'application/octet-stream',
            caption: m.body,
          );
          okm = true;
          _set(id, St.sent);
          await _save();
          return;
        }
        if (!_carrier) {
          // Sans droit Apple : feuille Messages du système avec la pièce jointe (l'utilisateur touche Envoyer).
          final r = await _ios.invokeMethod<String>('compose',
              {'address': m.address, 'body': m.body, 'path': m.mediaPath, 'mime': m.mediaMime ?? 'image/jpeg'});
          _set(id, r == 'sent' ? St.sent : St.failed);
          await _save();
          return;
        }
        okm = (await _ios.invokeMethod<bool>('sendMedia', {
              'address': m.address, 'path': m.mediaPath, 'mime': m.mediaMime ?? 'image/jpeg',
              'body': m.body, 'id': 'bulle-$id', 'preferRcs': preferRcs
            })) ??
            false;
      } catch (_) {}
      _set(id, okm ? St.sent : St.failed);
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
    if (!_carrier && !Platform.isIOS && !Platform.isWindows) {
      throw UnsupportedOnPlatform("Photos et vocaux non disponibles sur cette plateforme.");
    }
    if (Platform.isWindows && !BluetoothLink.instance.isPaired) {
      throw UnsupportedOnPlatform("Associez d'abord un téléphone dans les réglages Bluetooth de PyramidMessages.");
    }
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
    final target = _msgs.where((m) => m.id == id).firstOrNull;
    final i = _reacts.indexWhere((r) => r.messageId == id && r.fromMe);
    var removing = false;
    if (i >= 0) {
      removing = _reacts[i].emoji == emoji;
      _reacts.removeAt(i);
    }
    if (!removing) _reacts.add(Reaction(id, true, emoji));
    await _save();
    if (alsoBySms && _carrier && target != null) {
      final q = Wire.quoteFor(target);
      final wire = removing ? Wire.encodeUnreact(emoji, q) : Wire.encodeReaction(emoji, q);
      await _dispatch(target.address, wire, -id);
    }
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
  Future<bool> isDefaultSmsApp() async => _carrier;
  @override
  Future<bool> requestDefaultSmsApp() async {
    await openDefaultAppSettings();
    return _carrier;
  }

  @override
  Future<void> openDefaultAppSettings() async {
    if (Platform.isIOS) {
      try {
        await _ios.invokeMethod('openDefaultAppsSettings');
      } catch (_) {}
    }
  }

  @override
  Future<List<ContactHit>> searchContacts(String q) async {
    if (_contacts.isEmpty) await _loadContacts();
    final low = q.toLowerCase();
    final digits = q.replaceAll(RegExp(r'\D'), '');
    final out = <ContactHit>[];
    for (final c in _contacts) {
      for (final n in c.$2) {
        if (q.isEmpty || c.$1.toLowerCase().contains(low) || (digits.length > 2 && n.replaceAll(RegExp(r'\D'), '').contains(digits))) {
          out.add(ContactHit(c.$1, n));
        }
      }
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out.take(200).toList();
  }

  List<(String, List<String>)> _contacts = [];
  final Map<String, String> _names = {};

  Future<void> _loadContacts() async {
    if (!Platform.isIOS) return;
    try {
      final l = (await _ios.invokeMethod<List>('allContacts')) ?? [];
      _contacts = [for (final e in l) ((e as Map)['name'] as String, [for (final n in e['numbers'] as List) n as String])];
      _names.clear();
      for (final c in _contacts) {
        for (final n in c.$2) {
          _names[Wire.key(n)] = c.$1;
        }
      }
    } catch (_) {}
  }
  @override
  Future<void> importHistory() async {}
  @override
  Future<void> setPrefList(String name, List<String> values) async {}
  @override
  Future<bool> openInGoogleMessages(String address, String body, {String? path, String? mime}) async => false;
}
