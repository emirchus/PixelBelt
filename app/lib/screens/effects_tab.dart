import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';
import '../widgets/color_picker.dart';

class _Fx {
  const _Fx(
    this.id,
    this.name,
    this.desc,
    this.colors, {
    this.usesColor = false,
    this.multicolor = false,
  });
  final String id, name, desc;
  final List<Color> colors; // para la miniatura
  final bool usesColor; // acepta un color elegido
  final bool multicolor; // sin color elegido cicla por el arcoíris
}

const _fxs = <_Fx>[
  _Fx(
    'rainbow',
    'Arcoíris',
    'Franjas de colores que se deslizan en diagonal.',
    [
      Color(0xFFFF0000),
      Color(0xFFFFFF00),
      Color(0xFF00FF00),
      Color(0xFF00FFFF),
      Color(0xFF0000FF),
      Color(0xFFFF00FF),
    ],
  ),
  _Fx(
    'breathing',
    'Respiración',
    'Un color que sube y baja suave, como respirando.',
    [Color(0xFF000000), Color(0xFF7928CA), Color(0xFF000000)],
    usesColor: true,
    multicolor: true,
  ),
  _Fx('plasma', 'Plasma', 'Ondas psicodélicas que se mezclan y mutan.', [
    Color(0xFFFF0080),
    Color(0xFF7928CA),
    Color(0xFF00C2FF),
    Color(0xFFF5A623),
  ]),
  _Fx('tunnel', 'Túnel', 'Un túnel hipnótico que te traga.', [
    Color(0xFF0070F3),
    Color(0xFF000000),
    Color(0xFFFF0080),
    Color(0xFF000000),
  ]),
  _Fx(
    'ripples',
    'Ondas',
    'Anillos de colores que se expanden desde el centro.',
    [
      Color(0xFF00C2FF),
      Color(0xFF0A0A3A),
      Color(0xFF7928CA),
      Color(0xFF0A0A3A),
    ],
  ),
  _Fx('spectrum', 'Espectro', 'Barras de ecualizador con picos que caen.', [
    Color(0xFF3DDC84),
    Color(0xFFF7DC6F),
    Color(0xFFFF4D4D),
  ]),
  _Fx('fire', 'Fuego', 'Llamas que suben desde abajo.', [
    Color(0xFFFFFFFF),
    Color(0xFFF7DC6F),
    Color(0xFFFF7A00),
    Color(0xFF8B0000),
    Color(0xFF000000),
  ]),
  _Fx('stars', 'Estrellas', 'Viaje a velocidad luz por el espacio.', [
    Color(0xFF000000),
    Color(0xFF1A1A4A),
    Color(0xFF000000),
  ], usesColor: true),
  _Fx('matrix', 'Lluvia digital', 'Código cayendo, estilo Matrix.', [
    Color(0xFF000000),
    Color(0xFF00FF46),
    Color(0xFF003B10),
  ], usesColor: true),
];

class EffectsTab extends StatefulWidget {
  const EffectsTab({super.key, required this.ble});
  final HebillaBle ble;

  @override
  State<EffectsTab> createState() => _EffectsTabState();
}

