import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/store.dart';
import '../theme/one_ui.dart';
import 'autocorrect.dart';
import 'emoji_data.dart';
import 'layouts.dart';

enum _Page { letters, sym1, sym2, emoji, fun }

final _wordRe = RegExp(r"[\p{L}\p{M}'’]+$", unicode: true);
const _separators = {' ', '.', ',', ';', ':', '!', '?', ')', '"', '\n', '…'};

class _Corr {
  final String original, corrected, sep;
  const _Corr(this.original, this.corrected, this.sep);
}

/// Clavier maison style Samsung : rapide (réagit au toucher), multilingue, avec autocorrection.
class BulleKeyboard extends StatefulWidget {
  final TextEditingController controller;
  final AppState state;
  final VoidCallback? onEnter;
  const BulleKeyboard({super.key, required this.controller, required this.state, this.onEnter});

  static const double height = 336;

  @override
  State<BulleKeyboard> createState() => BulleKeyboardState();
}

class BulleKeyboardState extends State<BulleKeyboard> {
  final ac = AutoCorrect();
  final rootKey = GlobalKey();
  _Page page = _Page.letters;
  int shift = 0; // 0 off, 1 une fois, 2 verrouillé
  bool manualShift = false;
  bool toolbar = false;
  bool listening = false;
  int emojiTab = 0; // 0 = récents
  List<String> recents = [];
  List<Suggestion> sugg = [];
  _Corr? last;
  DateTime lastSpace = DateTime(2000);
  String langLabelFlash = '';
  String _langKey = '';

  // popup accents
  List<String>? popAlts;
  Offset popPos = Offset.zero;
  int popSel = 0;
  static const double popItemW = 42;

  final stt = SpeechToText();
  TextEditingController get ctl => widget.controller;
  AppState get st => widget.state;

  @override
  void initState() {
    super.initState();
    ctl.addListener(_onText);
    st.addListener(_onState);
    recents = st.prefs?.getStringList('kb_recent_emoji') ?? [];
    _initAc();
  }

  Future<void> _initAc() async {
    if (st.prefs != null) await ac.init(st.prefs!);
    await _syncLang();
    _onText();
  }

  Future<void> _syncLang() async {
    final k = '${st.kbLang}|${st.kbLangs.join(',')}';
    if (k == _langKey) return;
    _langKey = k;
    await ac.setLangs(st.kbLangs, st.kbLang);
    if (mounted) setState(() {});
  }

  void _onState() {
    _syncLang();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ctl.removeListener(_onText);
    st.removeListener(_onState);
    stt.cancel();
    super.dispose();
  }

  void showEmoji() => setState(() {
        page = _Page.emoji;
        toolbar = false;
      });

  void showLetters() => setState(() => page = _Page.letters);

  // ---------- accès au texte ----------
  String get text => ctl.text;
  int get cursor {
    final s = ctl.selection;
    return s.isValid ? s.start : text.length;
  }

  String get before => text.substring(0, cursor.clamp(0, text.length));

  void _replace(int start, int end, String s) {
    final t = text;
    final nt = t.replaceRange(start, end, s);
    ctl.value = TextEditingValue(text: nt, selection: TextSelection.collapsed(offset: start + s.length));
  }

  void insert(String s) {
    final sel = ctl.selection;
    final st0 = sel.isValid ? sel.start : text.length;
    final en0 = sel.isValid ? sel.end : text.length;
    _replace(st0, en0, s);
  }

  // ---------- réaction aux changements de texte ----------
  void _onText() {
    if (!mounted) return;
    final b = before;
    if (shift != 2 && !manualShift) {
      final need = b.isEmpty || RegExp(r'([.!?…]\s+|\n)$').hasMatch(b) || RegExp(r'^\s*$').hasMatch(b);
      final ns = need ? 1 : 0;
      if (ns != shift) shift = ns;
    }
    final m = _wordRe.firstMatch(b);
    var cur = m?.group(0) ?? '';
    cur = cur.contains(RegExp(r"['’]")) ? cur.substring(cur.lastIndexOf(RegExp(r"['’]")) + 1) : cur;
    final head = m == null ? b : b.substring(0, m.start);
    final prevMatch = RegExp(r"([\p{L}\p{M}'’]+)\s*$", unicode: true).firstMatch(head);
    final prev = prevMatch?.group(1) ?? '';
    final sentenceStart = head.trimRight().isEmpty || RegExp(r'[.!?…\n]\s*$').hasMatch(head);
    sugg = st.autoCorrect ? ac.suggest(cur, prev, sentenceStart: sentenceStart) : const [];
    setState(() {});
  }

