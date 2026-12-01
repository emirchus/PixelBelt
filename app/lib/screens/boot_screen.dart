import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'home_screen.dart';

const _pink = Color(0xFFFF3D8A);

/// Cubre el arranque con una animación corta. Un toque la salta.
/// La home ya está debajo, así que el Bluetooth empieza mientras tanto.
class BootScreen extends StatefulWidget {
  const BootScreen({super.key});

  @override
  State<BootScreen> createState() => _BootScreenState();
}

class _BootScreenState extends State<BootScreen> with TickerProviderStateMixin {
  late final AnimationController _play;
  late final AnimationController _leave;
  bool _leaving = false;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _play = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..forward();
    _leave = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _play.addStatusListener((status) {
      if (status == AnimationStatus.completed) _finish();
    });
  }

  void _finish() {
    if (_leaving) return;
    _leaving = true;
    _leave.forward().whenComplete(() {
      if (mounted) setState(() => _gone = true);
    });
  }

  @override
  void dispose() {
    _play.dispose();
    _leave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const HomeScreen(),
        if (!_gone)
          FadeTransition(
            opacity: Tween<double>(
              begin: 1,
              end: 0,
            ).animate(CurvedAnimation(parent: _leave, curve: Curves.easeOut)),
            child: GestureDetector(
              onTap: _finish,
              behavior: HitTestBehavior.opaque,
              child: ColoredBox(
                color: V.bg,
                child: AnimatedBuilder(
                  animation: _play,
                  builder: (context, _) => _Splash(t: _play.value),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash({required this.t});
  final double t;

  @override
  Widget build(BuildContext context) {
    final frame = Curves.easeOutCubic.transform((t / 0.28).clamp(0.0, 1.0));
    final scale = 0.94 + 0.06 * Curves.easeOutBack.transform(frame);
    final title = _span(t, 0.52, 0.82);
    final hint = t < 0.82 ? 1.0 : (1 - (t - 0.82) / 0.18).clamp(0.0, 1.0);

    return Material(
      color: V.bg,
      child: SafeArea(
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Opacity(
                    opacity: frame,
                    child: Transform.scale(
                      scale: scale,
                      child: CustomPaint(
                        size: const Size(248, 140),
                        painter: _BootPainter(t),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Opacity(
                    opacity: title,
                    child: Transform.translate(
                      offset: Offset(0, 8 * (1 - title)),
                      child: const Text(
                        'PixelBelt',
                        style: TextStyle(
                          color: V.text,
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 20,
              child: Opacity(
                opacity: hint,
                child: const Text(
                  'Tocá para entrar',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: V.dim,
                    fontSize: 13,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

double _span(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

class _BootPainter extends CustomPainter {
  const _BootPainter(this.t);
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

  @override
  void paint(Canvas canvas, Size size) {
    final bezel = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(16),
    );
    canvas.drawRRect(bezel, Paint()..color = V.surface);
    canvas.drawRRect(
      bezel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = V.border,
    );

    canvas.save();
    canvas.clipRRect(bezel);

    const cols = 12;
    const rows = 7;
    const pad = 22.0;
    final cw = (size.width - pad * 2) / cols;
    final ch = (size.height - pad * 2) / rows;
    final d = math.min(cw, ch) * 0.72;
    final heartOn = _span(t, 0.35, 0.7);

    if (heartOn > 0) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height / 2 + 4),
        28,
        Paint()
          ..color = _pink.withValues(alpha: 0.16 * heartOn)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }

    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        if (_rows[y][x] != '#') continue;
        final order = (x + y * 0.45) / (cols + rows * 0.45);
        final p = Curves.easeOut.transform(
          _span(t, 0.16 + order * 0.42, 0.34 + order * 0.42),
        );
        if (p <= 0) continue;
        final rect = Rect.fromCenter(
          center: Offset(pad + cw * x + cw / 2, pad + ch * y + ch / 2),
          width: d,
          height: d,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(1.6)),
          Paint()..color = _pink.withValues(alpha: p),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BootPainter oldDelegate) => oldDelegate.t != t;
}
