import 'package:flutter/material.dart';

/// Palette de l'appli. Deux styles :
///  • One UI (Samsung Messages) — par défaut ;
///  • Material You (Google Messages, Android 16) — couleurs dynamiques du fond d'écran si disponibles.
/// Aucune ressource Samsung ni Google n'est utilisée.
class OneUi {
  final bool dark;
  final bool material;
  final ColorScheme scheme;
  const OneUi(this.dark, this.material, this.scheme);

  /// Réglés par main.dart avant chaque construction.
  static bool materialStyle = false;
  static ColorScheme? dynLight, dynDark;

  static ColorScheme schemeFor(bool dark) =>
      (dark ? dynDark : dynLight) ??
      ColorScheme.fromSeed(seedColor: const Color(0xFF0B57D0), brightness: dark ? Brightness.dark : Brightness.light);

  static OneUi of(BuildContext c) {
    final dark = Theme.of(c).brightness == Brightness.dark;
    return OneUi(dark, materialStyle, schemeFor(dark));
  }

  // ---- Listes / réglages ----
  Color get bg => material ? scheme.surface : (dark ? const Color(0xFF000000) : const Color(0xFFF6F6F8));
  Color get card => material ? scheme.surfaceContainer : (dark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF));
  Color get text => material ? scheme.onSurface : (dark ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0C));
  Color get sub => material ? scheme.onSurfaceVariant : (dark ? const Color(0xFFA1A1A6) : const Color(0xFF6B6B70));
  Color get divider => material ? scheme.outlineVariant : (dark ? const Color(0xFF2C2C2E) : const Color(0xFFE4E4E8));
  Color get accent => material ? scheme.primary : (dark ? const Color(0xFF3E91FF) : const Color(0xFF2F7DEB));
  Color get link => material ? scheme.primary : (dark ? const Color(0xFF5C9CFF) : const Color(0xFF2F6FD6));
  Color get badge => material ? scheme.primary : const Color(0xFFF26B1D);
  Color get badgeText => material ? scheme.onPrimary : Colors.white;
  Color get fab => material ? scheme.primaryContainer : (dark ? const Color(0xFF2E3034) : const Color(0xFFFFFFFF));
  Color get fabIcon => material ? scheme.onPrimaryContainer : text;
  Color get popup => material ? scheme.surfaceContainerHigh : (dark ? const Color(0xFF2A2B30) : const Color(0xFFFFFFFF));
  Color get unknownAvatar => dark ? const Color(0xFF2C2C2E) : const Color(0xFFD5D7DC);
  Color get unknownAvatarIcon => dark ? const Color(0xFF8E8E93) : const Color(0xFFFFFFFF);
  Color get toggleOn => material ? scheme.primary : const Color(0xFF3E91FF);

  // ---- Conversation ----
  List<Color> get chatGradient => material
      ? [scheme.surface, scheme.surface]
      : (dark ? const [Color(0xFF0D1318), Color(0xFF131A20)] : const [Color(0xFFD3E4EE), Color(0xFFE6EFF4)]);
  Color get recvBubble => material ? scheme.surfaceContainerHighest : (dark ? const Color(0xFF2B2F34) : const Color(0xFFDFE4E9));
  Color get recvText => material ? scheme.onSurface : (dark ? const Color(0xFFF2F2F4) : const Color(0xFF1B1D20));
  Color get sentBubble => material ? scheme.primary : const Color(0xFF756D7B);
  Color get sentText => material ? scheme.onPrimary : Colors.white;
  Color get send => material ? scheme.primary : const Color(0xFF00A38C);
  Color get sendIcon => material ? scheme.onPrimary : Colors.white;
  Color get composerField =>
      material ? scheme.surfaceContainerHigh : (dark ? const Color(0x33FFFFFF) : const Color(0x55FFFFFF));
  Color get toast => const Color(0xFF3A3A3D);
  double get bubbleRadius => material ? 20 : 20;
  Color get chatText => material ? scheme.onSurface : (dark ? Colors.white : const Color(0xFF111114));
  Color get chatSub => material ? scheme.onSurfaceVariant : (dark ? const Color(0xFF9AA3AB) : const Color(0xFF66707A));

  // ---- Clavier (Samsung, identique dans les deux styles) ----
  Color get kbBg => dark ? const Color(0xFF1C1C1E) : const Color(0xFFF1F2F5);
  Color get kbKey => dark ? const Color(0xFF3A3B3F) : const Color(0xFFFFFFFF);
  Color get kbKeyAlt => dark ? const Color(0xFF2A2B2E) : const Color(0xFFD1D3DA);
  Color get kbCircle => dark ? const Color(0xFF2F3033) : const Color(0xFFE6E7EC);
  Color get kbText => dark ? const Color(0xFFF1F1F3) : const Color(0xFF17181A);
  Color get kbBlue => dark ? const Color(0xFF6AA8FF) : const Color(0xFF2F6BE0);

  static ThemeData theme(bool dark) {
    final o = OneUi(dark, materialStyle, schemeFor(dark));
    return ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: o.bg,
      colorScheme: materialStyle ? o.scheme : ColorScheme.fromSeed(seedColor: const Color(0xFF3E91FF), brightness: dark ? Brightness.dark : Brightness.light).copyWith(surface: o.bg, primary: o.accent),
      fontFamily: 'Roboto',
      splashFactory: InkRipple.splashFactory,
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? o.toggleOn : (dark ? const Color(0xFF48484B) : const Color(0xFFB5B5BA))),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      dividerColor: o.divider,
    );
  }
}

/// Couleur stable d'avatar à partir du nom.
Color avatarColor(String s) {
  const palette = [
    Color(0xFF3FBFAE), Color(0xFF4F86E0), Color(0xFFE2C25A), Color(0xFFD9638A),
    Color(0xFF8A6FD1), Color(0xFF55A85A), Color(0xFFE07A4F), Color(0xFF3E9BC8),
  ];
  var h = 0;
  for (final c in s.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return palette[h % palette.length];
}

String initialsOf(String s) {
  final parts = s.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return '';
  if (parts.length == 1) return parts[0].characters.first.toUpperCase();
  return (parts[0].characters.first + parts[1].characters.first).toUpperCase();
}