  // ---------- retour tactile ----------
  void _feel() {
    if (st.hapticKeys) HapticFeedback.selectionClick();
  }

  // ---------- frappe ----------
  void _typeChar(String ch) {
    var out = ch;
    final isLetter = RegExp(r'\p{L}', unicode: true).hasMatch(ch);
    if (isLetter && shift > 0) out = ch.toUpperCase();
    if (_separators.contains(out)) {
      _commitWord(out);
    } else {
      last = null;
      insert(out);
    }
    if (isLetter) manualShift = false;
    if (shift == 1 && isLetter) {
      shift = 0;
      manualShift = false;
    }
    setState(() {});
  }

  /// Applique l'autocorrection au mot qui précède le curseur, puis insère le séparateur.
  void _commitWord(String sep) {
    final b = before;
    final m = _wordRe.firstMatch(b);
    last = null;
    if (m != null) {
      var word = m.group(0)!;
      var start = m.start;
      final ap = word.lastIndexOf(RegExp(r"['’]"));
      if (ap >= 0) {
        start += ap + 1;
        word = word.substring(ap + 1);
      }
      if (word.isNotEmpty) {
        final head = b.substring(0, m.start);
        final prevMatch = RegExp(r"([\p{L}\p{M}'’]+)\s*$", unicode: true).firstMatch(head);
        final sentenceStart = head.trimRight().isEmpty || RegExp(r'[.!?…\n]\s*$').hasMatch(head);
        String? fix;
        if (st.autoCorrect) fix = ac.bestCorrection(word, sentenceStart: sentenceStart);
        if (fix != null && fix != word && !(fix.endsWith("'"))) {
          _replace(start, cursor, fix);
          last = _Corr(word, fix, sep);
          word = fix;
        } else {
          ac.learn(word);
        }
        if (prevMatch != null) ac.learnPair(prevMatch.group(1)!, word);
      }
    }
    insert(sep);
  }

  void _space() {
    final now = DateTime.now();
    final b = before;
    if (now.difference(lastSpace).inMilliseconds < 550 &&
        RegExp(r'[\p{L}\p{N})] $', unicode: true).hasMatch(b)) {
      // double espace → « . »
      _replace(cursor - 1, cursor, '. ');
      last = null;
      lastSpace = DateTime(2000);
      setState(() {});
      return;
    }
    lastSpace = now;
    _typeChar(' ');
  }

  void _backspace() {
    final sel = ctl.selection;
    if (sel.isValid && !sel.isCollapsed) {
      _replace(sel.start, sel.end, '');
      last = null;
      return;
    }
    final c = last;
    if (c != null && before.endsWith(c.corrected + c.sep)) {
      // Annule l'autocorrection : on remet le mot d'origine et on ne le corrigera plus.
      final n = (c.corrected + c.sep).length;
      _replace(cursor - n, cursor, c.original);
      ac.forceLearn(c.original);
      last = null;
      return;
    }
    last = null;
    final b = before;
    if (b.isEmpty) return;
    final nb = b.characters.skipLast(1).toString();
    _replace(nb.length, b.length, '');
  }

  void _enter() {
    last = null;
    _commitWord('\n');
  }

  void _pickSuggestion(Suggestion s) {
    _feel();
    final b = before;
    final m = _wordRe.firstMatch(b);
    var start = cursor;
    if (m != null) {
      final w = m.group(0)!;
      final ap = w.lastIndexOf(RegExp(r"['’]"));
      start = m.start + (ap >= 0 ? ap + 1 : 0);
      final prevMatch = RegExp(r"([\p{L}\p{M}'’]+)\s*$", unicode: true).firstMatch(b.substring(0, m.start));
      if (prevMatch != null) ac.learnPair(prevMatch.group(1)!, s.word);
    } else {
      final pm = RegExp(r"([\p{L}\p{M}'’]+)\s*$", unicode: true).firstMatch(b);
      if (pm != null) ac.learnPair(pm.group(1)!, s.word);
    }
    _replace(start, cursor, '${s.word} ');
    last = null;
    setState(() {});
  }

