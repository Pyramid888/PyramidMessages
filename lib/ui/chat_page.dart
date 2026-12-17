import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/engine.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../keyboard/bulle_keyboard.dart';
import '../theme/one_ui.dart';
import '../theme/wallpapers.dart';
import 'effects.dart';
import 'new_conversation_page.dart';
import 'settings_pages.dart';
import 'widgets.dart';

const _quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

class ChatPage extends StatefulWidget {
  final AppState state;
  final String address;
  final String key_;
  final String? prefill;
  const ChatPage({super.key, required this.state, required this.address, required this.key_, this.prefill});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  AppState get st => widget.state;
  Engine get eng => st.engine;
  final ctl = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  final kbKey = GlobalKey<BulleKeyboardState>();

  List<Msg> msgs = [];
  Map<int, List<Reaction>> reacts = {};
  Msg? replyTo;
  bool kbOpen = false;
  int lastSeen = -1;
  bool firstLoad = true;
  FunKind? fx;
  int fxToken = 0;
  StreamSubscription? _sub;

  // enregistrement vocal
  final rec = AudioRecorder();
  bool recording = false;
  DateTime recStart = DateTime.now();
  Timer? recTimer;
  int recSecs = 0;
  final player = AudioPlayer();
  int? playingId;

  bool get customKb => st.useBulleKeyboard;
  bool searching = false;
  String query = '';
  final searchCtl = TextEditingController();
  Timer? undoTimer;

  @override
  void initState() {
    super.initState();
    eng.setOpenThread(widget.key_);
    _sub = eng.changes.listen((_) => _load());
    ctl.addListener(() => setState(() {}));
    focus.addListener(() {
      if (focus.hasFocus && customKb) setState(() => kbOpen = true);
    });
    player.onPlayerComplete.listen((_) => setState(() => playingId = null));
    if (widget.prefill != null) ctl.text = widget.prefill!;
    _load();
  }

  @override
  void dispose() {
    eng.setOpenThread(null);
    _sub?.cancel();
    recTimer?.cancel();
    undoTimer?.cancel();
    searchCtl.dispose();
    rec.dispose();
    player.dispose();
    ctl.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final m = await eng.thread(widget.key_);
    final r = await eng.reactions(widget.key_);
    if (!mounted) return;
    final map = <int, List<Reaction>>{};
    for (final x in r) {
      (map[x.messageId] ??= []).add(x);
    }
    final newest = m.isEmpty ? -1 : m.last.id;
    if (!firstLoad && newest > lastSeen && m.isNotEmpty && !m.last.outgoing && st.funEffects) {
      final k = funFor(m.last.body);
      if (k != null) _fx(k);
    }
    if (m.any((e) => !e.outgoing && !e.read)) eng.markRead(widget.key_);
    setState(() {
      msgs = m;
      reacts = map;
      lastSeen = newest;
      firstLoad = false;
    });
  }

  void _fx(FunKind k) {
    setState(() {
      fx = k;
      fxToken++;
    });
  }

  String get title {
    final c = st.conversations.where((c) => c.key == widget.key_).firstOrNull;
    return c?.title ?? widget.address;
  }

  bool get hasName {
    final c = st.conversations.where((c) => c.key == widget.key_).firstOrNull;
    return c?.hasName ?? false;
  }

  // ---------- envoi ----------
  Future<void> _send() async {
    final text = ctl.text.trim();
    if (text.isEmpty) return;
    final reply = replyTo;
    ctl.clear();
    setState(() => replyTo = null);
    if (st.funEffects) {
      final k = funFor(text);
      if (k != null) _fx(k);
    }
    HapticFeedback.lightImpact();
    if (st.undoSend) {
      // Envoi différé de 5 s avec bouton Annuler (le message n'est pas encore dans la file).
      bool cancelled = false;
      final sm = ScaffoldMessenger.of(context);
      sm.hideCurrentSnackBar();
      sm.showSnackBar(SnackBar(
        duration: const Duration(seconds: 5),
        content: const Text('Message en cours d\'envoi…'),
        action: SnackBarAction(label: 'Annuler', onPressed: () {
          cancelled = true;
          ctl.text = text;
          ctl.selection = TextSelection.collapsed(offset: text.length);
        }),
      ));
      await Future.delayed(const Duration(seconds: 5));
      if (cancelled) return;
    }
    await _safe(() => eng.sendText(widget.address, text, replyToId: reply?.id));
    if (!mounted) return;
    await _load();
    _toBottom();
  }

