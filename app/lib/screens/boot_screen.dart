import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../widgets/heart_mark.dart';
import 'home_screen.dart';

/// Cubre el arranque con el corazón y el nombre. Un toque la salta.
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
  bool _reduceHandled = false;

  @override
  void initState() {
    super.initState();
    _play = AnimationController(
      vsync: this,
      duration: heartSplashDuration,
    )..forward();
    _leave = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _play.addStatusListener((status) {
      if (status == AnimationStatus.completed) _finish();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceHandled || _leaving) return;
    if (!MediaQuery.disableAnimationsOf(context)) return;
    _reduceHandled = true;
    _play.stop();
    _finish();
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
    final frame = Curves.easeOutCubic.transform((t / 0.16).clamp(0.0, 1.0));
    final scale = 0.94 + 0.06 * Curves.easeOutBack.transform(frame);
    final title = _span(t, 0.46, 0.64);
    final hint = t < 0.9 ? 1.0 : (1 - (t - 0.9) / 0.1).clamp(0.0, 1.0);

    return ColoredBox(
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
                      child: HeartMark(t: t),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Opacity(
                    opacity: title,
                    child: Transform.translate(
                      offset: Offset(0, 8 * (1 - title)),
                      child: Text(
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
                child: Text(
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