class _EffectsTabState extends State<EffectsTab>
    with SingleTickerProviderStateMixin {
  String? _active;
  double _speed = 5;
  Color? _color; // null = valor por defecto del efecto
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  late final AnimationController _clock;

  HebillaBle get ble => widget.ble;
  _Fx? get _fx =>
      _active == null ? null : _fxs.firstWhere((f) => f.id == _active);

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  Future<void> _start({bool save = true}) async {
    final fx = _fx;
    if (fx == null) return;
    await ble.startEffect(
      fx.id,
      speed: _speed.round(),
      color: fx.usesColor ? _color : null,
      save: save,
    );
  }

  void _select(_Fx fx) {
    if (_active == fx.id) return;
    HapticFeedback.selectionClick();
    setState(() {
      _active = fx.id;
      _color = null;
    });
    _start();
  }

  // Al arrastrar se manda en vivo (sin guardar); al soltar se guarda.
  void _live() {
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds >= 80) {
      _last = now;
      _start(save: false);
    }
  }

  Future<void> _stop() async {
    await ble.stopGame();
    if (mounted) setState(() => _active = null);
  }

  @override
  Widget build(BuildContext context) {
    final fx = _fx;
    return Column(
      children: [
        if (!ble.connected)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _OfflineNote(),
          ),
        Expanded(
          child: GridView.count(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.28,
            children: [
              for (final f in _fxs)
                _FxCard(
                  fx: f,
                  clock: _clock,
                  selected: f.id == _active,
                  enabled: ble.connected,
                  onTap: () => _select(f),
                ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: fx == null
              ? const SizedBox(width: double.infinity)
              : _Dock(
                  fx: fx,
                  speed: _speed,
                  color: _color,
                  onSpeed: (v) {
                    setState(() => _speed = v);
                    _live();
                  },
                  onSpeedEnd: (_) => _start(),
                  onColor: (c) {
                    setState(() => _color = c);
                    _start();
                  },
                  onMulti: () {
                    setState(() => _color = null);
                    _start();
                  },
                  onStop: _stop,
                ),
        ),
      ],
    );
  }
}

class _OfflineNote extends StatelessWidget {
  const _OfflineNote();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: V.surface,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: V.border),
    ),
    child: const Text(
      'Conectá la hebilla para usar los efectos.',
      style: TextStyle(color: V.muted, fontSize: 12),
    ),
  );
}

class _Dock extends StatelessWidget {
  const _Dock({
    required this.fx,
    required this.speed,
    required this.color,
    required this.onSpeed,
    required this.onSpeedEnd,
    required this.onColor,
    required this.onMulti,
    required this.onStop,
  });

  final _Fx fx;
  final double speed;
  final Color? color;
  final ValueChanged<double> onSpeed;
  final ValueChanged<double> onSpeedEnd;
  final ValueChanged<Color> onColor;
  final VoidCallback onMulti;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: V.surface,
        border: Border(top: BorderSide(color: V.border)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.46,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: V.cyan,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              fx.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        fx.desc,
                        style: const TextStyle(color: V.dim, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: onStop,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: V.text,
                    side: const BorderSide(color: V.borderHi),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  child: const Text('Detener'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('Velocidad', style: label),
                const Spacer(),
                Text(
                  '${speed.round()}',
                  style: const TextStyle(color: V.muted),
                ),
              ],
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                activeTrackColor: V.cyan,
                inactiveTrackColor: V.border,
                thumbColor: V.text,
                overlayColor: const Color(0x1F3AD4FF),
              ),
              child: Slider(
                min: 1,
                max: 10,
                divisions: 9,
                value: speed,
                onChanged: onSpeed,
                onChangeEnd: onSpeedEnd,
              ),
            ),
            if (fx.usesColor) ...[
              Row(
                children: [
                  const Text('Color', style: label),
                  const Spacer(),
                  if (fx.multicolor)
                    Seg2('Multicolor', color == null, onMulti),
                ],
              ),
              const SizedBox(height: 8),
              ColorPickerField(value: color, onChanged: onColor),
              const SizedBox(height: 8),
            ],
            const Text(
              'Queda guardado: la hebilla lo retoma al encenderse.',
              style: TextStyle(color: V.dim, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _FxCard extends StatefulWidget {
  const _FxCard({
    required this.fx,
    required this.clock,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final _Fx fx;
  final Animation<double> clock;
  final bool selected, enabled;
  final VoidCallback onTap;

  @override
  State<_FxCard> createState() => _FxCardState();
}

class _FxCardState extends State<_FxCard> {
  bool _down = false;

  void _setDown(bool v) {
    if (_down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final fx = widget.fx;
    return Opacity(
      opacity: widget.enabled ? 1 : 0.4,
      child: GestureDetector(
        onTapDown: widget.enabled ? (_) => _setDown(true) : null,
        onTapUp: widget.enabled ? (_) => _setDown(false) : null,
        onTapCancel: widget.enabled ? () => _setDown(false) : null,
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 90),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: widget.selected ? V.cyan : V.border,
                width: widget.selected ? 2 : 1,
              ),
              boxShadow: widget.selected
                  ? const [
                      BoxShadow(
                        color: Color(0x663AD4FF),
                        blurRadius: 14,
                        spreadRadius: -4,
                      ),
                    ]
                  : null,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: widget.clock,
                      builder: (_, _) => CustomPaint(
                        painter: _FxPainter(
                          id: fx.id,
                          colors: fx.colors,
                          t: widget.clock.value,
                        ),
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.transparent,
                          Color(0xE6000000),
                        ],
                        stops: [0, 0.42, 1],
                      ),
                    ),
                  ),
                  if (widget.selected)
                    const Positioned(
                      top: 8,
                      right: 8,
                      child: _LiveBadge(),
                    ),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 8,
                    child: Text(
                      fx.name,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xCC041018),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: V.cyan),
    ),
    child: const Text(
      'ON',
      style: TextStyle(fontSize: 9, color: V.cyan, height: 1),
    ),
  );
}

class _FxPainter extends CustomPainter {
  _FxPainter({required this.id, required this.colors, required this.t});

