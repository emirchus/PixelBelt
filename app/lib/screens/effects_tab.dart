import 'dart:math' as math;
import 'dart:ui';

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
  _Fx('fire', 'Fuego', 'Fuego pixelado que trepa desde abajo, estilo Doom.', [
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
  _Fx('lava', 'Lava lamp', 'Manchas de colores que se funden y se separan.', [
    Color(0xFFFF0080),
    Color(0xFFFF6B00),
    Color(0xFF7928CA),
    Color(0xFF1A0530),
  ]),
  _Fx(
    'aurora',
    'Aurora boreal',
    'Cortinas verdes y violetas que ondulan lento.',
    [Color(0xFF28FF88), Color(0xFFA03CFF), Color(0xFF041228)],
  ),
  _Fx('pulse', 'Latido', 'Un corazón que pulsa con doble golpe, estilo ECG.', [
    Color(0xFF1A0008),
    Color(0xFFFF1E3C),
    Color(0xFFFF8FA0),
  ]),
  _Fx('radar', 'Radar', 'Barrido verde girando con puntitos que aparecen.', [
    Color(0xFF020806),
    Color(0xFF00FF46),
    Color(0xFF003B18),
  ]),
  _Fx(
    'kaleido',
    'Caleidoscopio',
    'Formas simétricas que rotan y cambian de color.',
    [
      Color(0xFFFF0080),
      Color(0xFF00C2FF),
      Color(0xFFF5A623),
      Color(0xFF7928CA),
    ],
  ),
  _Fx('worms', 'Gusanos', 'Líneas que se mueven dejando estela fluorescente.', [
    Color(0xFF050510),
    Color(0xFF39FF14),
    Color(0xFFFF00AA),
    Color(0xFF00E5FF),
  ]),
  _Fx(
    'storm',
    'Tormenta',
    'Gotas cayendo y un flash de relámpago de vez en cuando.',
    [Color(0xFF060812), Color(0xFF7890FF), Color(0xFFE8F0FF)],
  ),
  _Fx(
    'tide',
    'Marea',
    'Un color de fondo que sube y baja como el agua.',
    [Color(0xFF040814), Color(0xFF1E78FF), Color(0xFF0A3A80)],
    usesColor: true,
  ),
  _Fx('kawaii', 'Kawaii', 'Una carita que parpadea y cambia de expresión.', [
    Color(0xFFFFB6D5),
    Color(0xFFFFD6BA),
    Color(0xFFFF4D7A),
    Color(0xFFC9B6FF),
  ]),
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      if (_clock.isAnimating) _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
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
                  if (fx.multicolor) Seg2('Multicolor', color == null, onMulti),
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
                    const Positioned(top: 8, right: 8, child: _LiveBadge()),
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
        _tunnel(canvas, size);
      case 'ripples':
        _ripples(canvas, size);
      case 'spectrum':
        _bars(canvas, size);
      case 'fire':
        _fire(canvas, size);
      case 'stars':
        _stars(canvas, size);
      case 'matrix':
        _matrix(canvas, size);
      case 'lava':
        _lava(canvas, size);
      case 'aurora':
        _aurora(canvas, size);
      case 'pulse':
        _pulse(canvas, size);
      case 'radar':
        _radar(canvas, size);
      case 'kaleido':
        _kaleido(canvas, size);
      case 'worms':
        _worms(canvas, size);
      case 'storm':
        _storm(canvas, size);
      case 'tide':
        _tide(canvas, size);
      case 'kawaii':
        _kawaii(canvas, size);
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
      final from = colors[_mod(i, n)];
      final to = colors[_mod(i + 1, n)];
      final rect = Rect.fromLTWH(
        -span,
        -span + i * band - shift,
        span * 2,
        band + 1,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [from, to],
          ).createShader(rect),
      );
    }
    canvas.restore();
  }

  int _mod(int i, int n) => (i % n + n) % n;

  void _breath(Canvas canvas, Size size) {
    _fill(canvas, size, colors.first);
    final pulse = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * math.pi * 2));
    final glow = colors.length > 1 ? colors[1] : colors.first;
    final radius = size.shortestSide * (0.28 + 0.7 * pulse);
    final paint = Paint()
      ..shader =
          RadialGradient(
            colors: [glow, glow.withValues(alpha: 0.45), colors.first],
            stops: const [0, 0.42, 1],
          ).createShader(
            Rect.fromCircle(center: size.center(Offset.zero), radius: radius),
          );
    canvas.drawRect(Offset.zero & size, paint);
  }

  void _plasma(Canvas canvas, Size size) {
    const gx = 16, gy = 11;
    final positions = <Offset>[];
    final cols = <Color>[];
    for (var y = 0; y <= gy; y++) {
      for (var x = 0; x <= gx; x++) {
        final u = x / gx;
        final v = y / gy;
        positions.add(Offset(u * size.width, v * size.height));
        final s1 = math.sin(u * 7.5 + t * math.pi * 2);
        final s2 = math.sin(v * 6.2 + t * math.pi * 2 * 1.35);
        final s3 = math.sin((u + v) * 5.4 + t * math.pi * 2 * 0.8);
        final s4 = math.sin(
          math.sqrt(math.pow(u - 0.5, 2) + math.pow(v - 0.5, 2)) * 14 -
              t * math.pi * 2 * 1.6,
        );
        final n = (s1 + s2 + s3 + s4) / 4;
        final hue = (200 + n * 160) % 360;
        final value = (0.42 + 0.58 * (0.5 + 0.5 * s1)).clamp(0.0, 1.0);
        cols.add(HSVColor.fromAHSV(1, hue, 0.88, value).toColor());
      }
    }
    final indices = <int>[];
    for (var y = 0; y < gy; y++) {
      for (var x = 0; x < gx; x++) {
        final i = y * (gx + 1) + x;
        final row = gx + 1;
        indices.addAll([i, i + 1, i + row, i + 1, i + row + 1, i + row]);
      }
    }
    canvas.drawVertices(
      Vertices(VertexMode.triangles, positions, colors: cols, indices: indices),
      BlendMode.src,
      Paint(),
    );
  }

  void _tunnel(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF07010F));
    final center = size.center(Offset.zero);
    final maxR = size.shortestSide * 0.78;
    const rings = 9;
    const blue = Color(0xFF2F7BFF);
    const pink = Color(0xFFFF2E88);
    for (var i = 0; i < rings; i++) {
      final p = (i / rings + t) % 1.0;
      final radius = math.max(2.0, maxR * math.pow(p, 0.85));
      final color = i.isEven ? blue : pink;
      final near = 0.35 + 0.65 * p;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = color.withValues(alpha: 0.28 * near)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.7
          ..color = Color.lerp(
            color,
            Colors.white,
            0.25 + 0.35 * p,
          )!.withValues(alpha: 0.55 + 0.45 * p),
      );
    }
    canvas.drawCircle(
      center,
      7,
      Paint()
        ..color = const Color(0xCCFFFFFF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
  }

  void _ripples(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF1A4C8C), Color(0xFF0A1430), Color(0xFF05060F)],
          stops: [0, 0.58, 1],
        ).createShader(rect),
    );
    final center = size.center(Offset.zero);
    const waves = 4;
    for (var i = 0; i < waves; i++) {
      final p = (t + i / waves) % 1.0;
      if (p > 0.92) continue;
      final radius = 8 + p * size.shortestSide * 0.48;
      final fade = (1 - p) * (1 - p);
      final color = i.isEven
          ? const Color(0xFF5AE6FF)
          : const Color(0xFFC084FC);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..color = color.withValues(alpha: 0.4 * fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = color.withValues(alpha: 0.2 + 0.8 * fade),
      );
    }
    final pulse = 0.65 + 0.35 * math.sin(t * math.pi * 2);
    canvas.drawCircle(
      center,
      4 * pulse,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
  }

  void _bars(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF07140E));
    const n = 9;
    final gap = 3.0;
    final w = size.width / n;
    for (var i = 0; i < n; i++) {
      final wave = 0.5 + 0.5 * math.sin(t * math.pi * 4 + i * 0.85);
      final h = size.height * (0.18 + 0.74 * wave);
      final rect = Rect.fromLTWH(i * w + gap, size.height - h, w - gap * 2, h);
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
    if (size.isEmpty) return;
    // Pixel chico para que el calor se apague antes de llegar arriba, como en Doom.
    final cols = math.max(24, (size.width / 2).round());
    final rows = math.max(20, (size.height / 2).round());
    final sim = _DoomFire.shared;
    sim.ensure(cols, rows);
    sim.advance(t);

    _fill(canvas, size, _doomPalette[0]);
    final cw = size.width / cols;
    final ch = size.height / rows;
    final paint = Paint()..isAntiAlias = false;
    final heat = sim.heat;
    for (var y = 0; y < rows; y++) {
      final row = y * cols;
      for (var x = 0; x < cols; x++) {
        final v = heat[row + x];
        if (v == 0) continue;
        paint.color = _doomPalette[v];
        canvas.drawRect(
          Rect.fromLTWH(x * cw, y * ch, cw + 0.6, ch + 0.6),
          paint,
        );
      }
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
    _fill(canvas, size, const Color(0xFF020604));
    const cols = 13;
    final cw = size.width / cols;
    final rng = math.Random(11);
    const step = 7.0;
    for (var i = 0; i < cols; i++) {
      final speed = 0.4 + rng.nextDouble() * 0.85;
      final offset = rng.nextDouble();
      final trail = 7 + rng.nextInt(6);
      final glyphW = rng.nextDouble() > 0.5 ? 2.4 : 3.2;
      final travel = size.height + trail * step;
      final head = ((t * speed + offset) % 1) * travel - 4;
      final x = i * cw + (cw - glyphW) / 2;
      for (var k = 0; k < trail; k++) {
        final y = head - k * step;
        if (y < -6 || y > size.height) continue;
        final fade = math.pow(1 - k / trail, 1.35).toDouble();
        final color = k == 0
            ? const Color(0xFFE9FFE8)
            : Color.lerp(
                const Color(0xFF063318),
                const Color(0xFF39FF6A),
                fade,
              )!;
        if (k == 0) {
          canvas.drawRect(
            Rect.fromLTWH(x - 1, y - 1, glyphW + 2, 7),
            Paint()
              ..color = const Color(0x6639FF6A)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
          );
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, glyphW, 5),
            const Radius.circular(0.6),
          ),
          Paint()
            ..color = color.withValues(alpha: k == 0 ? 1 : 0.35 + fade * 0.65),
        );
      }
    }
  }

  void _lava(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF12041A));
    final blobs = <Offset>[];
    final blobColors = <Color>[
      const Color(0xFFFF2E88),
      const Color(0xFFFF6B00),
      const Color(0xFFC084FC),
      const Color(0xFFFF0080),
      const Color(0xFFF5A623),
      const Color(0xFF7C3AED),
    ];
    for (var i = 0; i < 6; i++) {
      final x =
          size.width *
          (0.18 + 0.64 * (0.5 + 0.5 * math.sin(t * math.pi * 2 + i * 1.7)));
      final y =
          size.height *
          (0.2 + 0.6 * (0.5 + 0.5 * math.sin(t * math.pi * 1.1 + i * 2.3 + 1)));
      blobs.add(Offset(x, y));
    }
    for (var i = 0; i < blobs.length; i++) {
      final r = size.shortestSide * (0.22 + 0.06 * (i % 3));
      canvas.drawCircle(
        blobs[i],
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              blobColors[i].withValues(alpha: 0.85),
              blobColors[i].withValues(alpha: 0.35),
              blobColors[i].withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCircle(center: blobs[i], radius: r))
          ..blendMode = BlendMode.plus,
      );
    }
  }

  void _aurora(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF040C1C));
    for (var band = 0; band < 3; band++) {
      final path = Path();
      final base = size.height * (0.22 + band * 0.18);
      final color = band.isEven
          ? const Color(0xFF28FF88)
          : const Color(0xFFA03CFF);
      path.moveTo(0, size.height);
      for (var x = 0; x <= size.width.toInt(); x += 4) {
        final y =
            base +
            math.sin(x * 0.04 + t * math.pi * 2 + band) * 10 +
            math.sin(x * 0.09 + t * math.pi * 1.3 + band * 2) * 6;
        path.lineTo(x.toDouble(), y);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: 0.55),
              color.withValues(alpha: 0.08),
              Colors.transparent,
            ],
          ).createShader(Offset.zero & size),
      );
    }
  }

  void _pulse(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF100008));
    // lub-dub: dos picos por ciclo
    final phase = (t * 2) % 1.0;
    double beat;
    if (phase < 0.12) {
      beat = phase / 0.12;
    } else if (phase < 0.22) {
      beat = 1 - (phase - 0.12) / 0.1;
    } else if (phase < 0.32) {
      beat = (phase - 0.22) / 0.1 * 0.75;
    } else if (phase < 0.42) {
      beat = 0.75 * (1 - (phase - 0.32) / 0.1);
    } else {
      beat = 0;
    }
    final scale = 0.72 + 0.28 * beat;
    final center = size.center(Offset.zero);
    final heart = Path();
    for (var i = 0; i <= 64; i++) {
      final a = i / 64 * math.pi * 2;
      final x = 16 * math.pow(math.sin(a), 3);
      final y =
          -(13 * math.cos(a) -
              5 * math.cos(2 * a) -
              2 * math.cos(3 * a) -
              math.cos(4 * a));
      final p =
          center +
          Offset(
            x * size.shortestSide * 0.022 * scale,
            y * size.shortestSide * 0.022 * scale,
          );
      if (i == 0) {
        heart.moveTo(p.dx, p.dy);
      } else {
        heart.lineTo(p.dx, p.dy);
      }
    }
    heart.close();
    canvas.drawPath(
      heart,
      Paint()
        ..color = const Color(0xFFFF1E3C).withValues(alpha: 0.35 + 0.55 * beat)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 6 * beat),
    );
    canvas.drawPath(
      heart,
      Paint()
        ..color = Color.lerp(
          const Color(0xFFFF1E3C),
          Colors.white,
          0.15 + 0.35 * beat,
        )!,
    );
  }

  void _radar(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF020806));
    final center = size.center(Offset.zero);
    final maxR = size.shortestSide * 0.48;
    const green = Color(0xFF00FF46);
    for (var i = 1; i <= 3; i++) {
      canvas.drawCircle(
        center,
        maxR * i / 3,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = green.withValues(alpha: 0.25),
      );
    }
    final sweep = t * math.pi * 2;
    final sweepPath = Path()
      ..moveTo(center.dx, center.dy)
      ..arcTo(
        Rect.fromCircle(center: center, radius: maxR),
        sweep - 0.55,
        0.55,
        false,
      )
      ..close();
    canvas.drawPath(sweepPath, Paint()..color = green.withValues(alpha: 0.28));
    canvas.drawLine(
      center,
      center + Offset(math.cos(sweep), math.sin(sweep)) * maxR,
      Paint()
        ..color = green
        ..strokeWidth = 1.5,
    );
    final rng = math.Random(7);
    for (var i = 0; i < 8; i++) {
      final life = ((t * 1.7 + rng.nextDouble()) % 1.0);
      final fade = (1 - life).clamp(0.0, 1.0);
      final ang = rng.nextDouble() * math.pi * 2;
      final rad = maxR * (0.2 + rng.nextDouble() * 0.7);
      final p = center + Offset(math.cos(ang), math.sin(ang)) * rad;
      canvas.drawCircle(
        p,
        1.6,
        Paint()..color = green.withValues(alpha: 0.2 + 0.8 * fade),
      );
    }
    canvas.drawCircle(center, 2.2, Paint()..color = green);
  }

  void _kaleido(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF0A0414));
    final center = size.center(Offset.zero);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(t * math.pi * 2);
    for (var wedge = 0; wedge < 6; wedge++) {
      canvas.save();
      canvas.rotate(wedge * math.pi / 3);
      if (wedge.isOdd) canvas.scale(1, -1);
      final hue = (wedge * 55 + t * 360) % 360;
      final c = HSVColor.fromAHSV(1, hue, 0.85, 0.95).toColor();
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(size.shortestSide * 0.42, 0)
        ..lineTo(size.shortestSide * 0.28, size.shortestSide * 0.18)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(colors: [c, c.withValues(alpha: 0.15)])
              .createShader(
                Rect.fromLTWH(
                  0,
                  0,
                  size.shortestSide * 0.42,
                  size.shortestSide * 0.2,
                ),
              ),
      );
      canvas.drawCircle(
        Offset(size.shortestSide * 0.22, size.shortestSide * 0.08),
        5 + 3 * math.sin(t * math.pi * 2 + wedge),
        Paint()..color = Color.lerp(c, Colors.white, 0.35)!,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  void _worms(Canvas canvas, Size size) {
    _fill(canvas, size, const Color(0xFF050510));
    final palette = [
      const Color(0xFF39FF14),
      const Color(0xFFFF00AA),
      const Color(0xFF00E5FF),
      const Color(0xFFFFE600),
      const Color(0xFFFF6B00),
    ];
    for (var w = 0; w < 5; w++) {
      final path = Path();
      Offset? prev;
      for (var s = 0; s < 18; s++) {
        final u = t * (1.2 + w * 0.15) - s * 0.035;
        final x =
            size.width *
            (0.5 +
                0.4 *
                    math.sin(u * math.pi * 2 + w * 1.3) *
                    math.cos(u * math.pi + w));
        final y =
            size.height *
            (0.5 + 0.38 * math.cos(u * math.pi * 2 * 0.9 + w * 0.8));
        final p = Offset(x, y);
        if (prev == null) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
        prev = p;
      }
      final fade = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..color = palette[w].withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
      canvas.drawPath(path, fade);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..color = palette[w],
      );
    }
  }

  void _storm(Canvas canvas, Size size) {
    final flash = ((t * 5) % 1.0) < 0.06;
    _fill(
      canvas,
      size,
      flash ? const Color(0xFFB8C8E8) : const Color(0xFF060812),
    );
    final rng = math.Random(3);
    for (var i = 0; i < 28; i++) {
      final x = rng.nextDouble() * size.width;
      final speed = 0.5 + rng.nextDouble();
      final y = ((t * speed + rng.nextDouble()) % 1.0) * (size.height + 12) - 6;
      final paint = Paint()
        ..color = flash
            ? Colors.white
            : const Color(0xFF7890FF).withValues(alpha: 0.7)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(x, y), Offset(x, y + 6), paint);
    }
  }

  void _tide(Canvas canvas, Size size) {
    final sky = colors.isNotEmpty ? colors.first : const Color(0xFF040814);
    final water = colors.length > 1 ? colors[1] : const Color(0xFF1E78FF);
    _fill(canvas, size, sky);
    final level =
        size.height * (0.35 + 0.3 * (0.5 + 0.5 * math.sin(t * math.pi * 2)));
    final path = Path()..moveTo(0, size.height);
    for (var x = 0; x <= size.width.toInt(); x += 3) {
      final y = level + math.sin(x * 0.08 + t * math.pi * 4) * 5;
      path.lineTo(x.toDouble(), y);
    }
    path
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(water, Colors.white, 0.25)!,
            water,
            Color.lerp(water, Colors.black, 0.35)!,
          ],
        ).createShader(Offset.zero & size),
    );
  }

  void _kawaii(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFA8D0), Color(0xFFC8B0FF)],
        ).createShader(Offset.zero & size),
    );
    final phase = t * 6;
    final expr = phase.floor() % 6;
    final blink = expr < 2 && (phase % 1) >= 0.82;
    final bob = math.sin(t * math.pi * 2) * h * 0.03;
    final cx = w / 2;
    final cy = h * 0.54 + bob;
    final face = Rect.fromCenter(
      center: Offset(cx, cy),
      width: w * 0.72,
      height: h * 0.78,
    );
    canvas.drawOval(
      face.inflate(w * 0.012),
      Paint()..color = const Color(0xFF402430),
    );
    canvas.drawOval(face, Paint()..color = const Color(0xFFFFD6BA));
    final blush = Paint()..color = const Color(0xFFFF82A0);
    for (final side in const [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx + side * w * 0.16, cy + h * 0.08),
          width: w * 0.12,
          height: h * 0.09,
        ),
        blush,
      );
    }

    final ink = Paint()
      ..color = const Color(0xFF402430)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, w * 0.014)
      ..strokeCap = StrokeCap.round;

    void eyeOpen(double ex, {double ry = 0.18}) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(ex, cy - h * 0.08),
          width: w * 0.09,
          height: h * ry,
        ),
        Paint()..color = const Color(0xFF402430),
      );
      canvas.drawCircle(
        Offset(ex - w * 0.012, cy - h * 0.11),
        math.max(1, w * 0.012),
        Paint()..color = Colors.white,
      );
    }

    void eyeShut(double ex) {
      final y = cy - h * 0.05;
      canvas.drawPath(
        Path()
          ..moveTo(ex - w * 0.045, y)
          ..quadraticBezierTo(ex, y - h * 0.045, ex + w * 0.045, y),
        ink,
      );
    }

    void chev(double ex, {required bool inwardRight}) {
      final dir = inwardRight ? -1.0 : 1.0;
      canvas.drawPath(
        Path()
          ..moveTo(ex + dir * w * 0.028, cy - h * 0.15)
          ..lineTo(ex - dir * w * 0.02, cy - h * 0.07)
          ..lineTo(ex + dir * w * 0.028, cy + h * 0.01),
        ink,
      );
    }

    final left = cx - w * 0.14;
    final right = cx + w * 0.14;
    if (expr == 2) {
      _heart(canvas, Offset(left, cy - h * 0.08), w * 0.055);
      _heart(canvas, Offset(right, cy - h * 0.08), w * 0.055);
    } else if (expr == 4) {
      eyeShut(left);
      eyeShut(right);
    } else if (expr == 5) {
      chev(left, inwardRight: false);
      chev(right, inwardRight: true);
    } else if (expr == 1 && !blink) {
      eyeShut(left);
      eyeOpen(right);
    } else if (blink) {
      eyeShut(left);
      eyeShut(right);
    } else if (expr == 3) {
      eyeOpen(left, ry: 0.2);
      eyeOpen(right, ry: 0.2);
    } else {
      eyeOpen(left);
      eyeOpen(right);
    }

    final mouth = Paint()
      ..color = const Color(0xFFB43C5A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, w * 0.018)
      ..strokeCap = StrokeCap.round;
    if (expr == 3) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx, cy + h * 0.14),
          width: w * 0.08,
          height: h * 0.14,
        ),
        Paint()..color = const Color(0xFFB43C5A),
      );
    } else if (expr == 4) {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx, cy + h * 0.12),
          width: w * 0.1,
          height: h * 0.07,
        ),
        0.3,
        math.pi - 0.6,
        false,
        mouth,
      );
    } else if (expr == 5) {
      for (final side in const [-1.0, 1.0]) {
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(cx + side * w * 0.035, cy + h * 0.1),
            width: w * 0.08,
            height: h * 0.08,
          ),
          0.2,
          math.pi - 0.4,
          false,
          mouth,
        );
      }
    } else {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx, cy + h * 0.04),
          width: w * 0.26,
          height: h * 0.26,
        ),
        0.3,
        math.pi - 0.6,
        false,
        mouth,
      );
    }

    if (expr == 2) {
      _spark(
        canvas,
        Offset(w * 0.14, h * 0.2),
        w * 0.03,
        const Color(0xFFFFE650),
      );
      _spark(canvas, Offset(w * 0.86, h * 0.24), w * 0.022, Colors.white);
    }
    if (expr == 4) {
      final z = TextPainter(
        text: TextSpan(
          text: 'z',
          style: TextStyle(
            color: const Color(0xFF402430),
            fontSize: math.max(8, w * 0.07),
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      z.paint(canvas, Offset(cx + w * 0.2, cy - h * 0.34));
    }
  }

  void _heart(Canvas canvas, Offset c, double s) {
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy + s * 0.9)
        ..cubicTo(
          c.dx - s * 1.7,
          c.dy - s * 0.2,
          c.dx - s * 0.4,
          c.dy - s * 1.5,
          c.dx,
          c.dy - s * 0.45,
        )
        ..cubicTo(
          c.dx + s * 0.4,
          c.dy - s * 1.5,
          c.dx + s * 1.7,
          c.dy - s * 0.2,
          c.dx,
          c.dy + s * 0.9,
        ),
      Paint()..color = const Color(0xFFFF3264),
    );
  }

  void _spark(Canvas canvas, Offset c, double r, Color color) {
    final p = Paint()
      ..color = color
      ..strokeWidth = math.max(1.2, r * 0.35)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c.translate(-r, 0), c.translate(r, 0), p);
    canvas.drawLine(c.translate(0, -r), c.translate(0, r), p);
  }

  @override
  bool shouldRepaint(covariant _FxPainter old) =>
      old.t != t || old.id != id || old.colors != colors;
}

