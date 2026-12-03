import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/doom_speaker.dart';
import '../audio/game_sfx.dart';
import '../ble/hebilla_ble.dart';
import '../theme.dart';

/// Juegos: corren en la hebilla. Acá se elige y se manda el control.
class GamesTab extends StatefulWidget {
  const GamesTab({super.key, required this.ble});
  final HebillaBle ble;

  @override
  State<GamesTab> createState() => _GamesTabState();
}

class _GamesTabState extends State<GamesTab>
    with SingleTickerProviderStateMixin {
  String? _playing;
  String? _starting;
  late final AnimationController _clock;
  final _sfx = GameSfx();
  final _doomAudio = DoomSpeaker();
  var _hear = false;
  var _prevScore = '0';

  HebillaBle get ble => widget.ble;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
    _prevScore = ble.score.value;
    ble.score.addListener(_onScore);
    ble.gameOver.addListener(_onOver);
    _sfx.load();
  }

  @override
  void dispose() {
    _hear = false;
    ble.score.removeListener(_onScore);
    ble.gameOver.removeListener(_onOver);
    _sfx.dispose();
    _clock.dispose();
    if (_playing != null && ble.connected) ble.stopGame();
    ble.onDoomPcm = null;
    _doomAudio.stop();
    super.dispose();
  }

  void _onScore() {
    final now = ble.score.value;
    final prev = _prevScore;
    _prevScore = now;
    if (!_hear || _playing == null) return;
    final game = _playing!;
    scheduleMicrotask(() {
      if (!mounted || !_hear || _playing != game || ble.gameOver.value) return;
      _sfx.onScore(game, prev, now);
    });
  }

  void _onOver() {
    if (!_hear || _playing == null || !ble.gameOver.value) return;
    _sfx.onOver(_playing!, ble.score.value);
  }

  Future<void> _play(String game) async {
    if (_starting != null) return;
    if (!ble.connected) {
      _toast('Conectá la hebilla');
      return;
    }
    HapticFeedback.selectionClick();
    _hear = false;
    setState(() => _starting = game);
    if (game == 'doom') {
      ble.doomHud.value = null;
      ble.onDoomPcm = _doomAudio.push;
      await _doomAudio.start();
    }
    final ok = await ble.startGame(game);
    if (!mounted) return;
    _prevScore = ble.score.value;
    if (ok) {
      _clock.stop();
      _hear = true;
      _sfx.begin();
      setState(() {
        _starting = null;
        _playing = game;
      });
    } else {
      if (game == 'doom') {
        ble.onDoomPcm = null;
        await _doomAudio.stop();
      }
      setState(() => _starting = null);
      _toast('No se pudo iniciar');
    }
  }

  Future<void> _exit() async {
    _hear = false;
    ble.onDoomPcm = null;
    await _doomAudio.stop();
    ble.doomHud.value = null;
    await ble.stopGame();
    if (!mounted) return;
    _clock.repeat();
    setState(() => _playing = null);
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) =>
      _playing == null ? _menu() : _controller();

  Widget _menu() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Text(
          'Se juegan en la hebilla. Acá solo controlás.',
          style: TextStyle(color: V.dim, fontSize: 12),
        ),
      ),
      Expanded(
        child: GridView.count(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.74,
          children: [
            for (final g in _games)
              _GameTile(
                game: g,
                clock: _clock,
                enabled: ble.connected,
                busy: _starting == g.id,
                onTap: () => _play(g.id),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _controller() {
    final g = _games.firstWhere((e) => e.id == _playing);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: ValueListenableBuilder<bool>(
        valueListenable: ble.gameOver,
        builder: (_, over, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _Screen(game: g, t: 0, width: 52, height: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    g.title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                OutlinedButton(onPressed: _exit, child: const Text('Salir')),
              ],
            ),
            const SizedBox(height: 14),
            if (g.id == 'doom') ...[
              ValueListenableBuilder<DoomHud?>(
                valueListenable: ble.doomHud,
                builder: (_, hud, _) => AspectRatio(
                  aspectRatio: 320 / 32,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(color: Color(0xFF000000)),
                    child: hud == null
                        ? const SizedBox.expand()
                        : CustomPaint(
                            painter: _DoomHudPainter(hud),
                            size: Size.infinite,
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                g.hint,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: V.muted,
                ),
              ),
            ]
            else
              ValueListenableBuilder<String>(
                valueListenable: ble.score,
                builder: (_, score, _) => Column(
                  children: [
                    _ScoreBoard(game: g, score: score, over: over),
                    const SizedBox(height: 10),
                    Text(
                      _hint(g, over, score),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: over ? V.heart : V.muted,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Expanded(
              child: _Controls(
                game: g,
                over: over,
                onKey: ble.sendKey,
                onPress: (key) => _sfx.press(g.id, key, over: over),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Game {
  const _Game({
    required this.id,
    required this.title,
    required this.blurb,
    required this.hint,
    required this.overHint,
    required this.accent,
    required this.paint,
  });

  final String id, title, blurb, hint, overHint;
  final Color accent;
  final void Function(Canvas canvas, Size size, double t) paint;
}

String _hint(_Game g, bool over, String score) {
  if (!over) return g.hint;
  if (g.id != 'pong') return g.overHint;
  final parts = score.split('–');
  final you = int.tryParse(parts.first.trim()) ?? 0;
  final cpu = parts.length > 1 ? int.tryParse(parts[1].trim()) ?? 0 : 0;
  if (you > cpu) return 'Ganaste. A para la revancha.';
  if (cpu > you) return 'Perdiste. A para la revancha.';
  return g.overHint;
}

final _games = <_Game>[
  _Game(
    id: 'snake',
    title: 'Snake',
    blurb: 'Comé y crecé',
    hint: 'Las flechas giran. A reinicia si perdés.',
    overHint: 'Te mordiste. A para reiniciar.',
    accent: V.cyan,
    paint: _paintSnake,
  ),
  _Game(
    id: 'flappy',
    title: 'Flappy',
    blurb: 'Pasá los caños',
    hint: 'Tocá para aletear. Un punto por caño.',
    overHint: 'Chocaste. Tocá para reiniciar.',
    accent: V.cyan,
    paint: _paintFlappy,
  ),
  _Game(
    id: 'dino',
    title: 'Dino',
    blurb: 'Saltá los cactus',
    hint: 'Tocá para saltar. Cada vez va más rápido.',
    overHint: 'Te agarró un cactus. Tocá para reiniciar.',
    accent: V.text,
    paint: _paintDino,
  ),
  _Game(
    id: 'pong',
    title: 'Pong',
    blurb: 'Al primero en 7',
    hint: 'Mantené arriba o abajo. Vos a la izquierda.',
    overHint: 'A para la revancha.',
    accent: V.magenta,
    paint: _paintPong,
  ),
  _Game(
    id: 'doom',
    title: 'Doom',
    blurb: 'En la hebilla',
    hint: 'La barra queda acá. Arriba avanza, los costados giran.',
    overHint: '',
    accent: V.heart,
    paint: _paintDoom,
  ),
];

class _GameTile extends StatefulWidget {
  const _GameTile({
    required this.game,
    required this.clock,
    required this.enabled,
    required this.busy,
    required this.onTap,
  });

  final _Game game;
  final Animation<double> clock;
  final bool enabled, busy;
  final VoidCallback onTap;

  @override
  State<_GameTile> createState() => _GameTileState();
}

class _GameTileState extends State<_GameTile> {
  bool _down = false;

  void _setDown(bool v) {
    if (_down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final on = widget.enabled && !widget.busy;
    return Opacity(
      opacity: widget.enabled ? 1 : 0.4,
      child: GestureDetector(
        onTapDown: on ? (_) => _setDown(true) : null,
        onTapUp: on ? (_) => _setDown(false) : null,
        onTapCancel: on ? () => _setDown(false) : null,
        onTap: on ? widget.onTap : null,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 90),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: V.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: widget.clock,
                            builder: (_, _) => CustomPaint(
                              painter: _ScenePainter(
                                g.paint,
                                widget.clock.value,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: widget.busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: V.cyan,
                                  ),
                                )
                              : const _PlayBadge(),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    color: V.surface,
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          g.blurb,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: V.muted,
                            fontSize: 11,
                            height: 1.2,
                          ),
                        ),
                      ],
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

class _PlayBadge extends StatelessWidget {
  const _PlayBadge();

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: const Color(0xCC07060F),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: V.borderHi),
    ),
    child: CustomPaint(size: const Size(8, 8), painter: _PlayMark()),
  );
}

class _PlayMark extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(size.width * 0.2, size.height * 0.05)
      ..lineTo(size.width * 0.88, size.height * 0.5)
      ..lineTo(size.width * 0.2, size.height * 0.95)
      ..close();
    canvas.drawPath(p, Paint()..color = V.text);
  }

  @override
  bool shouldRepaint(_PlayMark oldDelegate) => false;
}

class _Screen extends StatelessWidget {
  const _Screen({
    required this.game,
    required this.t,
    required this.width,
    required this.height,
  });

  final _Game game;
  final double t, width, height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: SizedBox(
      width: width,
      height: height,
      child: CustomPaint(painter: _ScenePainter(game.paint, t)),
    ),
  );
}

class _ScoreBoard extends StatelessWidget {
  const _ScoreBoard({
    required this.game,
    required this.score,
    required this.over,
  });

  final _Game game;
  final String score;
  final bool over;

  @override
  Widget build(BuildContext context) {
    final pong = game.id == 'pong';
    final parts = score.split('–');
    final you = parts.isNotEmpty ? parts.first.trim() : '0';
    final cpu = parts.length > 1 ? parts[1].trim() : '0';
    final youN = int.tryParse(you) ?? 0;
    final cpuN = int.tryParse(cpu) ?? 0;
    final won = pong && over && youN > cpuN;
    final lost = pong && over && cpuN > youN;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF090812),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: over ? V.heart : game.accent.withValues(alpha: 0.85),
        ),
      ),
      child: pong
          ? Row(
              children: [
                Expanded(
                  child: _pongSide('Vos', you, !over || won ? V.cyan : V.heart),
                ),
                Container(width: 1, height: 42, color: V.border),
                Expanded(
                  child: _pongSide(
                    'Máquina',
                    cpu,
                    !over || lost ? V.magenta : V.heart,
                  ),
                ),
              ],
            )
          : Column(
              children: [
                Text(over ? 'GAME OVER' : 'PUNTOS', style: label),
                const SizedBox(height: 2),
                Text(
                  score,
                  style: TextStyle(
                    fontSize: 44,
                    height: 1.05,
                    fontWeight: FontWeight.w700,
                    color: over ? V.heart : V.text,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _pongSide(String caption, String value, Color color) => Column(
    children: [
      Text(caption, style: label),
      const SizedBox(height: 2),
      Text(
        value,
        style: TextStyle(
          fontSize: 36,
          height: 1.05,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    ],
  );
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.game,
    required this.over,
    required this.onKey,
    required this.onPress,
  });

  final _Game game;
  final bool over;
  final void Function(int key) onKey;
  final void Function(int key) onPress;

  @override
  Widget build(BuildContext context) {
    return switch (game.id) {
      'doom' => Column(
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: _PadButton(
                    label: 'ENTER',
                    onDown: () => onKey(7),
                    onPress: () => onPress(7),
                    repeat: true,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PadButton(
                    label: 'MENÚ',
                    onDown: () => onKey(8),
                    onPress: () => onPress(8),
                    repeat: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                const gap = 8.0;
                var s = math.min(56.0, (c.maxHeight - gap * 2) / 3);
                final need = s * 3 + gap * 2 + 12 + s * 1.35;
                if (need > c.maxWidth) {
                  s = (c.maxWidth - gap * 2 - 12) / 4.35;
                }
                s = s.clamp(32.0, 56.0);
                return Row(
                  children: [
                    _DPad(onKey: onKey, onPress: onPress, size: s),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(
                            child: _PadButton(
                              label: 'DISPARO',
                              primary: true,
                              onDown: () => onKey(5),
                              onPress: () => onPress(5),
                              repeat: true,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Expanded(
                            child: _PadButton(
                              label: 'USAR',
                              onDown: () => onKey(6),
                              onPress: () => onPress(6),
                              repeat: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      'dino' || 'flappy' => _JumpPad(
        label: over ? 'REINTENTAR' : (game.id == 'dino' ? 'SALTAR' : 'ALETEAR'),
        hint: over ? 'tocá de nuevo' : 'tocá en cualquier parte',
        onDown: () {
          onPress(5);
          onKey(5);
        },
      ),
      'pong' => Column(
        children: [
          Expanded(
            child: _PadButton(
              arrow: _Dir.up,
              label: 'ARRIBA',
              onDown: () => onKey(1),
              onPress: () => onPress(1),
              repeat: true,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _PadButton(
              arrow: _Dir.down,
              label: 'ABAJO',
              onDown: () => onKey(2),
              onPress: () => onPress(2),
              repeat: true,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            child: _PadButton(
              label: over ? 'REVANCHA' : 'A',
              primary: over,
              onDown: () => onKey(5),
              onPress: () => onPress(5),
            ),
          ),
        ],
      ),
      _ => LayoutBuilder(
        builder: (context, c) {
          const gap = 8.0;
          var s = math.min(60.0, (c.maxHeight - gap * 2) / 3);
          final need = s * 4.35 + gap * 2 + 12;
          if (need > c.maxWidth) s = (c.maxWidth - gap * 2 - 12) / 4.35;
          s = s.clamp(36.0, 60.0);
          final room = c.maxWidth - (s * 3 + gap * 2) - 12;
          final a = math.min(s * 1.35, math.max(36.0, room));
          return Column(
            children: [
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _DPad(onKey: onKey, onPress: onPress, size: s),
                  _PadButton(
                    label: 'A',
                    size: a,
                    circle: true,
                    primary: over,
                    onDown: () => onKey(5),
                    onPress: () => onPress(5),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    };
  }
}

class _DPad extends StatelessWidget {
  const _DPad({required this.onKey, required this.onPress, this.size = 60});
  final void Function(int) onKey;
  final void Function(int) onPress;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = size;
    const gap = 8.0;
    Widget b(_Dir dir, int k) => _PadButton(
      arrow: dir,
      size: s,
      onDown: () => onKey(k),
      onPress: () => onPress(k),
      repeat: true,
    );
    return SizedBox(
      width: s * 3 + gap * 2,
      height: s * 3 + gap * 2,
      child: Stack(
        children: [
          Positioned(left: s + gap, top: 0, child: b(_Dir.up, 1)),
          Positioned(left: s + gap, top: (s + gap) * 2, child: b(_Dir.down, 2)),
          Positioned(left: 0, top: s + gap, child: b(_Dir.left, 3)),
          Positioned(
            left: (s + gap) * 2,
            top: s + gap,
            child: b(_Dir.right, 4),
          ),
        ],
      ),
    );
  }
}

/// Botón que reacciona al tocar, sin esperar a soltar.
class _PadButton extends StatefulWidget {
  const _PadButton({
    this.arrow,
    this.label,
    this.size,
    required this.onDown,
    this.onPress,
    this.repeat = false,
    this.circle = false,
    this.primary = false,
  });

  final bool repeat, circle, primary;
  final _Dir? arrow;
  final String? label;
  final double? size;
  final VoidCallback onDown;
  final VoidCallback? onPress;

  @override
  State<_PadButton> createState() => _PadButtonState();
}

class _PadButtonState extends State<_PadButton> {
  bool _down = false;
  Timer? _timer;

  void _press() {
    HapticFeedback.lightImpact();
    widget.onPress?.call();
    widget.onDown();
    setState(() => _down = true);
    if (widget.repeat) {
      _timer?.cancel();
      _timer = Timer.periodic(
        const Duration(milliseconds: 40),
        (_) => widget.onDown(),
      );
    }
  }

  void _release() {
    _timer?.cancel();
    if (mounted) setState(() => _down = false);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.primary ? V.bg : V.text;
    final bg = widget.primary
        ? (_down ? const Color(0xFFD5D9E4) : V.text)
        : (_down ? V.border : V.surface);
    final border = widget.primary ? bg : (_down ? V.text : V.borderHi);
    return Listener(
      onPointerDown: (_) => _press(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: Container(
        width: widget.size,
        height: widget.size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: widget.circle ? null : BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: widget.arrow != null && widget.label != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PixelArrow(widget.arrow!),
                    const SizedBox(height: 8),
                    Text(
                      widget.label!,
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                )
              : widget.arrow != null
              ? _PixelArrow(widget.arrow!)
              : Text(
                  widget.label!,
                  style: TextStyle(
                    color: fg,
                    fontSize: widget.size == null ? 14 : 26,
                    fontWeight: FontWeight.w700,
                    letterSpacing: widget.size == null ? 1 : 0,
                  ),
                ),
        ),
      ),
    );
  }
}

enum _Dir { up, right, down, left }

/// Flecha de 7×7. Se dibuja hacia arriba y se rota.
class _PixelArrow extends StatelessWidget {
  const _PixelArrow(this.dir);
  final _Dir dir;

  static const _rows = [
    '...#...',
    '..###..',
    '.#####.',
    '...#...',
    '...#...',
    '...#...',
    '...#...',
  ];

  @override
  Widget build(BuildContext context) => RotatedBox(
    quarterTurns: dir.index,
    child: CustomPaint(
      size: const Size(22, 22),
      painter: _PixelArrowPainter(_rows),
    ),
  );
}

class _PixelArrowPainter extends CustomPainter {
  const _PixelArrowPainter(this.rows);
  final List<String> rows;

  @override
  void paint(Canvas canvas, Size size) {
    final n = rows.length;
    final px = size.width / n;
    final p = Paint()..color = V.text;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < rows[y].length; x++) {
        if (rows[y][x] != '#') continue;
        canvas.drawRect(Rect.fromLTWH(x * px, y * px, px, px), p);
      }
    }
  }

  @override
  bool shouldRepaint(_PixelArrowPainter oldDelegate) => false;
}

/// Zona grande para saltar o aletear.
class _JumpPad extends StatefulWidget {
  const _JumpPad({
    required this.onDown,
    required this.label,
    required this.hint,
  });

  final VoidCallback onDown;
  final String label, hint;

  @override
  State<_JumpPad> createState() => _JumpPadState();
}

class _JumpPadState extends State<_JumpPad> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) {
      HapticFeedback.lightImpact();
      widget.onDown();
      setState(() => _down = true);
    },
    onPointerUp: (_) => setState(() => _down = false),
    onPointerCancel: (_) => setState(() => _down = false),
    child: SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _down ? V.border : V.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _down ? V.text : V.borderHi),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                widget.label,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.hint,
                style: const TextStyle(fontSize: 12, color: V.muted),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ScenePainter extends CustomPainter {
  const _ScenePainter(this.paintScene, this.t);
  final void Function(Canvas canvas, Size size, double t) paintScene;
  final double t;

  @override
  void paint(Canvas canvas, Size size) => paintScene(canvas, size, t);

  @override
  bool shouldRepaint(_ScenePainter oldDelegate) => oldDelegate.t != t;
}

const _screen = Color(0xFF090812);

void _pixels(
  Canvas canvas,
  Size size,
  List<String> rows,
  Map<String, Color> pal,
) {
  canvas.drawRect(Offset.zero & size, Paint()..color = _screen);
  if (rows.isEmpty || size.isEmpty) return;
  final gh = rows.length;
  final gw = rows.first.length;
  final px = math.min(size.width / gw, size.height / gh);
  final ox = (size.width - px * gw) / 2;
  final oy = (size.height - px * gh) / 2;
  final p = Paint()..isAntiAlias = false;
  for (var y = 0; y < gh; y++) {
    final row = rows[y];
    for (var x = 0; x < gw && x < row.length; x++) {
      final color = pal[row[x]];
      if (color == null) continue;
      p.color = color;
      canvas.drawRect(
        Rect.fromLTWH(ox + x * px, oy + y * px, px + 0.6, px + 0.6),
        p,
      );
    }
  }
}

class _Grid {
  _Grid(this.w, this.h) : cells = List.filled(w * h, '.');
  final int w, h;
  final List<String> cells;

  void plot(int x, int y, String ch) {
    if (x < 0 || y < 0 || x >= w || y >= h) return;
    cells[y * w + x] = ch;
  }

  void fill(int x, int y, int w, int h, String ch) {
    for (var j = 0; j < h; j++) {
      for (var i = 0; i < w; i++) {
        plot(x + i, y + j, ch);
      }
    }
  }

  List<String> get rows => [
    for (var y = 0; y < h; y++) cells.skip(y * w).take(w).join(),
  ];
}

void _paintSnake(Canvas canvas, Size size, double t) {
  final g = _Grid(24, 16);
  final hop = t < 0.5 ? 0 : 1;
  g.fill(3 + hop, 10, 8, 2, 's');
  g.fill(9 + hop, 6, 2, 6, 's');
  g.fill(9 + hop, 6, 8, 2, 's');
  g.fill(15 + hop, 6, 3, 2, 'h');
  g.plot(17 + hop, 6, 'e');
  if (t < 0.78) g.fill(20, 6, 2, 2, 'f');
  _pixels(canvas, size, g.rows, {
    's': V.cyan,
    'h': V.text,
    'e': _screen,
    'f': V.heart,
  });
}

void _paintFlappy(Canvas canvas, Size size, double t) {
  final g = _Grid(24, 16);
  for (var y = 0; y < 16; y++) {
    if (y >= 4 && y <= 11) continue;
    g.fill(0, y, 3, 1, 'p');
    g.fill(20, y, 4, 1, 'p');
  }
  g.fill(3, 3, 1, 1, 'p');
  g.fill(3, 12, 1, 1, 'p');
  g.fill(19, 3, 1, 1, 'p');
  g.fill(19, 12, 1, 1, 'p');
  g.fill(6, 1, 3, 1, 'c');

  final y = 6 + (math.sin(t * math.pi * 2) * 1.4).round();
  g.fill(8, y, 5, 3, 'b');
  g.fill(7, y + 1, 1, 2, 'b');
  g.fill(13, y + 1, 2, 1, 'k');
  g.plot(11, y, 'e');
  g.fill(9, y + 3, 2, 1, 'b');
  _pixels(canvas, size, g.rows, {
    'p': const Color(0xFF2EC8F0),
    'b': V.text,
    'k': V.magenta,
    'e': _screen,
    'c': V.dim,
  });
}

void _paintDino(Canvas canvas, Size size, double t) {
  final g = _Grid(24, 16);
  g.fill(0, 14, 24, 1, 'g');
  g.fill(18, 7, 1, 7, 'c');
  g.fill(17, 9, 1, 2, 'c');
  g.fill(19, 10, 1, 2, 'c');

  g.fill(9, 7, 4, 2, 'd');
  g.plot(12, 7, 'e');
  g.plot(13, 8, 'd');
  g.fill(7, 9, 7, 3, 'd');
  g.fill(4, 10, 3, 1, 'd');
  g.plot(3, 9, 'd');
  g.fill(8, 12, 1, 1, 'd');
  g.fill(11, 12, 1, 1, 'd');
  if (t < 0.5) {
    g.fill(8, 13, 1, 1, 'd');
  } else {
    g.fill(11, 13, 1, 1, 'd');
  }
  _pixels(canvas, size, g.rows, {
    'd': V.text,
    'e': _screen,
    'c': V.cyan,
    'g': V.borderHi,
  });
}

class _DoomHudPainter extends CustomPainter {
  _DoomHudPainter(this.hud);
  final DoomHud hud;

  @override
  void paint(Canvas canvas, Size size) {
    final px = size.width / 320;
    final py = size.height / 32;
    final p = Paint()..isAntiAlias = false;
    final idx = hud.indices;
    final pal = hud.palette;
    for (var y = 0; y < 32; y++) {
      var x = 0;
      while (x < 320) {
        final v = idx[y * 320 + x];
        var x2 = x + 1;
        while (x2 < 320 && idx[y * 320 + x2] == v) {
          x2++;
        }
        p.color = Color(pal[v]);
        canvas.drawRect(
          Rect.fromLTWH(x * px, y * py, (x2 - x) * px + 0.4, py + 0.4),
          p,
        );
        x = x2;
      }
    }
  }

  @override
  bool shouldRepaint(_DoomHudPainter old) => old.hud != hud;
}

void _paintDoom(Canvas canvas, Size size, double t) {
  final g = _Grid(24, 16);
  g.fill(0, 0, 24, 3, 'c');
  g.fill(0, 11, 24, 5, 'f');
  g.fill(0, 3, 5, 8, 'w');
  g.fill(19, 3, 5, 8, 'w');
  g.fill(5, 4, 3, 7, 'w');
  g.fill(16, 4, 3, 7, 'w');
  g.fill(8, 5, 2, 6, 'd');
  g.fill(14, 5, 2, 6, 'd');
  final bob = t < 0.5 ? 0 : 1;
  g.fill(10, 6 + bob, 4, 4, 'e');
  g.plot(11, 7 + bob, 'o');
  g.plot(12, 7 + bob, 'o');
  _pixels(canvas, size, g.rows, {
    'c': const Color(0xFF1A120C),
    'f': const Color(0xFF3A2A22),
    'w': const Color(0xFF6A4030),
    'd': const Color(0xFF2A1810),
    'e': V.heart,
    'o': V.text,
  });
}

void _paintPong(Canvas canvas, Size size, double t) {
  final g = _Grid(24, 16);
  for (var y = 1; y < 15; y += 2) {
    g.plot(12, y, 'm');
  }
  final wave = math.sin(t * math.pi * 2);
  final py = (3 + wave * 4).round().clamp(1, 10);
  g.fill(1, py, 1, 5, 'a');
  final ay = (5 - wave * 3).round().clamp(1, 10);
  g.fill(22, ay, 1, 5, 'b');
  final u = t < 0.5 ? t * 2 : (1 - t) * 2;
  final bx = (4 + u * 14).round();
  final by = (6 + wave * 4).round().clamp(1, 13);
  g.fill(bx, by, 2, 2, 'o');
  _pixels(canvas, size, g.rows, {
    'a': V.cyan,
    'b': V.magenta,
    'o': V.text,
    'm': V.border,
  });
}
