import 'dart:math' as math;

import 'package:flutter/material.dart';

enum FunKind { confetti, hearts }

/// Détecte un effet à déclencher à partir du texte (envoyé ou reçu).
FunKind? funFor(String text) {
  final t = text.toLowerCase();
  if (RegExp(r'🎉|🥳|🎊|🍾|🥂|félicitations|bravo|congrats|congratulations|joyeux anniversaire|happy birthday|felicidades|glückwunsch')
      .hasMatch(t)) {
    return FunKind.confetti;
  }
  if (RegExp(r"❤|😍|😘|🥰|💕|💖|💗|💘|je t'aime|je t’aime|i love you|te quiero|ti amo|ich liebe dich").hasMatch(t)) {
    return FunKind.hearts;
  }
  return null;
}

/// Un à trois emoji seuls : affichés en grand, sans bulle.
bool isBigEmoji(String s) {
  final t = s.trim();
  if (t.isEmpty) return false;
  final g = t.replaceAll(RegExp(r'\s'), '').characters;
  if (g.length > 3) return false;
  if (RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(t)) return false;
  return g.every((c) => c.runes.first >= 0x2190 || c.runes.first == 0xA9 || c.runes.first == 0xAE);
}

class FunOverlay extends StatefulWidget {
  final FunKind kind;
  final VoidCallback onDone;
  const FunOverlay({super.key, required this.kind, required this.onDone});
  @override
  State<FunOverlay> createState() => _FunOverlayState();
}

class _FunOverlayState extends State<FunOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..forward().whenComplete(widget.onDone);
  late final List<_P> ps = List.generate(widget.kind == FunKind.confetti ? 70 : 26, (i) => _P(math.Random(i * 7 + 3)));

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: c,
          builder: (_, __) => CustomPaint(size: Size.infinite, painter: _Painter(widget.kind, ps, c.value)),
        ),
      );
}

class _P {
  final double x, delay, speed, size, rot, hue, sway;
  _P(math.Random r)
      : x = r.nextDouble(),
        delay = r.nextDouble() * 0.35,
        speed = 0.7 + r.nextDouble() * 0.6,
        size = 6 + r.nextDouble() * 9,
        rot = r.nextDouble() * 6.28,
        hue = r.nextDouble() * 360,
        sway = r.nextDouble() * 2 - 1;
}

class _Painter extends CustomPainter {
  final FunKind kind;
  final List<_P> ps;
  final double t;
  _Painter(this.kind, this.ps, this.t);

  @override
  void paint(Canvas canvas, Size s) {
    for (final p in ps) {
      final lt = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (lt <= 0) continue;
      final fade = lt > 0.8 ? (1 - lt) / 0.2 : 1.0;
      if (kind == FunKind.confetti) {
        final y = -20 + lt * (s.height + 40) * p.speed;
        final x = p.x * s.width + math.sin(lt * 9 + p.rot) * 24 * p.sway;
        final paint = Paint()..color = HSVColor.fromAHSV(fade, p.hue, 0.8, 1).toColor();
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(p.rot + lt * 10);
        canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.55), const Radius.circular(2)),
            paint);
        canvas.restore();
      } else {
        final y = s.height + 20 - lt * (s.height + 60) * p.speed;
        final x = p.x * s.width + math.sin(lt * 6 + p.rot) * 18 * p.sway;
        final path = _heart(p.size * 1.6);
        canvas.save();
        canvas.translate(x, y);
        canvas.drawPath(
            path, Paint()..color = Color.lerp(const Color(0xFFFF5C7A), const Color(0xFFFF9EB5), p.sway.abs())!.withOpacity(fade));
        canvas.restore();
      }
    }
  }

  Path _heart(double w) {
    final h = w;
    return Path()
      ..moveTo(0, h * 0.35)
      ..cubicTo(-w * 0.1, -h * 0.05, -w * 0.6, h * 0.15, 0, h * 0.75)
      ..cubicTo(w * 0.6, h * 0.15, w * 0.1, -h * 0.05, 0, h * 0.35)
      ..close();
  }

  @override
  bool shouldRepaint(_Painter o) => o.t != t;
}
