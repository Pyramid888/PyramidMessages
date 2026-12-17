import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'layouts.dart';

/// Dictionnaire d'une langue : mots triés par fréquence + index par longueur.
class Dict {
  final String lang;
  final List<String> words = [];
  final Map<String, int> freq = {};
  final Map<int, List<String>> byLen = {};
  Dict(this.lang);

  bool has(String w) => freq.containsKey(w);

  static Future<Dict> load(String lang) async {
    final d = Dict(lang);
    try {
      final raw = await rootBundle.loadString('assets/dict/$lang.txt');
      for (final line in raw.split('\n')) {
        final i = line.lastIndexOf(' ');
        if (i <= 0) continue;
        final w = line.substring(0, i);
        d.words.add(w);
        d.freq[w] = int.tryParse(line.substring(i + 1)) ?? 300;
        (d.byLen[w.length] ??= []).add(w);
      }
    } catch (_) {}
    return d;
  }
}

class Suggestion {
  final String word;
  final bool isCorrection;
  const Suggestion(this.word, {this.isCorrection = false});
}

class Correction {
  final String original, corrected;
  const Correction(this.original, this.corrected);
}

/// Autocorrection + prédiction : distance de Damerau-Levenshtein pondérée
/// (touches voisines, accents oubliés, transpositions), fréquence, mots appris, bigrammes.
class AutoCorrect {
  final Map<String, Dict> _dicts = {};
  final Set<String> userWords = {};
  final Map<String, Map<String, int>> bigrams = {};
  final Map<String, int> _seen = {};
  SharedPreferences? _p;
  List<String> enabled = ['fr'];
  String lang = 'fr';

  Future<void> init(SharedPreferences p) async {
    _p = p;
    userWords.addAll(p.getStringList('kb_user') ?? const []);
    for (final s in p.getStringList('kb_bi') ?? const []) {
      final parts = s.split('\t');
      if (parts.length == 3) {
        (bigrams[parts[0]] ??= {})[parts[1]] = int.tryParse(parts[2]) ?? 1;
      }
    }
  }

  Future<void> setLangs(List<String> langs, String active) async {
    enabled = langs.isEmpty ? [active] : langs;
    lang = active;
    for (final l in {...enabled, active}) {
      if (!_dicts.containsKey(l)) _dicts[l] = await Dict.load(l);
    }
  }

  Dict? get _active => _dicts[lang];

  bool known(String w) {
    final lw = w.toLowerCase();
    if (userWords.contains(lw)) return true;
    for (final l in enabled) {
      if (_dicts[l]?.has(lw) ?? false) return true;
    }
    return false;
  }

  // --- apprentissage ---
  void learn(String word) {
    final w = word.toLowerCase();
    if (w.length < 2 || known(w)) return;
    final n = (_seen[w] ?? 0) + 1;
    _seen[w] = n;
    if (n >= 2) {
      userWords.add(w);
      _persistUser();
    }
  }

  void forceLearn(String word) {
    userWords.add(word.toLowerCase());
    _persistUser();
  }

  void learnPair(String prev, String next) {
    final a = prev.toLowerCase(), b = next.toLowerCase();
    if (a.isEmpty || b.isEmpty) return;
    final m = bigrams[a] ??= {};
    m[b] = (m[b] ?? 0) + 1;
    if (bigrams.length > 3000) bigrams.remove(bigrams.keys.first);
    if (m.length > 12) {
      final weakest = m.entries.reduce((x, y) => x.value <= y.value ? x : y).key;
      m.remove(weakest);
    }
    _persistBi();
  }

  void _persistUser() {
    final l = userWords.toList();
    _p?.setStringList('kb_user', l.length > 2000 ? l.sublist(l.length - 2000) : l);
  }

  int _biDirty = 0;
  void _persistBi() {
    if (++_biDirty % 20 != 0) return;
    final out = <String>[];
    bigrams.forEach((a, m) => m.forEach((b, c) => out.add('$a\t$b\t$c')));
    _p?.setStringList('kb_bi', out);
  }

  // --- prédiction ---
  List<String> complete(String prefix, {int max = 3}) {
    final d = _active;
    if (d == null || prefix.isEmpty) return const [];
    final p = prefix.toLowerCase();
    final out = <String>[];
    for (final w in userWords) {
      if (w.length > p.length && w.startsWith(p)) out.add(w);
      if (out.length >= 1) break;
    }
    for (final w in d.words) {
      if (w.length > p.length && w.startsWith(p)) {
        out.add(w);
        if (out.length >= max) break;
      }
    }
    return out.take(max).toList();
  }

  List<String> nextWords(String prev, {int max = 3}) {
    final out = <String>[];
    final m = bigrams[prev.toLowerCase()];
    if (m != null) {
      final e = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      out.addAll(e.take(max).map((e) => e.key));
    }
    const defaults = {
      'fr': ['je', 'le', 'ça', 'merci', 'et'],
      'en': ['I', 'the', 'you', 'thanks', 'and'],
      'es': ['yo', 'el', 'gracias', 'que', 'y'],
      'de': ['ich', 'der', 'danke', 'und', 'das'],
      'it': ['io', 'il', 'grazie', 'che', 'e'],
      'pt': ['eu', 'o', 'obrigado', 'que', 'e'],
      'nl': ['ik', 'de', 'dank', 'en', 'het'],
    };
    for (final w in defaults[lang] ?? const <String>[]) {
      if (out.length >= max) break;
      if (!out.contains(w)) out.add(w);
    }
    return out.take(max).toList();
  }

