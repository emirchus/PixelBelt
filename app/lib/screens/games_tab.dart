import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import '../audio/doom_speaker.dart';
import '../audio/game_sfx.dart';
import '../ble/hebilla_ble.dart';
import '../theme.dart';
import '../ui/adaptive.dart';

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
  var _preview = false;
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
    HapticFeedback.selectionClick();
    if (!ble.connected) {
      _clock.stop();
      setState(() {
        _preview = true;
        _playing = game;
      });
      return;
    }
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
    if (_preview) {
      _clock.repeat();
      setState(() {
        _preview = false;
        _playing = null;
      });
      return;
    }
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
    showToast(context, text);
  }

  @override
  Widget build(BuildContext context) =>
      _playing == null ? _menu() : _controller();

  Widget _menu() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: insetTop(context, const EdgeInsets.fromLTRB(16, 12, 16, 10)),
        child: Text(
          ble.connected
              ? 'Se juegan en la hebilla. Acá solo controlás.'
              : 'Sin hebilla: podés abrirlos para ver los controles.',
          style: TextStyle(color: V.dim, fontSize: 12),
        ),
      ),
      Expanded(
        child: GridView.count(
          padding: insetBottom(
            context,
            const EdgeInsets.fromLTRB(16, 0, 16, 16),
          ),
          crossAxisCount: isLandscape(context) ? 4 : 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: isLandscape(context) ? 0.86 : 0.74,
          children: [
            for (final g in _games)
              _GameTile(
                game: g,
                clock: _clock,
                enabled: true,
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
      padding: insetBottom(
        context,
        insetTop(context, const EdgeInsets.fromLTRB(16, 12, 16, 16)),
      ),
      child: ValueListenableBuilder<bool>(
        valueListenable: ble.gameOver,
        builder: (_, over, _) => isLandscape(context)
            ? _landscape(g, over)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._top(g, over),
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

  List<Widget> _top(_Game g, bool over) => [
    Row(
      children: [
        _Screen(game: g, t: 0, width: 56, height: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                g.title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 4),
              _StatusChip(
                text: _preview ? 'Vista previa' : 'En la hebilla',
                color: _preview ? V.muted : g.accent,
              ),
            ],
          ),
        ),
        AButton.outline(onPressed: _exit, child: const Text('Salir')),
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
        style: TextStyle(fontSize: 12, height: 1.35, color: V.muted),
      ),
    ] else
      ValueListenableBuilder<String>(
        valueListenable: ble.score,
        builder: (_, score, _) => Column(
          children: [
            _SwipeKeys(
              enabled: g.id == 'snake',
              onKey: (k) {
                ble.sendKey(k);
                _sfx.press(g.id, k, over: over);
              },
              child: _GameScreen(
                game: g,
                over: over,
                child: g.id == 'tama'
                    ? null
                    : _ScoreBoard(game: g, score: score, over: over),
              ),
            ),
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
  ];

  Widget _landscape(_Game g, bool over) {
    final keys = ble.sendKey;
    void press(int k) => _sfx.press(g.id, k, over: over);
    Widget pad(Widget Function(double size) build) => LayoutBuilder(
      builder: (context, c) => Center(
        child: build(math.min(c.maxHeight, c.maxWidth).clamp(96.0, 200.0)),
      ),
    );
    final jump = _JumpPad(
      label: over ? 'REINTENTAR' : (g.id == 'dino' ? 'SALTAR' : 'ALETEAR'),
      hint: over ? 'tocá de nuevo' : 'tocá en cualquier parte',
      onDown: () {
        press(5);
        keys(5);
      },
    );
    final a = pad(
      (s) => _PadButton(
        label: 'A',
        size: s * 0.7,
        circle: true,
        primary: over,
        onDown: () => keys(5),
        onPress: () => press(5),
      ),
    );
    final (Widget left, Widget right) = switch (g.id) {
      'doom' => (
        _Stick(onKey: keys, onPress: press),
        _DoomActions(onKey: keys, onPress: press),
      ),
      'dino' || 'flappy' => (jump, jump),
      'pong' => (_PaddleSlider(onKey: keys, onPress: press), a),
      _ => (pad((s) => _DirPad(onKey: keys, onPress: press, size: s)), a),
    };
    final extra = g.id == 'doom'
        ? [
            const SizedBox(height: 10),
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  Expanded(
                    child: _PadButton(
                      label: 'ENTER',
                      onDown: () => keys(7),
                      onPress: () => press(7),
                      repeat: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PadButton(
                      label: 'MENÚ',
                      onDown: () => keys(8),
                      onPress: () => press(8),
                      repeat: true,
                    ),
                  ),
                ],
              ),
            ),
          ]
        : const <Widget>[];
    final center = Center(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [..._top(g, over), ...extra],
        ),
      ),
    );
    if (g.id == 'tama') {
      return Row(
        children: [
          Expanded(flex: 5, child: center),
          const SizedBox(width: 16),
          Expanded(flex: 6, child: _TamaPanel(onKey: keys)),
        ],
      );
    }
    return Row(
      children: [
        Expanded(flex: 4, child: left),
        const SizedBox(width: 12),
        Expanded(flex: 6, child: center),
        const SizedBox(width: 12),
        Expanded(flex: 4, child: right),
      ],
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
    hint: 'Deslizá o usá las flechas para girar. A reinicia si perdés.',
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
    hint: 'Arrastrá la perilla: arriba sube, abajo baja. Vos a la izquierda.',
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
  _Game(
    id: 'tama',
    title: 'Tama',
    blurb: 'Cuidá a Shedinja',
    hint: 'Cuidalo desde acá: comer, jugar, dormir y bañar.',
    overHint: '',
    accent: V.heart,
    paint: _paintTama,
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
                              ? ASpinner(size: 16, color: V.cyan)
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
                          style: TextStyle(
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

/// Pantalla de la hebilla (320×170) con la escena del juego de fondo.
class _GameScreen extends StatelessWidget {
  const _GameScreen({required this.game, required this.over, this.child});
  final _Game game;
  final bool over;
  final Widget? child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: over ? V.heart : V.borderHi),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: AspectRatio(
        aspectRatio: 320 / 170,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _ScenePainter(game.paint, 0.35)),
            if (child != null)
              Align(
                alignment: Alignment.topCenter,
                child: Padding(padding: const EdgeInsets.all(10), child: child),
              ),
          ],
        ),
      ),
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(text, style: TextStyle(fontSize: 11, color: V.muted)),
    ],
  );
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
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF090812),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: over ? V.heart : game.accent.withValues(alpha: 0.85),
        ),
      ),
      child: pong
          ? SizedBox(
              width: 240,
              child: Row(
                children: [
                  Expanded(
                    child: _pongSide(
                      'Vos',
                      you,
                      !over || won ? V.cyan : V.heart,
                    ),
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
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(over ? 'GAME OVER' : 'PUNTOS', style: label),
                const SizedBox(height: 2),
                Text(
                  score,
                  style: TextStyle(
                    fontSize: 36,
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
    mainAxisSize: MainAxisSize.min,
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
      'tama' => _TamaPanel(onKey: onKey),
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
          const SizedBox(height: 12),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: _Stick(onKey: onKey, onPress: onPress),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 4,
                  child: _DoomActions(onKey: onKey, onPress: onPress),
                ),
              ],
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
            child: _PaddleSlider(onKey: onKey, onPress: onPress),
          ),
          const SizedBox(height: 12),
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
                  _DirPad(
                    onKey: onKey,
                    onPress: onPress,
                    size: s * 3 + gap * 2,
                  ),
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

class _TamaPanel extends StatelessWidget {
  const _TamaPanel({required this.onKey});
  final void Function(int key) onKey;

  @override
  Widget build(BuildContext context) {
    final ble = context.findAncestorStateOfType<_GamesTabState>()!.ble;
    return ValueListenableBuilder<List<int>?>(
      valueListenable: ble.tama,
      builder: (context, t, _) {
        final sleeping = t != null && t[6] == 1;
        Widget bar(String name, int i, Color c) {
          final v = t == null ? 0 : t[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(width: 78, child: Text(name, style: label)),
                Expanded(
                  child: AProgressBar(
                    value: v / 100,
                    height: 10,
                    color: v > 25 ? c : V.heart,
                    trackColor: V.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text('$v', textAlign: TextAlign.end, style: label),
                ),
              ],
            ),
          );
        }

        Widget btn(String text, int key, {bool primary = false}) => Expanded(
          child: _PadButton(
            label: text,
            primary: primary,
            onDown: () => onKey(key),
          ),
        );

        return Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(t == null ? 'Nivel –' : 'Nivel ${t[5]}', style: label),
                Text(
                  t == null
                      ? ''
                      : [
                          if (sleeping) 'Durmiendo',
                          if (t[4] > 0) 'Popó x${t[4]}',
                        ].join(' · '),
                  style: label,
                ),
              ],
            ),
            const SizedBox(height: 10),
            bar('Comida', 0, V.cyan),
            bar('Ánimo', 1, V.magenta),
            bar('Energía', 2, V.text),
            bar('Limpieza', 3, V.cyan),
            const SizedBox(height: 4),
            Expanded(
              child: Row(
                children: [
                  btn('COMER', 9, primary: true),
                  const SizedBox(width: 10),
                  btn('JUGAR', 10),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Row(
                children: [
                  btn(sleeping ? 'DESPERTAR' : 'DORMIR', 11),
                  const SizedBox(width: 10),
                  btn('BAÑAR', 12),
                  const SizedBox(width: 10),
                  btn('MIMAR', 13),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Mantiene las teclas activas y las repite mientras el dedo siga apoyado.
class _DoomActions extends StatelessWidget {
  const _DoomActions({required this.onKey, required this.onPress});
  final void Function(int) onKey, onPress;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final d = math.min(math.min(c.maxWidth * 0.78, c.maxHeight * 0.5), 140.0);
      final u = d * 0.66;
      return Stack(
        children: [
          Positioned(
            right: 0,
            bottom: 4,
            child: _PadButton(
              label: 'DISPARO',
              size: d,
              circle: true,
              primary: true,
              onDown: () => onKey(5),
              onPress: () => onPress(5),
              repeat: true,
            ),
          ),
          Positioned(
            right: math.min(d * 0.7, c.maxWidth - u),
            bottom: d + 14,
            child: _PadButton(
              label: 'USAR',
              size: u,
              circle: true,
              onDown: () => onKey(6),
              onPress: () => onPress(6),
              repeat: true,
            ),
          ),
        ],
      );
    },
  );
}

/// Mantiene las teclas activas y las repite mientras el dedo siga apoyado.
class _KeyHold {
  _KeyHold(this.onKey, this.onPress);
  final void Function(int) onKey, onPress;
  var _keys = <int>{};
  Timer? _timer;

  void set(Set<int> next) {
    final added = next.difference(_keys);
    if (added.isNotEmpty) HapticFeedback.selectionClick();
    for (final k in added) {
      onPress(k);
      onKey(k);
    }
    _keys = next;
    if (next.isEmpty) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(const Duration(milliseconds: 40), (_) {
        for (final k in _keys) {
          onKey(k);
        }
      });
    }
  }

  void dispose() => _timer?.cancel();
}

/// Cruceta de un solo toque: la dirección cambia al arrastrar, sin levantar.
class _DirPad extends StatefulWidget {
  const _DirPad({
    required this.onKey,
    required this.onPress,
    required this.size,
  });
  final void Function(int) onKey, onPress;
  final double size;

  @override
  State<_DirPad> createState() => _DirPadState();
}

class _DirPadState extends State<_DirPad> {
  late final _hold = _KeyHold(widget.onKey, widget.onPress);
  int? _pointer;
  Offset _v = Offset.zero;
  int? _dir;

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  void _update(Offset local) {
    final r = widget.size / 2;
    final v = local - Offset(r, r);
    int? dir;
    if (v.distance > r * 0.22) {
      dir = v.dx.abs() > v.dy.abs() ? (v.dx > 0 ? 4 : 3) : (v.dy > 0 ? 2 : 1);
    }
    if (dir != _dir) _hold.set({?dir});
    setState(() {
      _dir = dir;
      _v = v.distance == 0 ? v : v / v.distance * math.min(v.distance, r);
    });
  }

  void _end() {
    _pointer = null;
    _hold.set({});
    setState(() {
      _dir = null;
      _v = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final cell = s * 0.34;
    Widget arrow(_Dir d, int key, Alignment at) => Align(
      alignment: at,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        width: cell,
        height: cell,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _dir == key ? V.cyan.withValues(alpha: 0.28) : null,
          borderRadius: BorderRadius.circular(14),
        ),
        child: _PixelArrow(d),
      ),
    );
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_pointer != null) return;
        _pointer = e.pointer;
        HapticFeedback.lightImpact();
        _update(e.localPosition);
      },
      onPointerMove: (e) {
        if (e.pointer == _pointer) _update(e.localPosition);
      },
      onPointerUp: (e) {
        if (e.pointer == _pointer) _end();
      },
      onPointerCancel: (e) {
        if (e.pointer == _pointer) _end();
      },
      child: Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
          color: V.surface,
          shape: BoxShape.circle,
          border: Border.all(color: _dir == null ? V.borderHi : V.cyan),
          boxShadow: [BoxShadow(color: V.border, offset: const Offset(0, 3))],
        ),
        child: Stack(
          children: [
            arrow(_Dir.up, 1, Alignment.topCenter),
            arrow(_Dir.down, 2, Alignment.bottomCenter),
            arrow(_Dir.left, 3, Alignment.centerLeft),
            arrow(_Dir.right, 4, Alignment.centerRight),
            Center(
              child: Transform.translate(
                offset: _v * 0.25,
                child: Container(
                  width: s * 0.26,
                  height: s * 0.26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _dir == null
                        ? V.border
                        : V.cyan.withValues(alpha: 0.5),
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

/// Stick flotante: aparece donde apoyás el pulgar. Combina avance y giro.
class _Stick extends StatefulWidget {
  const _Stick({required this.onKey, required this.onPress});
  final void Function(int) onKey, onPress;

  @override
  State<_Stick> createState() => _StickState();
}

class _StickState extends State<_Stick> {
  static const _r = 56.0;
  late final _hold = _KeyHold(widget.onKey, widget.onPress);
  int? _pointer;
  Offset? _origin;
  Offset _knob = Offset.zero;

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  void _move(Offset local) {
    final o = _origin!;
    var d = local - o;
    if (d.distance > _r) d = d / d.distance * _r;
    const dz = _r * 0.32;
    _hold.set({
      if (d.dy < -dz) 1,
      if (d.dy > dz) 2,
      if (d.dx < -dz) 3,
      if (d.dx > dz) 4,
    });
    setState(() => _knob = d);
  }

  void _end() {
    _pointer = null;
    _hold.set({});
    setState(() {
      _origin = null;
      _knob = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final rest = Offset(size.width / 2, size.height - _r - 12);
      final o = _origin ?? rest;
      final active = _origin != null;
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (_pointer != null) return;
          _pointer = e.pointer;
          HapticFeedback.lightImpact();
          _origin = Offset(
            e.localPosition.dx.clamp(_r, math.max(_r, size.width - _r)),
            e.localPosition.dy.clamp(_r, math.max(_r, size.height - _r)),
          );
          _move(e.localPosition);
        },
        onPointerMove: (e) {
          if (e.pointer == _pointer) _move(e.localPosition);
        },
        onPointerUp: (e) {
          if (e.pointer == _pointer) _end();
        },
        onPointerCancel: (e) {
          if (e.pointer == _pointer) _end();
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: V.surface.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: V.border),
          ),
          child: Stack(
            children: [
              if (!active)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 16,
                  child: Text(
                    'Apoyá y arrastrá',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: V.dim),
                  ),
                ),
              Positioned(
                left: o.dx - _r,
                top: o.dy - _r,
                child: Container(
                  width: _r * 2,
                  height: _r * 2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: V.surface,
                    border: Border.all(color: active ? V.cyan : V.borderHi),
                  ),
                ),
              ),
              Positioned(
                left: o.dx + _knob.dx - 26,
                top: o.dy + _knob.dy - 26,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active ? V.cyan : V.borderHi,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Deslizar sobre la pantalla gira (Snake): un swipe = una tecla.
class _SwipeKeys extends StatefulWidget {
  const _SwipeKeys({
    required this.enabled,
    required this.onKey,
    required this.child,
  });
  final bool enabled;
  final void Function(int key) onKey;
  final Widget child;

  @override
  State<_SwipeKeys> createState() => _SwipeKeysState();
}

class _SwipeKeysState extends State<_SwipeKeys> {
  Offset _acc = Offset.zero;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => _acc = Offset.zero,
      onPanUpdate: (d) {
        _acc += d.delta;
        if (_acc.distance < 22) return;
        final k = _acc.dx.abs() > _acc.dy.abs()
            ? (_acc.dx > 0 ? 4 : 3)
            : (_acc.dy > 0 ? 2 : 1);
        HapticFeedback.selectionClick();
        widget.onKey(k);
        _acc = Offset.zero;
      },
      child: widget.child,
    );
  }
}

/// Carril vertical para la paleta de Pong: el dedo arrastra la perilla.
class _PaddleSlider extends StatefulWidget {
  const _PaddleSlider({required this.onKey, required this.onPress});
  final void Function(int) onKey, onPress;

  @override
  State<_PaddleSlider> createState() => _PaddleSliderState();
}

class _PaddleSliderState extends State<_PaddleSlider> {
  late final _hold = _KeyHold(widget.onKey, widget.onPress);
  int? _pointer;
  double? _y; // posición del dedo en el carril (0..alto)

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  void _move(double y, double h) {
    const knob = 32.0;
    final cy = y.clamp(knob, h - knob);
    final off = cy - h / 2;
    final dz = h * 0.06;
    _hold.set({if (off < -dz) 1, if (off > dz) 2});
    setState(() => _y = cy);
  }

  void _end() {
    _pointer = null;
    _hold.set({});
    setState(() => _y = null);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final h = c.maxHeight;
      final active = _y != null;
      final y = _y ?? h / 2;
      final held = active && (y - h / 2).abs() > h * 0.06;
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (_pointer != null) return;
          _pointer = e.pointer;
          HapticFeedback.lightImpact();
          _move(e.localPosition.dy, h);
        },
        onPointerMove: (e) {
          if (e.pointer == _pointer) _move(e.localPosition.dy, h);
        },
        onPointerUp: (e) {
          if (e.pointer == _pointer) _end();
        },
        onPointerCancel: (e) {
          if (e.pointer == _pointer) _end();
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: V.surface.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: active ? V.cyan : V.border),
          ),
          child: Stack(
            fit: StackFit.expand,
            alignment: Alignment.center,
            children: [
              Positioned(top: 14, child: _PixelArrow(_Dir.up)),
              Positioned(bottom: 14, child: _PixelArrow(_Dir.down)),
              Center(
                child: Container(
                  width: 6,
                  height: math.max(0, h - 88),
                  decoration: BoxDecoration(
                    color: V.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Center(
                child: Container(
                  width: 36,
                  height: 2,
                  color: V.dim.withValues(alpha: 0.5),
                ),
              ),
              Positioned(
                top: y - 32,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 120,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: held ? V.cyan : V.borderHi,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      active ? '' : 'ARRASTRÁ',
                      style: TextStyle(fontSize: 11, color: V.bg),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Botón que reacciona al tocar, sin esperar a soltar.
class _PadButton extends StatefulWidget {
  const _PadButton({
    this.label,
    this.size,
    required this.onDown,
    this.onPress,
    this.repeat = false,
    this.circle = false,
    this.primary = false,
  });

  final bool repeat, circle, primary;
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
        ? (_down ? V.cyan.withValues(alpha: 0.8) : V.cyan)
        : (_down ? V.border : V.surface);
    final border = widget.primary ? bg : (_down ? V.cyan : V.borderHi);
    final lip = widget.primary ? V.cyan.withValues(alpha: 0.35) : V.border;
    return Listener(
      onPointerDown: (_) => _press(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        transform: Matrix4.translationValues(0, _down ? 3 : 0, 0),
        width: widget.size,
        height: widget.size,
        alignment: Alignment.center,
        padding: EdgeInsets.all(widget.circle ? 12 : 0),
        decoration: BoxDecoration(
          color: bg,
          shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: widget.circle ? null : BorderRadius.circular(16),
          border: Border.all(color: border, width: _down ? 1.5 : 1),
          boxShadow: _down
              ? const []
              : [BoxShadow(color: lip, offset: const Offset(0, 3))],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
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
          color: _down ? V.cyan.withValues(alpha: 0.18) : V.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _down ? V.cyan : V.borderHi),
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
              Text(widget.hint, style: TextStyle(fontSize: 12, color: V.muted)),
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

void _paintTama(Canvas canvas, Size size, double t) {
  final g = _Grid(24, 16);
  g.fill(0, 13, 24, 3, 'g');
  final bob = t < 0.5 ? 0 : 1;
  g.fill(9, 3 + bob, 6, 3, 'b'); // cabeza
  g.fill(10, 2 + bob, 4, 1, 'h'); // halo
  g.fill(8, 6 + bob, 8, 5, 'b'); // cuerpo
  g.fill(5, 7 + bob, 3, 2, 'b'); // alas
  g.fill(16, 7 + bob, 3, 2, 'b');
  g.plot(10, 4 + bob, 'o');
  g.plot(13, 4 + bob, 'o');
  _pixels(canvas, size, g.rows, {
    'g': const Color(0xFF2A6A3C),
    'b': const Color(0xFFD98A2B),
    'h': V.text,
    'o': const Color(0xFF1A120C),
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