  void _insertEmoji(String e) {
    _feel();
    insert(e);
    last = null;
    recents.remove(e);
    recents.insert(0, e);
    if (recents.length > 32) recents.removeLast();
    st.prefs?.setStringList('kb_recent_emoji', recents);
    setState(() {});
  }

  void _moveCursor(int steps) {
    final c = (cursor + steps).clamp(0, text.length);
    ctl.selection = TextSelection.collapsed(offset: c);
    last = null;
  }

  void _cycleLang() {
    final l = st.kbLangs;
    if (l.length < 2) return;
    final i = l.indexOf(st.kbLang);
    final n = l[(i + 1) % l.length];
    st.setString('kbLang', n);
    langLabelFlash = kbLayouts[n]?.name ?? n;
    Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => langLabelFlash = '');
    });
    _feel();
  }

  Future<void> _dictate() async {
    if (listening) {
      await stt.stop();
      setState(() => listening = false);
      return;
    }
    final ok = await stt.initialize(onStatus: (s) {
      if ((s == 'done' || s == 'notListening') && mounted) setState(() => listening = false);
    }, onError: (_) {
      if (mounted) setState(() => listening = false);
    });
    if (!ok) return;
    setState(() => listening = true);
    await stt.listen(
      localeId: kbLayouts[st.kbLang]?.locale,
      listenOptions: SpeechListenOptions(partialResults: false, cancelOnError: true),
      onResult: (r) {
        if (r.finalResult && r.recognizedWords.isNotEmpty) {
          final w = r.recognizedWords;
          final b = before;
          final sp = b.isEmpty || b.endsWith(' ') || b.endsWith('\n') ? '' : ' ';
          insert('$sp$w ');
        }
      },
    );
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData('text/plain');
    if (d?.text != null) insert(d!.text!);
  }

  // ---------- popup accents ----------
  void _showPopup(Rect keyRect, List<String> alts) {
    final box = rootKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final tl = box.globalToLocal(keyRect.topLeft);
    final width = alts.length * popItemW;
    var x = tl.dx + keyRect.width / 2 - width / 2;
    x = x.clamp(4.0, box.size.width - width - 4);
    setState(() {
      popAlts = alts;
      popPos = Offset(x, tl.dy - 58);
      popSel = ((tl.dx + keyRect.width / 2 - x) / popItemW).floor().clamp(0, alts.length - 1);
    });
    _feel();
  }

  void _movePopup(Offset global) {
    final box = rootKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || popAlts == null) return;
    final l = box.globalToLocal(global);
    final i = ((l.dx - popPos.dx) / popItemW).floor().clamp(0, popAlts!.length - 1);
    if (i != popSel) {
      setState(() => popSel = i);
      _feel();
    }
  }

  void _endPopup(bool commit) {
    final alts = popAlts;
    if (alts == null) return;
    final c = alts[popSel];
    setState(() => popAlts = null);
    if (commit) {
      if (c.length == 1) {
        _typeChar(c);
      } else {
        insert(c);
      }
    }
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    final bottom = MediaQuery.of(context).padding.bottom;
    return Container(
      key: rootKey,
      color: o.kbBg,
      padding: EdgeInsets.fromLTRB(4, 0, 4, 4 + bottom),
      child: SizedBox(
        height: BulleKeyboard.height,
        child: Stack(clipBehavior: Clip.none, children: [
          Column(children: [
            _strip(o),
            Expanded(child: _body(o)),
          ]),
          if (popAlts != null) _popup(o),
        ]),
      ),
    );
  }

  Widget _popup(OneUi o) => Positioned(
        left: popPos.dx,
        top: popPos.dy,
        child: Material(
          elevation: 8,
          color: o.kbKey,
          borderRadius: BorderRadius.circular(14),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < popAlts!.length; i++)
              Container(
                width: popItemW, height: 50, alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: i == popSel ? o.accent : Colors.transparent, borderRadius: BorderRadius.circular(12)),
                child: Text(popAlts![i],
                    style: TextStyle(fontSize: 24, color: i == popSel ? Colors.white : o.kbText)),
              ),
          ]),
        ),
      );

  // Barre du haut : rangée de pastilles rondes (hors saisie) ou suggestions (pendant la saisie).
  Widget _strip(OneUi o) {
    Widget circle(IconData i, VoidCallback f, {bool active = false}) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _feel();
            f();
          },
          child: Container(
            width: 42, height: 42,
            decoration: BoxDecoration(shape: BoxShape.circle, color: active ? o.kbBlue : o.kbCircle),
            child: Icon(i, size: 22, color: active ? Colors.white : o.kbText),
          ),
        );
    final items = sugg;
    if (items.isEmpty) {
      return SizedBox(
        height: 54,
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          circle(Icons.auto_awesome_outlined, () => setState(() => page = _Page.fun)),
          circle(Icons.emoji_emotions_outlined, () => setState(() => page = _Page.emoji)),
          circle(Icons.translate, _cycleLang),
          circle(Icons.content_paste, _paste),
          circle(Icons.settings_outlined, () => _settings(context)),
          circle(listening ? Icons.mic : Icons.more_horiz, _dictate, active: listening),
        ]),
      );
    }
    return SizedBox(
      height: 54,
      child: Row(children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) Container(width: 1, height: 22, color: o.kbText.withOpacity(0.18)),
          Expanded(
            child: i < items.length
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _pickSuggestion(items[i]),
                    child: Center(
                      child: Text(items[i].word,
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 17, color: o.kbText,
                              fontWeight: items[i].isCorrection ? FontWeight.w600 : FontWeight.w400)),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ]),
    );
  }

  Widget _body(OneUi o) {
    switch (page) {
      case _Page.letters:
        return _letters(o);
      case _Page.sym1:
      case _Page.sym2:
        return _symbols(o);
      case _Page.emoji:
        return _emoji(o);
      case _Page.fun:
        return _fun(o);
    }
  }

  List<Widget> _numberRow(OneUi o) => [
        SizedBox(
          height: 44,
          child: Row(children: [
            for (final n in numberRow)
              _K(
                label: n, flex: 10, fontSize: 19, color: o.kbKey, fg: o.kbText, preview: true, o: o,
                alts: numberAlts[n]?.split('').toList(),
                onDown: _feel, onTap: () => _typeChar(n), onLongStart: _showPopup, onLongMove: _movePopup, onLongEnd: _endPopup,
              ),
          ]),
        ),
      ];

  Widget _letters(OneUi o) {
    final lay = kbLayouts[st.kbLang] ?? kbLayouts['en']!;
    final acc = kbAccents[st.kbLang] ?? const {};
    Widget letter(String ch) => _K(
          label: ch.toUpperCase(),
          flex: 10, fontSize: 22, color: o.kbKey, fg: o.kbText, preview: true, o: o,
          alts: acc[ch]?.split('').map((e) => shift > 0 ? e.toUpperCase() : e).toList(),
          onDown: _feel,
          onTap: () => _typeChar(ch),
          onLongStart: _showPopup, onLongMove: _movePopup, onLongEnd: _endPopup,
        );
    final r1 = lay.rows[0].split('');
    final r2 = lay.rows[1].split('');
    final r3 = lay.rows[2].split('');
    return Column(children: [
      ..._numberRow(o),
      Expanded(child: Row(children: [for (final c in r1) letter(c)])),
      Expanded(
        child: Row(children: [
          if (r2.length < 10) const Spacer(flex: 5),
          for (final c in r2) letter(c),
          if (r2.length < 10) const Spacer(flex: 5),
        ]),
      ),
      Expanded(
        child: Row(children: [
          _K(
            icon: shift == 2 ? Icons.upload : (shift == 1 ? Icons.arrow_upward : Icons.arrow_upward_outlined),
            flex: 15, color: shift > 0 ? o.kbKeyAlt : o.kbKeyAlt, fg: shift > 0 ? o.kbBlue : o.kbText, o: o,
            onDown: _feel,
            onTap: () => setState(() {
              final now = DateTime.now();
              if (shift == 2) {
                shift = 0;
                manualShift = false;
              } else if (shift == 1 && now.difference(_lastShiftTap).inMilliseconds < 400) {
                shift = 2;
              } else if (shift == 1) {
                shift = 0;
                manualShift = false;
              } else {
                shift = 1;
                manualShift = true;
              }
              _lastShiftTap = now;
            }),
          ),
          for (final c in r3) letter(c),
          _K(icon: Icons.backspace_outlined, flex: 15, color: o.kbKeyAlt, fg: o.kbText, o: o, repeat: true, onDown: _feel, onTap: () {
            _backspace();
            setState(() {});
          }),
        ]),
      ),
      Expanded(child: _bottomRow(o, lettersMode: true)),
    ]);
  }

  DateTime _lastShiftTap = DateTime(2000);

  Widget _bottomRow(OneUi o, {required bool lettersMode}) {
    final lay = kbLayouts[st.kbLang] ?? kbLayouts['en']!;
    final langs = st.kbLangs;
    final spaceLabel = langLabelFlash.isNotEmpty ? langLabelFlash : lay.name;
    return Row(children: [
      _K(
        label: lettersMode ? '!#1' : 'ABC', flex: 14, fontSize: 16, color: o.kbKeyAlt, fg: o.kbText, o: o, onDown: _feel,
        onTap: () => setState(() => page = lettersMode ? _Page.sym1 : _Page.letters),
      ),
      _K(icon: Icons.language, flex: 12, color: o.kbKeyAlt, fg: o.kbText, o: o, onDown: _feel, onTap: _cycleLang),
      _K(label: ',', flex: 10, fontSize: 22, color: o.kbKey, fg: o.kbText, o: o, onDown: _feel, onTap: () => _typeChar(',')),
      _K(
        label: spaceLabel, flex: 36, fontSize: 14, color: o.kbKey, fg: o.kbText.withOpacity(0.7), o: o,
        onDown: _feel, onTap: _space,
        onDrag: _moveCursor, onLong: _cycleLang,
      ),
      _K(label: '.', flex: 10, fontSize: 22, color: o.kbKey, fg: o.kbText, o: o, onDown: _feel, onTap: () => _typeChar('.')),
      _K(icon: Icons.subdirectory_arrow_left, flex: 14, color: o.kbKeyAlt, fg: o.kbText, o: o, onDown: _feel, onTap: () {
        _enter();
        setState(() {});
      }),
    ]);
  }

  Widget _symbols(OneUi o) {
    final p1 = page == _Page.sym1;
    final rows = p1 ? symbols1 : symbols2;
    Widget sym(String ch) => _K(
          label: ch, flex: 10, fontSize: 21, color: o.kbKey, fg: o.kbText, preview: true, o: o, onDown: _feel,
          onTap: () {
            last = null;
            if (_separators.contains(ch)) {
              _commitWord(ch);
            } else {
              insert(ch);
            }
            setState(() {});
          },
        );
    final r3 = p1 ? symbolsRow3a : symbolsRow3b;
    return Column(children: [
      ..._numberRow(o),
      Expanded(child: Row(children: [for (final c in rows[0]) sym(c)])),
      Expanded(child: Row(children: [const Spacer(flex: 5), for (final c in rows[1]) sym(c), const Spacer(flex: 5)])),
      Expanded(
        child: Row(children: [
          _K(label: p1 ? '=\\<' : '?123', flex: 15, fontSize: 14, color: o.kbKeyAlt, fg: o.kbText, o: o, onDown: _feel,
              onTap: () => setState(() => page = p1 ? _Page.sym2 : _Page.sym1)),
          for (final c in r3) sym(c),
          _K(icon: Icons.backspace_outlined, flex: 15, color: o.kbKeyAlt, fg: o.kbText, o: o, repeat: true, onDown: _feel,
              onTap: () {
                _backspace();
                setState(() {});
              }),
        ]),
      ),
      Expanded(child: _bottomRow(o, lettersMode: false)),
    ]);
  }

  Widget _emoji(OneUi o) {
    final cats = emojiCategories;
    final items = emojiTab == 0 ? recents : cats[emojiTab - 1].items;
    return Column(children: [
      SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          _tab(o, 0, '🕘'),
          for (var i = 0; i < cats.length; i++) _tab(o, i + 1, cats[i].icon),
        ]),
      ),
      Expanded(
        child: items.isEmpty
            ? Center(child: Text('Aucun emoji récent', style: TextStyle(color: o.kbText.withOpacity(0.6))))
            : GridView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 46, mainAxisExtent: 46),
                itemCount: items.length,
                itemBuilder: (c, i) => Listener(
                  onPointerDown: (_) => _insertEmoji(items[i]),
                  child: Center(child: Text(items[i], style: const TextStyle(fontSize: 28))),
                ),
              ),
      ),
      SizedBox(
        height: 50,
        child: Row(children: [
          _K(label: 'ABC', flex: 15, fontSize: 15, color: o.kbKeyAlt, fg: o.kbText, o: o, onDown: _feel,
              onTap: () => setState(() => page = _Page.letters)),
          const Spacer(flex: 55),
          _K(icon: Icons.backspace_outlined, flex: 15, color: o.kbKeyAlt, fg: o.kbText, o: o, repeat: true, onDown: _feel,
              onTap: () {
                _backspace();
                setState(() {});
              }),
        ]),
      ),
    ]);
  }

  Widget _tab(OneUi o, int i, String icon) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => emojiTab = i),
        child: Container(
          width: 44, alignment: Alignment.center,
          decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: emojiTab == i ? o.accent : Colors.transparent, width: 3))),
          child: Text(icon, style: const TextStyle(fontSize: 22)),
        ),
      );

  Widget _fun(OneUi o) {
    final phrases = quickPhrases[st.kbLang] ?? quickPhrases['en']!;
    Widget chip(String s, {double fs = 16}) => Listener(
          onPointerDown: (_) {
            _feel();
            insert(s);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(color: o.kbKey, borderRadius: BorderRadius.circular(18)),
            child: Text(s, style: TextStyle(fontSize: fs, color: o.kbText)),
          ),
        );
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(8), children: [
          Text('Phrases rapides', style: TextStyle(color: o.kbText.withOpacity(0.6), fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final p in phrases) chip(p)]),
          const SizedBox(height: 14),
          Text('Kaomoji', style: TextStyle(color: o.kbText.withOpacity(0.6), fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final k in kaomojis) chip(k, fs: 15)]),
        ]),
      ),
      SizedBox(
        height: 50,
        child: Row(children: [
          _K(label: 'ABC', flex: 15, fontSize: 15, color: o.kbKeyAlt, fg: o.kbText, o: o, onDown: _feel,
              onTap: () => setState(() => page = _Page.letters)),
          const Spacer(flex: 55),
          _K(icon: Icons.backspace_outlined, flex: 15, color: o.kbKeyAlt, fg: o.kbText, o: o, repeat: true, onDown: _feel,
              onTap: () {
                _backspace();
                setState(() {});
              }),
        ]),
      ),
    ]);
  }

  void _settings(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: OneUi.of(context).card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (c) => KeyboardSettingsSheet(state: st),
    );
  }
}

