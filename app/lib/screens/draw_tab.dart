import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';
import '../widgets/color_picker.dart';
import 'image_tab.dart' show Seg;

// El lienzo vive en coordenadas del display (320x170).
const _w = 320.0, _h = 170.0;

const _colors = <Color>[
  Color(0xFFFFFFFF),
  Color(0xFFFF4D4D),
  Color(0xFFF5A623),
  Color(0xFFF7DC6F),
  Color(0xFF50E3C2),
  Color(0xFF0070F3),
  Color(0xFF7928CA),
  Color(0xFFFF0080),
];

class _Stroke {
  _Stroke(this.color, this.width) : points = [];
  final Color color; // negro = goma
  final double width;
  final List<Offset> points;
}

void _paintStrokes(Canvas canvas, List<_Stroke> strokes) {
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, _w, _h),
    Paint()..color = Colors.black,
  );
  for (final s in strokes) {
    final paint = Paint()
      ..color = s.color
      ..strokeWidth = s.width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (s.points.length == 1) {
      canvas.drawCircle(
        s.points.first,
        s.width / 2,
        paint..style = PaintingStyle.fill,
      );
    } else {
      final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
      for (final p in s.points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }
  }
}

class _Painter extends CustomPainter {
  _Painter(this.strokes, this.rev);
  final List<_Stroke> strokes;
  final int rev;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _w);
    _paintStrokes(canvas, strokes);
  }

  @override
  bool shouldRepaint(_Painter old) => old.rev != rev;
}

class DrawTab extends StatefulWidget {
  const DrawTab({
    super.key,
    required this.onSend,
    required this.canSend,
    required this.ble,
  });
  final Future<bool> Function(Uint8List, void Function(double)) onSend;
  final bool canSend;
  final HebillaBle ble;

  @override
  State<DrawTab> createState() => _DrawTabState();
}

class _DrawTabState extends State<DrawTab> {
  final _strokes = <_Stroke>[];
  int _rev = 0;
  Color _color = _colors[0];
  bool _eraser = false;
  double _width = 6;
  bool _drawing = false;
  double? _progress;

  // Modo en vivo: cada trazo se pinta en la hebilla mientras dibujás.
  bool _live = false;
  final _pending = <Offset>[];
  Color _pendingColor = Colors.black;
  double _pendingWidth = 1;
  DateTime _lastFlush = DateTime.fromMillisecondsSinceEpoch(0);

  int _c565(Color c) {
    final v = c.toARGB32();
    return (((v >> 16) & 0xF8) << 8) |
        (((v >> 8) & 0xFC) << 3) |
        ((v & 0xFF) >> 3);
  }

  void _flush({bool keepLast = true}) {
    if (_pending.isEmpty) return;
    widget.ble.drawStroke(
      _c565(_pendingColor),
      _pendingWidth.round(),
      List.of(_pending),
    );
    final last = _pending.last;
    _pending.clear();
    if (keepLast) _pending.add(last);
    _lastFlush = DateTime.now();
  }

  Future<void> _replay() async {
    await widget.ble.drawClear();
    for (final s in _strokes) {
      await widget.ble.drawStroke(_c565(s.color), s.width.round(), s.points);
    }
  }

  Future<void> _setLive(bool on) async {
    if (on) {
      final ok = await widget.ble.startGame('draw');
      if (!mounted || !ok) return;
      setState(() => _live = true);
      await _replay();
    } else {
      setState(() => _live = false);
      await widget.ble.stopGame();
    }
  }

  @override
  void dispose() {
    if (_live && widget.ble.connected) widget.ble.stopGame();
    super.dispose();
  }

  Offset _toCanvas(Offset p, Size size) =>
      Offset(p.dx * _w / size.width, p.dy * _h / size.height);

  void _down(PointerDownEvent e, Size size) {
    final s = _Stroke(
      _eraser ? Colors.black : _color,
      _eraser ? _width * 2 : _width,
    )..points.add(_toCanvas(e.localPosition, size));
    setState(() {
      _strokes.add(s);
      _drawing = true;
      _rev++;
    });
    if (_live) {
      _pending
        ..clear()
        ..add(s.points.first);
      _pendingColor = s.color;
      _pendingWidth = s.width;
      _flush(keepLast: true);
    }
  }

  void _move(PointerMoveEvent e, Size size) {
    if (_strokes.isEmpty) return;
    final pt = _toCanvas(e.localPosition, size);
    setState(() {
      _strokes.last.points.add(pt);
      _rev++;
    });
    if (_live) {
      _pending.add(pt);
      if (_pending.length >= 38 ||
          DateTime.now().difference(_lastFlush).inMilliseconds >= 33) {
        _flush();
      }
    }
  }

  void _up() {
    if (_live) {
      _flush(keepLast: false);
    }
    setState(() => _drawing = false);
  }

