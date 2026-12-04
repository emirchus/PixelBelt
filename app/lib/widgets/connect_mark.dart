import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// Display en miniatura. Dos señales se encuentran y después arman el logo
/// de Bluetooth. Si [progress] es null, lo hace en loop.
class ConnectMark extends StatefulWidget {
  const ConnectMark({super.key, this.progress});

  /// Instante de la animación, de 0 a 1. Null: se reproduce sola.
  final double? progress;

  @override
  State<ConnectMark> createState() => _ConnectMarkState();
}

class _ConnectMarkState extends State<ConnectMark>
    with SingleTickerProviderStateMixin {
  AnimationController? _play;

  @override
  void initState() {
    super.initState();
    if (widget.progress == null) {
      _play = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2600),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final play = _play;
    if (play == null) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      play.stop();
      play.value = 0.72;
    } else if (!play.isAnimating) {
      play.repeat();
    }
  }

  @override
  void dispose() {
    _play?.dispose();
    super.dispose();
  }

  Widget _frame(double t) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: AspectRatio(
        aspectRatio: 320 / 170,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF12111C),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: V.border),
          ),
          child: CustomPaint(painter: PixelConnectPainter(t)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final driven = widget.progress;
    if (driven != null) return _frame(reduce ? 0.72 : driven);
    if (reduce || _play == null) return _frame(0.72);
    return AnimatedBuilder(
      animation: _play!,
      builder: (context, _) => _frame(_play!.value),
    );
  }
}

class PixelConnectPainter extends CustomPainter {
  const PixelConnectPainter(this.t);
  final double t;

  /// Trazo del logo: primero el palo, después el lado derecho y el izquierdo.
  static const _bt = <(int, int)>[
    (8, 0),
    (8, 1),
    (8, 2),
    (8, 3),
    (8, 4),
    (8, 5),
    (8, 6),
    (8, 7),
    (9, 0),
    (10, 1),
    (11, 2),
    (12, 3),
    (11, 4),
    (10, 5),
    (9, 6),
    (6, 2),
    (5, 3),
    (6, 4),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const cols = 16;
    const rows = 8;
    final cw = size.width / cols;
    final ch = size.height / rows;
    final d = math.min(cw, ch) * 0.42;

    final scanT = (t / 0.38).clamp(0.0, 1.0);
    final eased = Curves.easeInOut.transform((scanT / 0.72).clamp(0.0, 1.0));
    final left = eased * 7.5;
    final right = (cols - 1) - left;
    final linked = ((scanT - 0.62) / 0.28).clamp(0.0, 1.0);
    final scanFade = t < 0.36 ? 1.0 : (1 - (t - 0.36) / 0.1).clamp(0.0, 1.0);
    final logoFade = t < 0.9 ? 1.0 : (1 - (t - 0.9) / 0.1).clamp(0.0, 1.0);

    final logo = <(int, int), double>{};
    for (var i = 0; i < _bt.length; i++) {
      final start = 0.4 + (i / _bt.length) * 0.34;
      final on = ((t - start) / 0.05).clamp(0.0, 1.0) * logoFade;
      if (on > 0) logo[_bt[i]] = on;
    }

    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        var level = logo[(x, y)] ?? 0.0;
        if (y == 3 || y == 4) {
          final head = math.max(1 - (x - left).abs(), 1 - (x - right).abs());
          var trail = 0.0;
          final behindL = left - x;
          final behindR = x - right;
          if (behindL > 0 && behindL < 3.2) {
            trail = math.max(trail, (1 - behindL / 3.2) * 0.4);
          }
          if (behindR > 0 && behindR < 3.2) {
            trail = math.max(trail, (1 - behindR / 3.2) * 0.4);
          }
          final between = x > left && x < right ? linked : 0.0;
          final scan = math.max(head, math.max(trail, between)).clamp(0.0, 1.0);
          level = math.max(level, scan * scanFade);
        }
        final rect = Rect.fromCenter(
          center: Offset(cw * x + cw / 2, ch * y + ch / 2),
          width: d,
          height: d,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(1)),
          Paint()..color = Color.lerp(const Color(0xFF1A1A28), const Color(0xFF3AD4FF), level)!,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant PixelConnectPainter oldDelegate) =>
      oldDelegate.t != t;
}