  Future<void> _schedule() async {
    final text = ctl.text.trim();
    if (text.isEmpty) {
      toast(context, "Écrivez d'abord un message.");
      return;
    }
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: now, firstDate: now, lastDate: now.add(const Duration(days: 365)));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))));
    if (t == null) return;
    final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    if (!at.isAfter(now)) {
      if (mounted) toast(context, "Choisissez un moment dans le futur.");
      return;
    }
    ctl.clear();
    await _safe(() => eng.sendText(widget.address, text, at: at.millisecondsSinceEpoch));
    await _load();
    if (mounted) toast(context, 'Programmé pour ${dayLabel(at)} à ${hhmm(at)}');
  }

  void _toBottom() {
    if (scroll.hasClients) scroll.animateTo(0, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  Future<void> _safe(Future<void> Function() f) async {
    try {
      await f();
    } on UnsupportedOnPlatform catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, "Envoi impossible : $e");
    }
  }

  Future<void> _pickImage(ImageSource src) async {
    if (!eng.canSendMedia) {
      toast(context, "Photos et vocaux (MMS) ne sont pas disponibles sur cette plateforme.");
      return;
    }
    final x = await ImagePicker().pickImage(source: src, imageQuality: 90);
    if (x == null) return;
    final reply = replyTo;
    setState(() => replyTo = null);
    await _safe(() => eng.sendMedia(widget.address, x.path, 'image/jpeg', replyToId: reply?.id));
    _toBottom();
  }

  Future<void> _toggleRecord() async {
    if (!eng.canSendMedia) {
      toast(context, "Photos et vocaux (MMS) ne sont pas disponibles sur cette plateforme.");
      return;
    }
    if (recording) {
      await _stopRecord(send: true);
      return;
    }
    if (!await rec.hasPermission()) {
      final s = await Permission.microphone.request();
      if (!s.isGranted) return;
    }
    final dir = await getTemporaryDirectory();
    final ios = eng.platform == 'ios'; // iOS n'encode pas l'AMR : AAC (MMS lisible sur iPhone et Android récents)
    final path = '${dir.path}/voice-${DateTime.now().millisecondsSinceEpoch}.${ios ? 'm4a' : 'amr'}';
    await rec.start(
        ios
            ? const RecordConfig(encoder: AudioEncoder.aacLc, sampleRate: 22050, bitRate: 32000, numChannels: 1)
            : const RecordConfig(encoder: AudioEncoder.amrNb, sampleRate: 8000, bitRate: 12200, numChannels: 1),
        path: path);
    recStart = DateTime.now();
    recSecs = 0;
    recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      recSecs = DateTime.now().difference(recStart).inSeconds;
      if (recSecs >= 60) _stopRecord(send: true);
      if (mounted) setState(() {});
    });
    HapticFeedback.mediumImpact();
    setState(() => recording = true);
  }

  Future<void> _stopRecord({required bool send}) async {
    recTimer?.cancel();
    final path = await rec.stop();
    final ms = DateTime.now().difference(recStart).inMilliseconds;
    setState(() => recording = false);
    if (!send || path == null || ms < 600) return;
    final reply = replyTo;
    setState(() => replyTo = null);
    await _safe(() => eng.sendMedia(widget.address, path, eng.platform == 'ios' ? 'audio/mp4' : 'audio/amr', durationMs: ms, replyToId: reply?.id));
    _toBottom();
  }

  Future<void> _play(Msg m) async {
    if (m.mediaPath == null) return;
    if (playingId == m.id) {
      await player.stop();
      setState(() => playingId = null);
      return;
    }
    await player.stop();
    setState(() => playingId = m.id);
    await player.play(DeviceFileSource(m.mediaPath!));
  }

  // ---------- menu d'un message ----------
  Future<void> _menu(Msg m) async {
    HapticFeedback.mediumImpact();
    final o = OneUi.of(context);
    final mine = reacts[m.id]?.where((r) => r.fromMe).firstOrNull?.emoji;
    await showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (c) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(color: o.popup, borderRadius: BorderRadius.circular(32)),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (final e in _quickReactions)
                GestureDetector(
                  onTap: () {
                    Navigator.pop(c);
                    eng.react(m.id, e, alsoBySms: st.reactBySms);
                    if (e == '❤️' && st.funEffects) _fx(FunKind.hearts);
                  },
                  child: Container(
                    width: 44, height: 44, alignment: Alignment.center,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: mine == e ? o.accent.withOpacity(0.25) : Colors.transparent),
                    child: Text(e, style: const TextStyle(fontSize: 26)),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(color: o.popup, borderRadius: BorderRadius.circular(24)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _act(o, c, Icons.reply, 'Répondre', () {
                setState(() => replyTo = m);
                if (customKb) setState(() => kbOpen = true);
                focus.requestFocus();
              }),
              if (m.body.isNotEmpty)
                _act(o, c, Icons.copy, 'Copier', () => Clipboard.setData(ClipboardData(text: m.body))),
              _act(o, c, st.starred.contains('${m.id}') ? Icons.star : Icons.star_border,
                  st.starred.contains('${m.id}') ? 'Retirer des favoris' : 'Ajouter aux favoris',
                  () async {
                await st.toggleInList('starred', '${m.id}');
                if (mounted) setState(() {});
              }),
              if (m.body.isNotEmpty)
                _act(o, c, Icons.forward, 'Transférer', () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => NewConversationPage(state: st, prefill: m.body)))),
              if (m.outgoing && m.status == St.failed) _act(o, c, Icons.refresh, 'Renvoyer', () => eng.retry(m.id)),
              _act(o, c, Icons.delete_outline, 'Supprimer', () => eng.deleteMessage(m.id)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _act(OneUi o, BuildContext c, IconData i, String t, VoidCallback f) => InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () {
          Navigator.pop(c);
          f();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(children: [
            Icon(i, color: o.text, size: 22),
            const SizedBox(width: 16),
            Text(t, style: TextStyle(color: o.text, fontSize: 16)),
          ]),
        ),
      );

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    return PopScope(
      canPop: !kbOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          setState(() => kbOpen = false);
          focus.unfocus();
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: Container(
          decoration: wallpaperDecoration(st.wallpaperFor(widget.key_), o, dim: st.wallDim),
          child: Stack(children: [
            Column(children: [
              _header(o),
              Expanded(child: _list(o)),
              if (st.engine.platform == 'ios' && !st.engine.isFullSmsApp) _iosNote(o),
              if (replyTo != null) _replyBar(o),
              recording ? _recordBar(o) : _composer(o),
              if (customKb && kbOpen && !recording)
                BulleKeyboard(key: kbKey, controller: ctl, state: st),
            ]),
            if (fx != null)
              Positioned.fill(child: FunOverlay(key: ValueKey(fxToken), kind: fx!, onDone: () => setState(() => fx = null))),
          ]),
        ),
      ),
    );
  }

  Widget _iosNote(OneUi o) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Text("iPhone : « Envoyer » ouvre la feuille d'envoi du système (validation manuelle). Pour l'envoi direct (UE, iOS 26+), choisissez PyramidMessages comme messagerie par défaut.",
            textAlign: TextAlign.center, style: TextStyle(color: o.sub, fontSize: 12)),
      );

  Widget _header(OneUi o) {
    final wd = wallpaperIsDark(st.wallpaperFor(widget.key_), o);
    final hc = st.wallpaper == 'default' && st.wallpaperFor(widget.key_) == 'default' ? o.text : (wd ? Colors.white : Colors.black87);
    if (searching) {
      return SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 6),
          child: Row(children: [
            IconButton(icon: Icon(Icons.arrow_back_ios_new, color: hc, size: 22), onPressed: () => setState(() {
                  searching = false;
                  query = '';
                  searchCtl.clear();
                })),
            Expanded(
              child: TextField(
                controller: searchCtl,
                autofocus: true,
                onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
                style: TextStyle(color: hc, fontSize: 18),
                cursorColor: o.accent,
                decoration: InputDecoration(hintText: 'Rechercher dans la conversation', hintStyle: TextStyle(color: hc.withOpacity(.6)), border: InputBorder.none),
              ),
            ),
          ]),
        ),
      );
    }
    return SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
          child: Row(children: [
            IconButton(icon: Icon(Icons.arrow_back_ios_new, color: hc, size: 22), onPressed: () => Navigator.maybePop(context)),
            Avatar(name: title, hasName: hasName, size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Row(children: [
                Flexible(
                  child: Text(title,
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: hc, fontSize: 19, fontWeight: FontWeight.w500)),
                ),
                Icon(Icons.keyboard_arrow_down, color: hc, size: 22),
              ]),
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert, color: hc),
              color: o.popup,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
              onSelected: _headerAction,
              itemBuilder: (c) {
                final k = widget.key_;
                PopupMenuItem<String> it(String v, String t) =>
                    PopupMenuItem(value: v, height: 48, child: Text(t, style: TextStyle(color: o.text, fontSize: 16)));
                return [
                  it('search', 'Rechercher'),
                  it('pin', st.pinned.contains(k) ? 'Désépingler' : 'Épingler'),
                  it('mute', st.muted.contains(k) ? 'Réactiver les notifications' : 'Mettre en sourdine'),
                  it('wall', "Fond d'écran de la conversation"),
                  if (st.engine.platform == 'android') it('rcs', 'Envoyer via Google Messages (RCS)'),
                  it('block', st.blocked.contains(k) ? 'Débloquer ce numéro' : 'Bloquer ce numéro'),
                  it('delete', 'Supprimer la conversation'),
                ];
              },
            ),
          ]),
        ),
      );
  }

  Future<void> _headerAction(String v) async {
    final k = widget.key_;
    switch (v) {
      case 'search':
        setState(() => searching = true);
      case 'pin':
        await st.toggleInList('pinned', k);
        await st.refresh();
      case 'mute':
        await st.toggleInList('muted', k);
      case 'block':
        await st.toggleInList('blocked', k);
        if (mounted) toast(context, st.blocked.contains(k) ? 'Numéro bloqué' : 'Numéro débloqué');
      case 'wall':
        if (mounted) await Navigator.push(context, MaterialPageRoute(builder: (_) => WallpaperPage(state: st, threadKey: k)));
        if (mounted) setState(() {});
      case 'rcs':
        final ok = await eng.openInGoogleMessages(widget.address, ctl.text);
        if (!ok && mounted) toast(context, "Google Messages n'est pas installé.");
      case 'delete':
        await eng.deleteThread(k);
        if (mounted) Navigator.pop(context);
    }
    if (mounted) setState(() {});
  }

  Widget _list(OneUi o) {
    if (msgs.isEmpty) {
      return Center(child: Text('Aucun message', style: TextStyle(color: o.sub)));
    }
    final shown = query.isEmpty ? msgs : msgs.where((m) => m.body.toLowerCase().contains(query)).toList();
    if (shown.isEmpty) return Center(child: Text('Aucun résultat', style: TextStyle(color: o.sub)));
    final rev = shown.reversed.toList();
    final dateColor = wallpaperIsDark(st.wallpaperFor(widget.key_), o) && !(st.wallpaperFor(widget.key_) == 'default' && !o.dark) ? Colors.white70 : o.sub;
    final lastOut = msgs.where((m) => m.outgoing).lastOrNull;
    return ListView.builder(
      controller: scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      itemCount: rev.length,
      itemBuilder: (c, i) {
        final m = rev[i];
        final older = i + 1 < rev.length ? rev[i + 1] : null;
        final newDay = older == null || !sameDay(older.time, m.time);
        final sameGroup = older != null && older.outgoing == m.outgoing && !newDay &&
            m.timestamp - older.timestamp < 120000;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (newDay)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(child: Text(dayLabel(m.time), style: TextStyle(color: dateColor, fontSize: 13))),
            ),
          _MessageRow(
            key: ValueKey(m.id),
            m: m, o: o, tight: sameGroup,
            bigEmoji: st.bigEmoji, otpChips: st.otpChips,
            starred: st.starred.contains('${m.id}'), highlight: query,
            reactions: reacts[m.id] ?? const [],
            isLastOut: lastOut?.id == m.id,
            playing: playingId == m.id,
            replied: m.replyToId == null ? null : msgs.where((x) => x.id == m.replyToId).firstOrNull,
            onLong: () => _menu(m),
            onReply: () {
              HapticFeedback.selectionClick();
              setState(() => replyTo = m);
              if (customKb) setState(() => kbOpen = true);
              focus.requestFocus();
            },
            onPlay: () => _play(m),
            onRetry: () => eng.retry(m.id),
            onImage: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => _ImageView(path: m.mediaPath!))),
          ),
        ]);
      },
    );
  }

  Widget _replyBar(OneUi o) => Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        decoration: BoxDecoration(color: o.composerField, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          Container(width: 3, height: 32, decoration: BoxDecoration(color: o.send, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(replyTo!.outgoing ? 'Vous' : title,
                  style: TextStyle(color: o.send, fontSize: 13, fontWeight: FontWeight.w600)),
              Text(replyTo!.preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: o.sub, fontSize: 14)),
            ]),
          ),
          IconButton(icon: Icon(Icons.close, color: o.sub, size: 20), onPressed: () => setState(() => replyTo = null)),
        ]),
      );

  Widget _recordBar(OneUi o) => Padding(
        padding: EdgeInsets.fromLTRB(10, 6, 10, 8 + MediaQuery.of(context).padding.bottom),
        child: Row(children: [
          IconButton(icon: Icon(Icons.delete_outline, color: o.text), onPressed: () => _stopRecord(send: false)),
          Expanded(
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: o.composerField, borderRadius: BorderRadius.circular(26)),
              child: Row(children: [
                Container(width: 10, height: 10, decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Text('Enregistrement  0:${two(recSecs)} / 1:00', style: TextStyle(color: o.text, fontSize: 15)),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          _sendBtn(o, () => _stopRecord(send: true)),
        ]),
      );

  Widget _sendBtn(OneUi o, VoidCallback f) => Material(
        color: o.send, shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(), onTap: f,
          child: const SizedBox(width: 46, height: 46, child: Icon(Icons.send_outlined, color: Colors.white, size: 22)),
        ),
      );

  Widget _composer(OneUi o) {
    final hasText = ctl.text.trim().isNotEmpty;
    final bottomPad = (customKb && kbOpen) ? 6.0 : 8 + MediaQuery.of(context).padding.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(6, 6, 10, bottomPad),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        _roundIcon(o, Icons.image_outlined, () => _pickImage(ImageSource.gallery)),
        _roundIcon(o, Icons.photo_camera_outlined, () => _pickImage(ImageSource.camera)),
        _roundIcon(o, Icons.add, () => _plusMenu(o)),
        const SizedBox(width: 2),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.only(left: 16, right: 6),
            decoration: BoxDecoration(color: o.composerField, borderRadius: BorderRadius.circular(26)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(
                child: TextField(
                  controller: ctl,
                  focusNode: focus,
                  minLines: 1,
                  maxLines: 5,
                  keyboardType: customKb ? TextInputType.none : TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  showCursor: true,
                  style: TextStyle(color: o.text, fontSize: 17),
                  cursorColor: o.send,
                  onTap: () {
                    if (customKb) setState(() => kbOpen = true);
                  },
                  decoration: InputDecoration(
                    hintText: 'Message',
                    hintStyle: TextStyle(color: o.sub, fontSize: 17),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              GestureDetector(
                onTap: () {
                  if (customKb) {
                    setState(() => kbOpen = true);
                    focus.requestFocus();
                    WidgetsBinding.instance.addPostFrameCallback((_) => kbKey.currentState?.showEmoji());
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.emoji_emotions_outlined, color: o.sub, size: 24),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        hasText
            ? _sendBtn(o, _send)
            : IconButton(
                onPressed: _toggleRecord,
                icon: Icon(Icons.graphic_eq, color: o.text, size: 28),
                padding: const EdgeInsets.all(9),
              ),
      ]),
    );
  }

  Widget _roundIcon(OneUi o, IconData i, VoidCallback f) =>
      IconButton(onPressed: f, icon: Icon(i, color: o.text, size: 26), visualDensity: VisualDensity.compact);

  void _plusMenu(OneUi o) {
    showModalBottomSheet(
      context: context,
      backgroundColor: o.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Icon(Icons.mic_none, color: o.text),
            title: Text('Message vocal', style: TextStyle(color: o.text)),
            onTap: () {
              Navigator.pop(c);
              _toggleRecord();
            },
          ),
          ListTile(
            leading: Icon(Icons.image_outlined, color: o.text),
            title: Text('Photo de la galerie', style: TextStyle(color: o.text)),
            onTap: () {
              Navigator.pop(c);
              _pickImage(ImageSource.gallery);
            },
          ),
          ListTile(
            leading: Icon(Icons.schedule_send_outlined, color: o.text),
            title: Text('Programmer l\'envoi', style: TextStyle(color: o.text)),
            onTap: () {
              Navigator.pop(c);
              _schedule();
            },
          ),
          if (st.funEffects)
          ListTile(
            leading: Icon(Icons.celebration_outlined, color: o.text),
            title: Text('Lancer des confettis', style: TextStyle(color: o.text)),
            onTap: () {
              Navigator.pop(c);
              _fx(FunKind.confetti);
            },
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _MessageRow extends StatefulWidget {
  final Msg m;
  final OneUi o;
  final bool tight, isLastOut, playing, bigEmoji, otpChips, starred;
  final String highlight;
  final List<Reaction> reactions;
  final Msg? replied;
  final VoidCallback onLong, onReply, onPlay, onRetry, onImage;
  const _MessageRow({
    super.key, required this.m, required this.o, required this.tight, required this.reactions,
    required this.isLastOut, required this.playing, required this.bigEmoji, required this.otpChips,
    required this.starred, required this.highlight, required this.replied, required this.onLong,
    required this.onReply, required this.onPlay, required this.onRetry, required this.onImage,
  });
  @override
  State<_MessageRow> createState() => _MessageRowState();
}

class _MessageRowState extends State<_MessageRow> with SingleTickerProviderStateMixin {
  double dx = 0;
  late final AnimationController pop =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 260))..forward();

  @override
  void dispose() {
    pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m, o = widget.o;
    final out = m.outgoing;
    final big = widget.bigEmoji && !m.isMms && isBigEmoji(m.body) && m.replyPreview == null;
    final failed = out && m.status == St.failed;
    final queued = out && (m.status == St.queued || m.status == St.sending);
    final scheduled = queued && m.timestamp > DateTime.now().millisecondsSinceEpoch + 5000;

    final time = Row(mainAxisSize: MainAxisSize.min, children: [
      if (widget.starred) Padding(padding: const EdgeInsets.only(right: 3), child: Icon(Icons.star, size: 12, color: o.sub)),
      Text(hhmm(m.time), style: TextStyle(color: o.sub, fontSize: 11)),
    ]);
    final bubble = _bubble(big);

    final row = Row(
      mainAxisAlignment: out ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (out) ...[
          if (failed)
            GestureDetector(
              onTap: widget.onRetry,
              child: const Padding(
                padding: EdgeInsets.only(right: 6, bottom: 6),
                child: Icon(Icons.error, color: Color(0xFFE5484D), size: 20),
              ),
            )
          else if (queued)
            Padding(padding: const EdgeInsets.only(right: 6, bottom: 8), child: Icon(Icons.schedule, size: 18, color: o.sub))
          else
            Padding(padding: const EdgeInsets.only(right: 6, bottom: 4), child: time),
        ],
        Flexible(child: bubble),
        if (!out) Padding(padding: const EdgeInsets.only(left: 6, bottom: 4), child: time),
      ],
    );

    return Padding(
      padding: EdgeInsets.only(top: widget.tight ? 2 : 8, bottom: widget.reactions.isEmpty ? 0 : 12),
      child: Column(crossAxisAlignment: out ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        GestureDetector(
          onLongPress: widget.onLong,
          onHorizontalDragUpdate: (d) => setState(() => dx = (dx + d.delta.dx).clamp(0.0, 70.0)),
          onHorizontalDragEnd: (_) {
            if (dx > 48) widget.onReply();
            setState(() => dx = 0);
          },
          onHorizontalDragCancel: () => setState(() => dx = 0),
          child: Stack(alignment: Alignment.centerLeft, children: [
            if (dx > 8)
              Opacity(opacity: (dx / 60).clamp(0, 1), child: Icon(Icons.reply, color: o.sub, size: 22)),
            Transform.translate(offset: Offset(dx, 0), child: row),
          ]),
        ),
        if (widget.isLastOut && out) _statusText(o, m),
      ]),
    );
  }

  Widget _statusText(OneUi o, Msg m) {
    String? t;
    Color c = o.sub;
    switch (m.status) {
      case St.queued:
        t = m.timestamp > DateTime.now().millisecondsSinceEpoch + 5000 ? 'Programmé · ${dayLabel(m.time)} ${hhmm(m.time)}' : 'En attente de réseau';
        break;
      case St.sending:
        t = 'Envoi…';
        break;
      case St.failed:
        t = 'Échec — touchez pour renvoyer';
        c = const Color(0xFFE5484D);
        break;
      case St.delivered:
        t = 'Remis';
        break;
      default:
        return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2, right: 4),
      child: GestureDetector(
        onTap: m.status == St.failed ? widget.onRetry : null,
        child: Text(t, style: TextStyle(color: c, fontSize: 11)),
      ),
    );
  }

  Widget _bubble(bool big) {
    final m = widget.m, o = widget.o;
    final out = m.outgoing;
    final max = MediaQuery.of(context).size.width * 0.72;

    if (big) {
      return ScaleTransition(
        scale: CurvedAnimation(parent: pop, curve: Curves.elasticOut),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text(m.body.trim(), style: const TextStyle(fontSize: 52))),
      );
    }

    final fg = out ? o.sentText : o.recvText;
    final children = <Widget>[];

    if (m.replyPreview != null) {
      children.add(Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        decoration: BoxDecoration(
          color: (out ? Colors.white : Colors.black).withOpacity(out ? 0.14 : 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border(left: BorderSide(color: out ? Colors.white70 : o.send, width: 3)),
        ),
        child: Text(m.replyPreview!, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: fg.withOpacity(0.8), fontSize: 13)),
      ));
    }

    if (m.isImage && m.mediaPath != null) {
      children.add(GestureDetector(
        onTap: widget.onImage,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.file(File(m.mediaPath!), width: 220, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(width: 220, height: 120, color: Colors.black12, child: const Icon(Icons.broken_image))),
        ),
      ));
    } else if (m.isAudio) {
      final secs = (m.durationMs / 1000).round();
      children.add(Row(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          onTap: widget.onPlay,
          child: Container(
            width: 36, height: 36,
            decoration: BoxDecoration(shape: BoxShape.circle, color: fg.withOpacity(0.18)),
            child: Icon(widget.playing ? Icons.pause : Icons.play_arrow, color: fg),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 90, height: 24,
          child: CustomPaint(painter: _WavePainter(fg.withOpacity(0.8), m.id)),
        ),
        const SizedBox(width: 8),
        Text('${secs ~/ 60}:${two(secs % 60)}', style: TextStyle(color: fg, fontSize: 13)),
      ]));
    }

    if (m.body.isNotEmpty) {
      if (children.isNotEmpty) children.add(const SizedBox(height: 6));
      children.add(_BodyText(m.body, fg, o.link, out ? Colors.white : o.link, widget.highlight));
      final code = widget.otpChips && !out ? RegExp(r'(?<!\d)(\d{4,8})(?!\d)').firstMatch(m.body) : null;
      if (code != null && RegExp(r'code|otp|vérif|verif|sécurité|password|mot de passe', caseSensitive: false).hasMatch(m.body)) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 8),
          child: GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: code.group(1)!));
              toast(context, 'Code copié');
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: o.accent.withOpacity(.18), borderRadius: BorderRadius.circular(16)),
              child: Text('Copier ${code.group(1)}', style: TextStyle(color: o.accent, fontWeight: FontWeight.w600, fontSize: 14)),
            ),
          ),
        ));
      }
    }

    final bubble = Container(
      constraints: BoxConstraints(maxWidth: max),
      padding: m.isImage && m.body.isEmpty && m.replyPreview == null
          ? const EdgeInsets.all(4)
          : const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      decoration: BoxDecoration(color: out ? o.sentBubble : o.recvBubble, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children),
    );

    if (widget.reactions.isEmpty) return bubble;
    return Stack(clipBehavior: Clip.none, children: [
      Padding(padding: const EdgeInsets.only(bottom: 0), child: bubble),
      Positioned(
        bottom: -14,
        left: out ? 8 : null,
        right: out ? null : 8,
        child: Row(children: [
          for (final r in widget.reactions)
            Container(
              margin: const EdgeInsets.only(right: 3),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: o.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: r.fromMe ? o.send : o.divider, width: 1.2),
              ),
              child: Text(r.emoji, style: const TextStyle(fontSize: 14)),
            ),
        ]),
      ),
    ]);
  }
}