  // --- correction ---
  static const _rowsQwerty = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];
  static const _rowsAzerty = ['azertyuiop', 'qsdfghjklm', 'wxcvbn'];
  static const _rowsQwertz = ['qwertzuiop', 'asdfghjkl', 'yxcvbnm'];

  Map<String, math.Point<double>>? _pos;
  String? _posLang;

  Map<String, math.Point<double>> _positions() {
    if (_pos != null && _posLang == lang) return _pos!;
    final rows = kbLayouts[lang]?.rows ?? _rowsQwerty;
    final r = lang == 'fr'
        ? _rowsAzerty
        : lang == 'de'
            ? _rowsQwertz
            : _rowsQwerty;
    final src = rows.length == 3 ? r : _rowsQwerty;
    final m = <String, math.Point<double>>{};
    for (var y = 0; y < src.length; y++) {
      for (var x = 0; x < src[y].length; x++) {
        m[src[y][x]] = math.Point(x + y * 0.4, y.toDouble());
      }
    }
    _pos = m;
    _posLang = lang;
    return m;
  }

  static const _accentBase = {
    'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'î': 'i', 'ï': 'i', 'í': 'i', 'ì': 'i', 'ô': 'o', 'ö': 'o', 'ó': 'o', 'ò': 'o', 'õ': 'o',
    'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u', 'ç': 'c', 'ñ': 'n', 'ÿ': 'y', 'œ': 'o', 'æ': 'a',
  };

  String _fold(String c) => _accentBase[c] ?? c;

  double _sub(String a, String b) {
    if (a == b) return 0;
    if (_fold(a) == _fold(b)) return 0.2; // accent oublié : é/e, ç/c…
    final pa = _positions()[_fold(a)], pb = _positions()[_fold(b)];
    if (pa != null && pb != null) {
      final d = math.sqrt(math.pow(pa.x - pb.x, 2) + math.pow(pa.y - pb.y, 2));
      if (d <= 1.45) return 0.55; // touche voisine
    }
    return 1.0;
  }

  double _dist(String a, String b, double limit) {
    final n = a.length, m = b.length;
    if ((n - m).abs() > 2) return 99;
    var prev2 = List<double>.filled(m + 1, 0);
    var prev = List<double>.generate(m + 1, (j) => j.toDouble());
    for (var i = 1; i <= n; i++) {
      final cur = List<double>.filled(m + 1, 0);
      cur[0] = i.toDouble();
      var best = cur[0];
      for (var j = 1; j <= m; j++) {
        var v = math.min(prev[j] + 1, cur[j - 1] + 1);
        v = math.min(v, prev[j - 1] + _sub(a[i - 1], b[j - 1]));
        if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
          v = math.min(v, prev2[j - 2] + 0.6);
        }
        cur[j] = v;
        if (v < best) best = v;
      }
      if (best > limit) return 99;
      prev2 = prev;
      prev = cur;
    }
    return prev[m];
  }

  /// Meilleure correction pour [word], ou null si le mot est valide / pas de bon candidat.
  String? bestCorrection(String word, {bool sentenceStart = false}) {
    final d = _active;
    if (d == null) return null;
    final lw = word.toLowerCase();
    if (lw.length < 2 && lw != 'i') return null;

    final c = contractions[lang]?[lw];
    if (c != null && c != lw && !c.endsWith("'")) return _matchCase(word, c);

    if (known(lw)) return null;
    // Nom propre en milieu de phrase / sigle : on ne touche pas.
    if (word[0] != word[0].toLowerCase() && !sentenceStart) return null;
    if (word == word.toUpperCase() && word.length > 1) return null;
    if (RegExp(r'\d').hasMatch(word)) return null;

    final limit = lw.length <= 3 ? 0.7 : (lw.length <= 5 ? 1.05 : 1.55);
    String? best;
    var bestScore = 1e9;
    for (var len = lw.length - 1; len <= lw.length + 1; len++) {
      final bucket = d.byLen[len];
      if (bucket == null) continue;
      for (final cand in bucket) {
        final cp = cand[0];
        // élagage : la 1re lettre est rarement fausse
        if (cp != lw[0] && _fold(cp) != _fold(lw[0]) && (cand.length < 2 || lw.length < 2 || cand[1] != lw[0])) {
          if (lw.length > 3) continue;
        }
        final dist = _dist(lw, cand, limit);
        if (dist > limit) continue;
        final f = (d.freq[cand] ?? 300) / 100.0; // zipf ~1..7
        final score = dist * 1.0 - f * 0.12;
        if (score < bestScore) {
          bestScore = score;
          best = cand;
        }
      }
    }
    return best == null ? null : _matchCase(word, best);
  }

  String _matchCase(String orig, String w) {
    if (orig.length > 1 && orig == orig.toUpperCase()) return w.toUpperCase();
    if (orig[0] != orig[0].toLowerCase()) return w[0].toUpperCase() + w.substring(1);
    return w;
  }

  /// Suggestions pour la barre : mot en cours + complétions / correction.
  List<Suggestion> suggest(String current, String prevWord, {bool sentenceStart = false}) {
    if (current.isEmpty) {
      return nextWords(prevWord).map(Suggestion.new).toList();
    }
    final out = <Suggestion>[];
    final fix = current.length >= 2 ? bestCorrection(current, sentenceStart: sentenceStart) : null;
    final cap = current[0] != current[0].toLowerCase();
    String cased(String w) => cap ? w[0].toUpperCase() + w.substring(1) : w;
    if (fix != null && fix != current) out.add(Suggestion(fix, isCorrection: true));
    for (final w in complete(current)) {
      final s = cased(w);
      if (out.every((e) => e.word != s)) out.add(Suggestion(s));
    }
    // Le mot tapé tel quel (entre guillemets chez Samsung) si on a une correction.
    if (out.length < 3 && !out.any((e) => e.word == current)) out.insert(out.isEmpty ? 0 : 1, Suggestion(current));
    return out.take(3).toList();
  }
}