/// Paleta de 37 colores del fuego de Doom, de negro a blanco.
const _doomPalette = <Color>[
  Color(0xFF070707),
  Color(0xFF1F0707),
  Color(0xFF2F0F07),
  Color(0xFF470F07),
  Color(0xFF571707),
  Color(0xFF671F07),
  Color(0xFF771F07),
  Color(0xFF8F2707),
  Color(0xFF9F2F07),
  Color(0xFFAF3F07),
  Color(0xFFBF4707),
  Color(0xFFC74707),
  Color(0xFFDF4F07),
  Color(0xFFDF5707),
  Color(0xFFDF5707),
  Color(0xFFD75F07),
  Color(0xFFD75F07),
  Color(0xFFD7670F),
  Color(0xFFCF6F0F),
  Color(0xFFCF770F),
  Color(0xFFCF7F0F),
  Color(0xFFCF8717),
  Color(0xFFC78717),
  Color(0xFFC78F17),
  Color(0xFFC7971F),
  Color(0xFFBF9F1F),
  Color(0xFFBF9F1F),
  Color(0xFFBFA727),
  Color(0xFFBFA727),
  Color(0xFFBFAF2F),
  Color(0xFFB7AF2F),
  Color(0xFFB7B72F),
  Color(0xFFB7B737),
  Color(0xFFCFCF6F),
  Color(0xFFDFDF9F),
  Color(0xFFEFEFC7),
  Color(0xFFFFFFFF),
];