  final String id;
  final List<Color> colors;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    switch (id) {
      case 'rainbow':
        _rainbow(canvas, size);
      case 'breathing':
        _breath(canvas, size);
      case 'plasma':
        _plasma(canvas, size);
      case 'tunnel':
        _rings(canvas, size, soft: false);
      case 'ripples':
        _rings(canvas, size, soft: true);
      case 'spectrum':
        _bars(canvas, size);
      case 'fire':
        _fire(canvas, size);
      case 'stars':
        _stars(canvas, size);
      case 'matrix':
        _matrix(canvas, size);
      default:
        _fill(canvas, size, colors.first);
    }
  }

  void _fill(Canvas canvas, Size size, Color color) {
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
  }

  void _rainbow(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-0.55);
    final span = size.longestSide * 2.4;
    final n = colors.length;
    final band = span / n;
    final shift = (t * span) % (band * n);
    for (var i = -n; i < n * 2; i++) {
      canvas.drawRect(
        Rect.fromLTWH(-span, -span + i * band - shift, span * 2, band + 1),
        Paint()..color = colors[i.abs() % n],
      );
    }
    canvas.restore();
  }

  void _breath(Canvas canvas, Size size) {
    _fill(canvas, size, colors.first);
    final pulse = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * math.pi * 2));
    final glow = colors.length > 1 ? colors[1] : colors.first;
    final radius = size.shortestSide * (0.28 + 0.7 * pulse);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          glow,
          glow.withValues(alpha: 0.45),
          colors.first,
        ],
        stops: const [0, 0.42, 1],
      ).createShader(
        Rect.fromCircle(center: size.center(Offset.zero), radius: radius),
      );
    canvas.drawRect(Offset.zero & size, paint);
  }

  void _plasma(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF140018));
    final spots = <(double, double, int)>[
      (
        0.32 + 0.28 * math.sin(t * math.pi * 2),
        0.38 + 0.22 * math.cos(t * math.pi * 2),
        0,
      ),
      (
        0.68 + 0.2 * math.cos(t * math.pi * 2 * 1.3),
        0.62 + 0.2 * math.sin(t * math.pi * 2),
        1,
      ),
      (
        0.48 + 0.26 * math.sin(t * math.pi * 2 * 0.8 + 1.2),
        0.3 + 0.18 * math.cos(t * math.pi * 2 * 1.1),
        2,
      ),
    ];
    for (final (x, y, i) in spots) {
      final color = colors[i % colors.length];
      final center = Offset(size.width * x, size.height * y);
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: 0.95), color.withValues(alpha: 0)],
        ).createShader(
          Rect.fromCircle(center: center, radius: size.shortestSide * 0.72),
        );
      canvas.drawRect(Offset.zero & size, paint);
    }
  }

  void _rings(Canvas canvas, Size size, {required bool soft}) {
    _fill(canvas, size, colors.length > 1 ? colors[1] : Colors.black);
    final center = size.center(Offset.zero);
    final maxR = size.longestSide * 0.78;
    const rings = 6;
    for (var i = rings; i >= 0; i--) {
      final phase = (i / rings + (soft ? t : 1 - t)) % 1;
      final radius = math.max(1.0, phase * maxR);
      final color = colors[(i + (t * rings).floor()) % colors.length];
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = soft ? 3 : maxR / rings * 0.72
        ..color = soft ? color.withValues(alpha: (1 - phase) * 0.95) : color;
      canvas.drawCircle(center, radius, paint);
    }
  }

  void _bars(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF07140E));
    const n = 9;
    final gap = 3.0;
    final w = size.width / n;
    for (var i = 0; i < n; i++) {
      final wave = 0.5 + 0.5 * math.sin(t * math.pi * 4 + i * 0.85);
      final h = size.height * (0.18 + 0.74 * wave);
      final rect = Rect.fromLTWH(
        i * w + gap,
        size.height - h,
        w - gap * 2,
        h,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(2)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: colors,
          ).createShader(rect),
      );
    }
  }

  void _fire(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: colors,
        ).createShader(Offset.zero & size),
    );
    final rng = math.Random(7);
    for (var i = 0; i < 7; i++) {
      final x = rng.nextDouble();
      final speed = 0.45 + rng.nextDouble();
      final y = 1 - ((t * speed + rng.nextDouble()) % 1);
      final hot = colors[rng.nextInt(math.min(3, colors.length))];
      canvas.drawCircle(
        Offset(size.width * x, size.height * y),
        5 + rng.nextDouble() * 9,
        Paint()..color = hot.withValues(alpha: 0.28 * (1 - y)),
      );
    }
  }

  void _stars(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF070818));
    final center = size.center(Offset.zero);
    final rng = math.Random(3);
    for (var i = 0; i < 26; i++) {
      final ang = rng.nextDouble() * math.pi * 2;
      final speed = 0.35 + rng.nextDouble();
      final z = (t * speed + rng.nextDouble()) % 1;
      final p =
          center +
          Offset(math.cos(ang), math.sin(ang)) * (z * size.shortestSide * 0.75);
      canvas.drawCircle(
        p,
        0.5 + z * 2.1,
        Paint()..color = Color.lerp(const Color(0xFF9BB0FF), Colors.white, z)!,
      );
    }
  }

  void _matrix(Canvas canvas, Size size) {
    _fill(canvas, size, Colors.black);
    const cols = 7;
    final cw = size.width / cols;
    final rng = math.Random(11);
    final head = colors.length > 1 ? colors[1] : const Color(0xFF00FF46);
    final tail = colors.length > 2 ? colors[2] : const Color(0xFF003B10);
    for (var i = 0; i < cols; i++) {
      final speed = 0.55 + rng.nextDouble() * 0.7;
      final offset = rng.nextDouble();
      const cells = 5;
      final ch = size.height / cells;
      for (var j = 0; j < cells; j++) {
        final y = ((j / cells + t * speed + offset) % 1) * size.height;
        final bright = j == (t * cells).floor() % cells;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(i * cw + 3, y, cw - 6, ch * 0.45),
            const Radius.circular(1),
          ),
          Paint()..color = bright ? head : tail,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FxPainter old) =>
      old.t != t || old.id != id || old.colors != colors;
}

/// Mini chip de selección.
class Seg2 extends StatelessWidget {
  const Seg2(this.text, this.on, this.onTap, {super.key});
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: on ? V.text : V.border),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, color: on ? V.text : V.muted),
      ),
    ),
  );
}
