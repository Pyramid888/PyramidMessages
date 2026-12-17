import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    _sub = engine.changes.listen((_) => _schedule());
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
    _debounce?.cancel();
    super.dispose();
  }
}
