import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';

/// Juegos: el juego corre en la hebilla, acá solo se manda el control.
class GamesTab extends StatefulWidget {
  const GamesTab({super.key, required this.ble});
  final HebillaBle ble;

  @override
  State<GamesTab> createState() => _GamesTabState();
}

class _GamesTabState extends State<GamesTab> {
  String? _playing;

  HebillaBle get ble => widget.ble;

  @override
  void dispose() {
    // Al salir de la pestaña, la hebilla vuelve a lo que mostraba antes.
    if (_playing != null && ble.connected) ble.stopGame();
    super.dispose();
  }

  Future<void> _play(String game) async {
    final ok = await ble.startGame(game);
    if (!mounted) return;
    if (ok) {
      setState(() => _playing = game);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No se pudo iniciar')));
    }
  }

  Future<void> _exit() async {
    await ble.stopGame();
    if (mounted) setState(() => _playing = null);
  }

  @override
  Widget build(BuildContext context) =>
      _playing == null ? _menu() : _controller();

  Widget _menu() => ListView(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
    children: [
      _GameCard(
        title: 'Snake',
        subtitle:
            'Comé los puntos rojos y crecé. Los bordes dan la vuelta; si te mordés, perdés.',
        enabled: ble.connected,
        onPlay: () => _play('snake'),
      ),
      const SizedBox(height: 12),
      _GameCard(
        title: 'Flappy',
        subtitle:
            'Tocá ALETEAR para volar y pasá entre los caños sin chocar. Un punto por caño.',
        enabled: ble.connected,
        onPlay: () => _play('flappy'),
      ),
      const SizedBox(height: 12),
      _GameCard(
        title: 'Dino',
        subtitle:
            'El dino de Chrome: tocá SALTAR para esquivar los cactus. Cada vez va más rápido.',
        enabled: ble.connected,
        onPlay: () => _play('dino'),
      ),
      const SizedBox(height: 12),
      _GameCard(
        title: 'Pong',
        subtitle:
            'Vos a la izquierda contra la máquina. Mantené ↑/↓ para mover la paleta. Gana el primero en llegar a 7.',
        enabled: ble.connected,
        onPlay: () => _play('pong'),
      ),
    ],
  );