  /// Renderiza a 320x170 y convierte a RGB565 big-endian.
  Future<Uint8List> _export() async {
    final rec = ui.PictureRecorder();
    _paintStrokes(Canvas(rec), _strokes);
    final image = await rec.endRecording().toImage(_w.toInt(), _h.toInt());
    final bd = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final out = Uint8List(_w.toInt() * _h.toInt() * 2);
    var o = 0;
    for (var i = 0; i < bd.lengthInBytes; i += 4) {
      final v =
          ((bd.getUint8(i) & 0xF8) << 8) |
          ((bd.getUint8(i + 1) & 0xFC) << 3) |
          (bd.getUint8(i + 2) >> 3);
      out[o++] = v >> 8;
      out[o++] = v & 0xFF;
    }
    return out;
  }

  Future<void> _send() async {
    setState(() => _progress = 0);
    final data = await _export();
    final ok = await widget.onSend(
      data,
      (v) => mounted ? setState(() => _progress = v) : null,
    );
    if (!mounted) return;
    setState(() {
      _progress = null;
      if (ok) _live = false;
    });
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No se pudo enviar')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final sending = _progress != null;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            // Mientras dibujás, el scroll no debe robarse el gesto.
            physics: _drawing ? const NeverScrollableScrollPhysics() : null,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: card(hi: true),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: AspectRatio(
                      aspectRatio: _w / _h,
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final size = Size(c.maxWidth, c.maxHeight);
                          return Listener(
                            onPointerDown: (e) => _down(e, size),
                            onPointerMove: (e) => _move(e, size),
                            onPointerUp: (_) => _up(),
                            onPointerCancel: (_) => _up(),
                            child: CustomPaint(
                              size: size,
                              painter: _Painter(_strokes, _rev),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Text('En vivo', style: label),
                    const SizedBox(width: 8),
                    Text(
                      _live ? 'se dibuja en la hebilla' : 'solo en la app',
                      style: const TextStyle(color: V.dim, fontSize: 12),
                    ),
                    const Spacer(),
                    Switch(
                      value: _live,
                      onChanged: widget.canSend ? _setLive : null,
                      activeThumbColor: V.bg,
                      activeTrackColor: V.text,
                      inactiveThumbColor: V.muted,
                      inactiveTrackColor: V.bg,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Color', style: label),
                const SizedBox(height: 8),
                ColorPickerField(
                  value: _eraser ? null : _color,
                  presets: widePalette.where((c) => c != Colors.black).toList(),
                  onChanged: (c) => setState(() {
                    _color = c;
                    _eraser = false;
                  }),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Text('Pincel', style: label),
                    const Spacer(),
                    Text(
                      '${_width.round()} px',
                      style: const TextStyle(color: V.muted, fontSize: 12),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    activeTrackColor: V.text,
                    inactiveTrackColor: V.border,
                    thumbColor: V.text,
                    overlayColor: Colors.transparent,
                  ),
                  child: Slider(
                    min: 2,
                    max: 24,
                    value: _width,
                    onChanged: (v) => setState(() => _width = v),
                  ),
                ),
                Row(
                  children: [
                    Seg(
                      'Pincel',
                      !_eraser,
                      () => setState(() => _eraser = false),
                    ),
                    const SizedBox(width: 8),
                    Seg('Goma', _eraser, () => setState(() => _eraser = true)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlineSmall(
                        label: 'Deshacer',
                        onTap: _strokes.isEmpty
                            ? null
                            : () {
                                setState(() {
                                  _strokes.removeLast();
                                  _rev++;
                                });
                                if (_live) _replay();
                              },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlineSmall(
                        label: 'Borrar',
                        onTap: _strokes.isEmpty
                            ? null
                            : () {
                                setState(() {
                                  _strokes.clear();
                                  _rev++;
                                });
                                if (_live) _replay();
                              },
                      ),
                    ),
                  ],
                ),
                if (sending) ...[
                  const SizedBox(height: 20),
                  LinearProgressIndicator(
                    value: _progress,
                    minHeight: 2,
                    color: V.text,
                    backgroundColor: V.border,
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton(
              onPressed: widget.canSend && !sending ? _send : null,
              style: FilledButton.styleFrom(
                backgroundColor: V.text,
                foregroundColor: V.bg,
                disabledBackgroundColor: V.border,
                disabledForegroundColor: V.dim,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(
                !widget.canSend
                    ? 'Conectá la hebilla'
                    : (sending ? 'Enviando…' : 'Enviar al display'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class OutlineSmall extends StatelessWidget {
  const OutlineSmall({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 34,
    width: double.infinity,
    child: OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: V.text,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        side: const BorderSide(color: V.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      child: Text(label, style: const TextStyle(fontSize: 13)),
    ),
  );
}