/// El calor nace en la fila de abajo y cada cuadro sube un pixel, con viento y pérdida.
class _DoomFire {
  _DoomFire();

  static final shared = _DoomFire();

  final _rng = math.Random(4);
  Uint8List heat = Uint8List(0);
  int cols = 0, rows = 0;
  double _lastT = -1, _acc = 0;

  void ensure(int nextCols, int nextRows) {
    if (cols == nextCols && rows == nextRows && heat.isNotEmpty) return;
    cols = nextCols;
    rows = nextRows;
    heat = Uint8List(cols * rows);
    for (var x = 0; x < cols; x++) {
      heat[(rows - 1) * cols + x] = 36;
    }
    for (var i = 0; i < rows * 2 + 16; i++) {
      _step();
    }
    _lastT = -1;
    _acc = 0;
  }

  void advance(double t) {
    if (_lastT < 0) {
      _lastT = t;
      return;
    }
    var dt = t - _lastT;
    if (dt < 0) dt += 1;
    _lastT = t;
    _acc += dt * 100;
    var steps = 0;
    while (_acc >= 1 && steps < 4) {
      _step();
      _acc -= 1;
      steps++;
    }
    if (_acc > 2) _acc = 0;
  }

  void _step() {
    final w = cols;
    for (var x = 0; x < w; x++) {
      heat[(rows - 1) * w + x] = 36;
    }
    for (var y = 1; y < rows; y++) {
      for (var x = 0; x < w; x++) {
        final src = y * w + x;
        final pixel = heat[src];
        if (pixel == 0) {
          heat[src - w] = 0;
          continue;
        }
        final wind = _rng.nextInt(4);
        var dstX = x - wind + 1;
        if (dstX < 0) dstX = 0;
        if (dstX >= w) dstX = w - 1;
        final decay = pixel - (wind & 1);
        heat[(y - 1) * w + dstX] = decay < 0 ? 0 : decay;
      }
    }
  }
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