  Widget _controller() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
    child: Column(
      children: [
        Row(
          children: [
            Text(
              switch (_playing) {
                'pong' => 'Pong',
                'dino' => 'Dino',
                'flappy' => 'Flappy',
                _ => 'Snake',
              },
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            OutlinedButton(
              onPressed: _exit,
              style: OutlinedButton.styleFrom(
                foregroundColor: V.text,
                side: const BorderSide(color: V.borderHi),
                textStyle: const TextStyle(
                  fontFamily: 'Silkscreen',
                  fontWeight: FontWeight.w700,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: const Text('Salir'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 18),
          decoration: card(hi: true),
          child: Column(
            children: [
              Text(
                _playing == 'pong' ? 'Vos – Máquina' : 'Puntos',
                style: label,
              ),
              ValueListenableBuilder<String>(
                valueListenable: ble.score,
                builder: (_, v, _) => Text(
                  v,
                  style: const TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1,
                  ),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: ble.gameOver,
                builder: (_, over, _) => Text(
                  over
                      ? (_playing == 'dino'
                            ? 'Game over · tocá SALTAR'
                            : _playing == 'flappy'
                            ? 'Game over · tocá ALETEAR'
                            : 'Game over · tocá A para reiniciar')
                      : 'Jugando',
                  style: TextStyle(fontSize: 12, color: over ? V.red : V.green),
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (_playing == 'dino' || _playing == 'flappy')
              Expanded(
                child: _JumpPad(
                  label: _playing == 'dino' ? 'SALTAR' : 'ALETEAR',
                  onDown: () => ble.sendKey(5),
                ),
              )
            else ...[
              _DPad(onKey: ble.sendKey, onlyVertical: _playing == 'pong'),
              _PadButton(label: 'A', size: 88, onDown: () => ble.sendKey(5)),
            ],
          ],
        ),
      ],
    ),
  );
}

class _GameCard extends StatelessWidget {
  const _GameCard({
    required this.title,
    required this.subtitle,
    required this.enabled,
    this.onPlay,
  });
  final String title, subtitle;
  final bool enabled;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: card(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: onPlay == null ? V.dim : V.text,
          ),
        ),
        const SizedBox(height: 6),
        Text(subtitle, style: const TextStyle(color: V.muted, fontSize: 13)),
        if (onPlay != null) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 40,
            child: FilledButton(
              onPressed: enabled ? onPlay : null,
              style: FilledButton.styleFrom(
                backgroundColor: V.text,
                foregroundColor: V.bg,
                disabledBackgroundColor: V.border,
                disabledForegroundColor: V.dim,
                textStyle: const TextStyle(
                  fontFamily: 'Silkscreen',
                  fontWeight: FontWeight.w700,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(enabled ? 'Jugar' : 'Conectá la hebilla'),
            ),
          ),
        ],
      ],
    ),
  );
}

class _DPad extends StatelessWidget {
  const _DPad({required this.onKey, this.onlyVertical = false});
  final void Function(int) onKey;
  final bool onlyVertical;

  @override
  Widget build(BuildContext context) {
    const s = 64.0, g = 6.0;
    Widget b(_Dir dir, int k) => _PadButton(
      arrow: dir,
      size: s,
      onDown: () => onKey(k),
      repeat: true,
    );
    return SizedBox(
      width: s * 3 + g * 2,
      height: s * 3 + g * 2,
      child: Stack(
        children: [
          Positioned(left: s + g, top: 0, child: b(_Dir.up, 1)),
          Positioned(left: s + g, top: (s + g) * 2, child: b(_Dir.down, 2)),
          if (!onlyVertical)
            Positioned(left: 0, top: s + g, child: b(_Dir.left, 3)),
          if (!onlyVertical)
            Positioned(left: (s + g) * 2, top: s + g, child: b(_Dir.right, 4)),
        ],
      ),
    );
  }
}

/// Botón que reacciona al instante al tocar (sin esperar a soltar).
class _PadButton extends StatefulWidget {
  const _PadButton({
    this.arrow,
    this.label,
    required this.size,
    required this.onDown,
    this.repeat = false,
  });
  final bool repeat;
  final _Dir? arrow;
  final String? label;
  final double size;
  final VoidCallback onDown;

  @override
  State<_PadButton> createState() => _PadButtonState();
}

class _PadButtonState extends State<_PadButton> {
  bool _down = false;
  Timer? _timer;

  void _press() {
    HapticFeedback.lightImpact();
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
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _press(),
    onPointerUp: (_) => _release(),
    onPointerCancel: (_) => _release(),
    child: Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: _down ? V.border : V.surface,
        shape: widget.label != null ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: widget.label != null ? null : BorderRadius.circular(12),
        border: Border.all(color: _down ? V.text : V.borderHi),
      ),
      alignment: Alignment.center,
      child: widget.arrow != null
          ? _PixelArrow(widget.arrow!)
          : Text(
              widget.label!,
              style: const TextStyle(
                fontFamily: 'Silkscreen',
                fontSize: 26,
                fontWeight: FontWeight.w700,
              ),
            ),
    ),
  );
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
      size: const Size(28, 28),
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

/// Zona grande para saltar (reacciona al tocar, sin esperar a soltar).
class _JumpPad extends StatefulWidget {
  const _JumpPad({required this.onDown, required this.label});
  final VoidCallback onDown;
  final String label;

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
    child: Container(
      height: 170,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _down ? V.border : V.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _down ? V.text : V.borderHi),
      ),
      child: Text(
        widget.label,
        style: const TextStyle(
          fontFamily: 'Silkscreen',
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: 2,
        ),
      ),
    ),
  );
}