/// Réglages du clavier (langues, correction, vibration).
class KeyboardSettingsSheet extends StatelessWidget {
  final AppState state;
  const KeyboardSettingsSheet({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    return AnimatedBuilder(
      animation: state,
      builder: (c, _) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 18, 20, 12), children: [
          Text('Clavier PyramidMessages', style: TextStyle(color: o.text, fontSize: 20, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Text('Langues', style: TextStyle(color: o.sub, fontSize: 14)),
          for (final l in kbLayouts.values)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.name, style: TextStyle(color: o.text)),
              value: state.kbLangs.contains(l.code),
              onChanged: (v) {
                final cur = [...state.kbLangs];
                if (v == true) {
                  cur.add(l.code);
                } else if (cur.length > 1) {
                  cur.remove(l.code);
                }
                state.setStringList('kbLangs', cur);
                if (!cur.contains(state.kbLang)) state.setString('kbLang', cur.first);
              },
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Correction automatique et suggestions', style: TextStyle(color: o.text)),
            value: state.autoCorrect, onChanged: (v) => state.setBool('autocorrect', v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Vibration des touches', style: TextStyle(color: o.text)),
            value: state.hapticKeys, onChanged: (v) => state.setBool('haptic', v),
          ),
        ]),
      ),
    );
  }
}

