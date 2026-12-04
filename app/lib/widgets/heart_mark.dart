import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// Cuánto dura la secuencia del corazón en el arranque.
const heartSplashDuration = Duration(milliseconds: 2400);

/// Display del arranque. Un barrido enciende el corazón y después late.
class HeartMark extends StatelessWidget {
  const HeartMark({super.key, required this.t});

  /// Instante de la animación, de 0 a 1.
  final double t;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: AspectRatio(
        aspectRatio: 320 / 170,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: V.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: V.border),
          ),
          child: CustomPaint(
            painter: _HeartPainter(reduce ? 0.94 : t),
          ),
        ),
      ),
    );
  }
}

class _HeartPainter extends CustomPainter {
  const _HeartPainter(this.t);
  final double t;

  static const _rows = [
    '..##...##...',
    '.####.####..',
    '.##########.',
    '..########..',
    '...######...',
    '....####....',
    '.....##.....',
  ];

  static const _cols = 16;
  static const _gridRows = 8;
  static const _ox = 2;
  static const _oy = 0;

  bool _heart(int x, int y) {
    final hx = x - _ox;
    final hy = y - _oy;
    if (hx < 0 || hy < 0 || hy >= _rows.length || hx >= _rows[hy].length) {
      return false;
    }
    return _rows[hy][hx] == '#';
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / _cols;
    final ch = size.height / _gridRows;
    final d = math.min(cw, ch) * 0.46;

    final scanT = Curves.easeInOut.transform(_span(t, 0.08, 0.5));
    final scanY = -0.8 + scanT * (_gridRows + 1.2);
    final scanFade = t < 0.5 ? 1.0 : (1 - (t - 0.5) / 0.08).clamp(0.0, 1.0);
    final beat =
        _pulse(t, 0.66, 0.07) * 0.9 + _pulse(t, 0.82, 0.055) * 0.55;
    final glow = _span(t, 0.32, 0.52) * 0.55 + beat * 0.45;

    if (glow > 0) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height / 2 + 2),
        34 + 16 * beat,
        Paint()
          ..color = V.heart.withValues(alpha: 0.22 * glow)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
      );
    }

    for (var y = 0; y < _gridRows; y++) {
      for (var x = 0; x < _cols; x++) {
        final dy = (y + 0.5 - scanY).abs();
        final head = (1 - dy).clamp(0.0, 1.0) * scanFade;
        final on = _heart(x, y);
        final lit = on ? ((scanY - (y + 0.5)) / 0.85).clamp(0.0, 1.0) : 0.0;
        final hot = math.max(head, on ? beat : 0.0);
        final level = on ? math.max(lit, head * 0.85) : 0.16 + head * 0.4;
        if (level <= 0) continue;

        final color = on
            ? Color.lerp(V.heart, const Color(0xFFFFD6E2), hot * 0.8)!
            : Color.lerp(const Color(0xFF1A1A28), V.heart, head * 0.55)!;
        final grow = on ? 1 + beat * 0.22 : 1.0;
        final rect = Rect.fromCenter(
          center: Offset(cw * x + cw / 2, ch * y + ch / 2),
          width: d * grow,
          height: d * grow,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(1.4)),
          Paint()..color = color.withValues(alpha: level.clamp(0.0, 1.0)),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HeartPainter oldDelegate) => oldDelegate.t != t;
}

double _span(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

double _pulse(double t, double at, double half) {
  final d = ((t - at) / half).abs();
  if (d >= 1) return 0;
  final fall = 1 - d;
  return fall * fall;
}
