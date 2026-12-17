import 'dart:io';

import 'package:flutter/material.dart';

import 'one_ui.dart';

const wallGradients = <List<Color>>[
  [Color(0xFFD3E4EE), Color(0xFFE6EFF4)], // bleu ciel (défaut One UI clair)
  [Color(0xFFF6D5D9), Color(0xFFFBEBE3)], // rose
  [Color(0xFFD8EBD6), Color(0xFFEFF6E4)], // menthe
  [Color(0xFFE2DAF3), Color(0xFFF3EEFA)], // lavande
  [Color(0xFFFBE3B5), Color(0xFFFDF1DC)], // sable
  [Color(0xFF0E2A47), Color(0xFF1C5D99)], // nuit bleue
  [Color(0xFF2B1B4D), Color(0xFF7B3F98)], // violet
  [Color(0xFF111111), Color(0xFF2B2B2B)], // noir
];

const wallColors = <Color>[
  Color(0xFFFFFFFF), Color(0xFFF2F2F2), Color(0xFFFFE8A3), Color(0xFFBFE8D2),
  Color(0xFFB9D9F7), Color(0xFFF2B8C6), Color(0xFF3A3A3A), Color(0xFF000000),
];

/// Spécification : 'default' | 'g:<i>' | 'c:<i>' | 'img:<chemin>'
BoxDecoration wallpaperDecoration(String spec, OneUi o, {double dim = 0}) {
  BoxDecoration base;
  if (spec.startsWith('g:')) {
    final i = int.tryParse(spec.substring(2)) ?? 0;
    base = BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: wallGradients[i % wallGradients.length]));
  } else if (spec.startsWith('c:')) {
    final i = int.tryParse(spec.substring(2)) ?? 0;
    base = BoxDecoration(color: wallColors[i % wallColors.length]);
  } else if (spec.startsWith('img:') && File(spec.substring(4)).existsSync()) {
    base = BoxDecoration(
      image: DecorationImage(
        image: FileImage(File(spec.substring(4))),
        fit: BoxFit.cover,
        colorFilter: dim > 0 ? ColorFilter.mode(Colors.black.withOpacity(dim), BlendMode.darken) : null,
      ),
    );
  } else {
    base = BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: o.chatGradient));
  }
  return base;
}

/// Le texte du fond est-il clair ou foncé ? Sert à choisir la couleur des dates / en-têtes.
bool wallpaperIsDark(String spec, OneUi o) {
  if (spec.startsWith('g:')) {
    final i = int.tryParse(spec.substring(2)) ?? 0;
    return wallGradients[i % wallGradients.length][0].computeLuminance() < 0.3;
  }
  if (spec.startsWith('c:')) {
    final i = int.tryParse(spec.substring(2)) ?? 0;
    return wallColors[i % wallColors.length].computeLuminance() < 0.3;
  }
  if (spec.startsWith('img:')) return true;
  return o.dark;
}