/// Une touche. Réagit au contact (Listener) sans attendre la reconnaissance d'un geste.
class _K extends StatefulWidget {
  final String? label;
  final IconData? icon;
  final int flex;
  final Color color, fg;
  final double fontSize;
  final bool preview, repeat;
  final List<String>? alts;
  final VoidCallback? onDown, onTap, onLong;
  final void Function(Rect, List<String>)? onLongStart;
  final void Function(Offset)? onLongMove;
  final void Function(bool)? onLongEnd;
  final void Function(int)? onDrag;
  final OneUi o;

  const _K({
    this.label, this.icon, required this.flex, required this.color, required this.fg, required this.o,
    this.fontSize = 18, this.preview = false, this.repeat = false, this.alts, this.onDown, this.onTap,
    this.onLong, this.onLongStart, this.onLongMove, this.onLongEnd, this.onDrag,
  });

  @override
  State<_K> createState() => _KState();
}

class _KState extends State<_K> {
  bool down = false;
  bool longFired = false;
  bool dragged = false;
  double dragAcc = 0, dragTotal = 0;
  Timer? t, rep;

  void _cancelTimers() {
    t?.cancel();
    rep?.cancel();
  }

  @override
  void dispose() {
    _cancelTimers();
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    setState(() => down = true);
    longFired = false;
    dragged = false;
    dragAcc = 0;
    dragTotal = 0;
    widget.onDown?.call();
    if (widget.repeat) {
      widget.onTap?.call();
      t = Timer(const Duration(milliseconds: 380), () {
        var n = 0;
        rep = Timer.periodic(const Duration(milliseconds: 55), (_) {
          n++;
          widget.onTap?.call();
          if (n % 8 == 0) widget.onDown?.call();
        });
      });
      return;
    }
    if (widget.alts != null && widget.alts!.isNotEmpty && widget.onLongStart != null) {
      t = Timer(const Duration(milliseconds: 360), () {
        longFired = true;
        final box = context.findRenderObject() as RenderBox?;
        if (box == null) return;
        widget.onLongStart!(box.localToGlobal(Offset.zero) & box.size, widget.alts!);
      });
    } else if (widget.onLong != null) {
      t = Timer(const Duration(milliseconds: 450), () {
        if (!dragged) {
          longFired = true;
          widget.onLong!();
        }
      });
    }
  }