class _WavePainter extends CustomPainter {
  final Color c;
  final int seed;
  _WavePainter(this.c, this.seed);
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = c..strokeWidth = 3..strokeCap = StrokeCap.round;
    const n = 18;
    for (var i = 0; i < n; i++) {
      final h = 5 + ((seed * 31 + i * 17) % 13) / 13 * (s.height - 5);
      final x = i * s.width / (n - 1);
      canvas.drawLine(Offset(x, s.height / 2 - h / 2), Offset(x, s.height / 2 + h / 2), p);
    }
  }

  @override
  bool shouldRepaint(_WavePainter o) => false;
}

class _ImageView extends StatelessWidget {
  final String path;
  const _ImageView({required this.path});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: Center(child: InteractiveViewer(child: Image.file(File(path)))),
      );
}

/// Texte d'un message : liens cliquables + surbrillance de la recherche.
class _BodyText extends StatelessWidget {
  final String text, hl;
  final Color fg, link, linkOut;
  const _BodyText(this.text, this.fg, this.link, this.linkOut, this.hl);
  static final _url = RegExp(r'((https?://|www\.)[^\s]+)', caseSensitive: false);

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var i = 0;
    void plain(String t) {
      if (t.isEmpty) return;
      if (hl.isEmpty) {
        spans.add(TextSpan(text: t));
        return;
      }
      final low = t.toLowerCase();
      var j = 0;
      while (true) {
        final k = low.indexOf(hl, j);
        if (k < 0) {
          spans.add(TextSpan(text: t.substring(j)));
          break;
        }
        spans.add(TextSpan(text: t.substring(j, k)));
        spans.add(TextSpan(text: t.substring(k, k + hl.length), style: const TextStyle(backgroundColor: Color(0xFFFFE066), color: Colors.black)));
        j = k + hl.length;
      }
    }

    for (final m in _url.allMatches(text)) {
      plain(text.substring(i, m.start));
      final u = m.group(0)!;
      spans.add(TextSpan(
        text: u,
        style: TextStyle(color: fg, decoration: TextDecoration.underline),
        recognizer: TapGestureRecognizer()
          ..onTap = () => launchUrl(Uri.parse(u.startsWith('http') ? u : 'https://$u'), mode: LaunchMode.externalApplication),
      ));
      i = m.end;
    }
    plain(text.substring(i));
    return Text.rich(TextSpan(style: TextStyle(color: fg, fontSize: 16, height: 1.25), children: spans));
  }
}