  void _move(PointerMoveEvent e) {
    if (longFired) {
      widget.onLongMove?.call(e.position);
      return;
    }
    if (widget.onDrag != null) {
      dragTotal += e.delta.dx;
      if (dragTotal.abs() > 12) {
        dragged = true;
        t?.cancel();
        dragAcc += e.delta.dx;
        final steps = (dragAcc / 11).truncate();
        if (steps != 0) {
          widget.onDrag!(steps);
          dragAcc -= steps * 11;
        }
      }
    }
  }

  void _up(PointerUpEvent e) {
    _cancelTimers();
    setState(() => down = false);
    if (widget.repeat) return;
    if (longFired) {
      if (widget.alts != null) widget.onLongEnd?.call(true);
      return;
    }
    if (dragged) return;
    widget.onTap?.call();
  }

  void _cancel(PointerCancelEvent e) {
    _cancelTimers();
    setState(() => down = false);
    if (longFired && widget.alts != null) widget.onLongEnd?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.o;
    final bg = down ? Color.alphaBlend(Colors.black.withOpacity(o.dark ? 0.0 : 0.12), widget.color) : widget.color;
    final child = widget.icon != null
        ? Icon(widget.icon, size: 24, color: widget.fg)
        : Text(widget.label ?? '',
            maxLines: 1, overflow: TextOverflow.clip,
            style: TextStyle(fontSize: widget.fontSize, color: widget.fg, fontWeight: FontWeight.w400));
    return Expanded(
      flex: widget.flex,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _cancel,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 3.5),
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: o.dark ? null : const [BoxShadow(color: Color(0x22000000), offset: Offset(0, 1), blurRadius: 0.5)],
                ),
              ),
            ),
            child,
            if (down && widget.preview && !longFired && widget.label != null)
              Positioned(
                top: -58, left: -6, right: -6, height: 56,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: o.kbKey,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 8, offset: Offset(0, 2))],
                  ),
                  child: Text(widget.label!, style: TextStyle(fontSize: 30, color: o.kbText)),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
