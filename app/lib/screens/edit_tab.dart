import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../theme.dart';
import '../widgets/color_picker.dart';
import 'image_tab.dart' show OutlineBtn;

const _w = 320.0, _h = 170.0;

/// Lienzo del display. Cada capa se mueve, escala y rota en el teléfono;
/// al enviar se aplana a un RGB565 de 320×170, el mismo formato que Imagen.
class EditTab extends StatefulWidget {
  const EditTab({super.key, required this.onSend, required this.canSend});

  final Future<bool> Function(Uint8List, void Function(double)) onSend;
  final bool canSend;

  @override
  State<EditTab> createState() => _EditTabState();
}

class _EditTabState extends State<EditTab> {
  final _canvasKey = GlobalKey();
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  final _layers = <_Layer>[];
  int _seq = 0;
  int _rev = 0;
  int? _selected;
  Color _bg = const Color(0xFF000000);
  double? _progress;
  bool _picking = false;
  _Gesture? _drag;
  double _moved = 0;

  @override
  void dispose() {
    for (final l in _layers) {
      if (l is _ImageLayer) l.image.dispose();
    }
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  _Layer? get _selectedLayer {
    for (final l in _layers) {
      if (l.id == _selected) return l;
    }
    return null;
  }

  void _touch() => _rev++;

  void _select(int? id) {
    if (_selected == id) return;
    setState(() => _selected = id);
    HapticFeedback.selectionClick();
    final l = _selectedLayer;
    if (l is _TextLayer && _text.text != l.text) {
      _text.value = TextEditingValue(
        text: l.text,
        selection: TextSelection.collapsed(offset: l.text.length),
      );
    }
  }

  Offset? _toCanvas(Offset local) {
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.width == 0) return null;
    final s = box.size;
    return Offset(local.dx / s.width * _w, local.dy / s.height * _h);
  }

  _Layer? _hit(Offset p) {
    for (final l in _layers.reversed) {
      if (l.contains(p)) return l;
    }
    return null;
  }

  void _onScaleStart(ScaleStartDetails d) {
    final p = _toCanvas(d.localFocalPoint);
    if (p == null) return;
    final hit = _hit(p) ?? (d.pointerCount >= 2 ? _selectedLayer : null);
    if (hit != null) _select(hit.id);
    _drag = _Gesture(layer: hit, last: p, pointers: d.pointerCount);
    _moved = 0;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    final g = _drag;
    if (g == null) return;
    final p = _toCanvas(d.localFocalPoint);
    if (p == null) return;
    if (d.pointerCount != g.pointers) {
      g.pointers = d.pointerCount;
      g.last = p;
      g.prevScale = d.scale;
      g.prevRot = d.rotation;
      return;
    }
    _moved += (p - g.last).distance;
    final layer = g.layer;
    final delta = p - g.last;
    g.last = p;
    if (layer == null) return;
    setState(() {
      layer.x += delta.dx;
      layer.y += delta.dy;
      if (d.pointerCount >= 2 && g.prevScale > 0) {
        layer.scale = (layer.scale * (d.scale / g.prevScale)).clamp(0.2, 6.0);
        layer.rotation += d.rotation - g.prevRot;
      }
      g.prevScale = d.scale;
      g.prevRot = d.rotation;
      _touch();
    });
  }

  void _onScaleEnd(ScaleEndDetails d) {
    final g = _drag;
    _drag = null;
    if (g != null && g.layer == null && _moved < 8) _select(null);
  }

  Future<void> _addImage() async {
    if (_picking || _progress != null) return;
    _picking = true;
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      final image = await _decode(await file.readAsBytes());
      if (!mounted) {
        image.dispose();
        return;
      }
      final k = math.min(220 / image.width, 140 / image.height);
      final layer = _ImageLayer(
        ++_seq,
        image,
        image.width * k,
        image.height * k,
      );
      setState(() {
        _layers.add(layer);
        _selected = layer.id;
        _touch();
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo leer la imagen')),
        );
      }
    } finally {
      _picking = false;
    }
  }

  void _addText() {
    final layer = _TextLayer(++_seq, 'Texto', V.text, 32);
    _layoutText(layer);
    setState(() {
      _layers.add(layer);
      _selected = layer.id;
      _touch();
    });
    if (_text.text != layer.text) _text.text = layer.text;
  }

  void _onText(String value) {
    final l = _selectedLayer;
    if (l is! _TextLayer || l.text == value) return;
    l.text = value;
    _layoutText(l);
    setState(_touch);
  }

  void _raise() => _move(1);
  void _lower() => _move(-1);

  void _move(int dir) {
    final i = _layers.indexWhere((l) => l.id == _selected);
    final j = i + dir;
    if (i < 0 || j < 0 || j >= _layers.length) return;
    setState(() {
      final l = _layers.removeAt(i);
      _layers.insert(j, l);
      _touch();
    });
  }

  void _delete() {
    final l = _selectedLayer;
    if (l == null) return;
    if (l is _ImageLayer) l.image.dispose();
    setState(() {
      _layers.remove(l);
      _selected = null;
      _touch();
    });
  }

  void _clear() {
    for (final l in _layers) {
      if (l is _ImageLayer) l.image.dispose();
    }
    setState(() {
      _layers.clear();
      _selected = null;
      _touch();
    });
  }

  Future<void> _send() async {
    setState(() => _progress = 0);
    final Uint8List data;
    try {
      data = await _raster();
    } catch (_) {
      if (!mounted) return;
      setState(() => _progress = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo armar la imagen')),
      );
      return;
    }
    if (!mounted) return;
    final ok = await widget.onSend(data, (v) {
      if (mounted) setState(() => _progress = v);
    });
    if (!mounted) return;
    setState(() => _progress = null);
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No se pudo enviar')));
    }
  }

  Future<Uint8List> _raster() async {
    final recorder = ui.PictureRecorder();
    _paintScene(Canvas(recorder), chrome: false);
    final picture = recorder.endRecording();
    final image = await picture.toImage(320, 170);
    picture.dispose();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (bytes == null) throw StateError('sin pixeles');
    return _rgb565(bytes.buffer.asUint8List());
  }

  void _paintScene(Canvas canvas, {required bool chrome}) {
    canvas.drawRect(const Rect.fromLTWH(0, 0, _w, _h), Paint()..color = _bg);
    for (final l in _layers) {
      _paintLayer(canvas, l);
    }
    if (!chrome) return;
    final sel = _selectedLayer;
    if (sel != null) _paintFrame(canvas, sel);
  }

  Widget _canvas(bool sending) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: card(hi: true),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: AspectRatio(
          aspectRatio: _w / _h,
          child: Stack(
            alignment: Alignment.center,
            children: [
              GestureDetector(
                key: _canvasKey,
                behavior: HitTestBehavior.opaque,
                onScaleStart: sending ? null : _onScaleStart,
                onScaleUpdate: sending ? null : _onScaleUpdate,
                onScaleEnd: sending ? null : _onScaleEnd,
                child: CustomPaint(
                  painter: _ScenePainter(
                    draw: (canvas) => _paintScene(canvas, chrome: true),
                    rev: _rev,
                    selected: _selected,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
              if (_layers.isEmpty)
                const IgnorePointer(
                  child: Text(
                    'Vacío',
                    style: TextStyle(color: V.dim, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sending = _progress != null;
    final selected = _selectedLayer;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: selected is _TextLayer ? 68 : 0),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                child: _canvas(sending),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  _layers.isEmpty
                      ? 'Sumá imágenes y textos. Se envía como una sola imagen.'
                      : 'Arrastrá para mover. Con dos dedos agrandás y rotás.',
                  style: const TextStyle(color: V.dim, fontSize: 12),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  children: [
                    if (_layers.isNotEmpty)
                      SizedBox(
                        height: 34,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final l in _layers.reversed)
                              _LayerChip(
                                label: l is _TextLayer
                                    ? (l.text.trim().isEmpty
                                          ? 'Texto'
                                          : l.text.trim())
                                    : 'Imagen',
                                selected: l.id == _selected,
                                onTap: () => _select(l.id),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlineBtn(
                            label: 'Imagen',
                            onTap: sending ? null : _addImage,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlineBtn(
                            label: 'Texto',
                            onTap: sending ? null : _addText,
                          ),
                        ),
                      ],
                    ),
                    if (_layers.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: sending ? null : _clear,
                          child: const Text('Limpiar'),
                        ),
                      ),
                    ],
                    if (selected != null) ...[
                      const SizedBox(height: 8),
                      const Text('Capa', style: label),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (selected is _ImageLayer)
                            _Tool(
                              icon: Icons.flip,
                              tip: 'Espejo',
                              onTap: sending
                                  ? null
                                  : () => setState(() {
                                      selected.flipX = !selected.flipX;
                                      _touch();
                                    }),
                            ),
                          _Tool(
                            icon: Icons.rotate_right,
                            tip: 'Girar 90°',
                            onTap: sending
                                ? null
                                : () => setState(() {
                                    selected.rotation += math.pi / 2;
                                    _touch();
                                  }),
                          ),
                          _Tool(
                            icon: Icons.flip_to_front,
                            tip: 'Traer adelante',
                            onTap: sending ? null : _raise,
                          ),
                          _Tool(
                            icon: Icons.flip_to_back,
                            tip: 'Enviar atrás',
                            onTap: sending ? null : _lower,
                          ),
                          const Spacer(),
                          _Tool(
                            icon: Icons.delete_outline,
                            tip: 'Borrar',
                            onTap: sending ? null : _delete,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Escala  ${selected.scale.toStringAsFixed(1)}×',
                        style: label,
                      ),
                      Slider(
                        value: selected.scale.clamp(0.2, 6.0),
                        min: 0.2,
                        max: 6,
                        onChanged: sending
                            ? null
                            : (v) => setState(() {
                                selected.scale = v;
                                _touch();
                              }),
                      ),
                      Text(
                        'Rotación  ${_normDeg(selected.rotation).round()}°',
                        style: label,
                      ),
                      Slider(
                        value: _normDeg(selected.rotation),
                        min: -180,
                        max: 180,
                        onChanged: sending
                            ? null
                            : (v) => setState(() {
                                selected.rotation = v * math.pi / 180;
                                _touch();
                              }),
                      ),
                      if (selected is _TextLayer) ...[
                        Text(
                          'Tamaño  ${selected.fontSize.round()}',
                          style: label,
                        ),
                        Slider(
                          value: selected.fontSize.clamp(12, 80),
                          min: 12,
                          max: 80,
                          onChanged: sending
                              ? null
                              : (v) => setState(() {
                                  selected.fontSize = v;
                                  _layoutText(selected);
                                  _touch();
                                }),
                        ),
                        const SizedBox(height: 4),
                        const Text('Color', style: label),
                        const SizedBox(height: 8),
                        ColorPickerField(
                          value: selected.color,
                          onChanged: (c) => setState(() {
                            selected.color = c;
                            _touch();
                          }),
                        ),
                      ],
                    ],
                    const SizedBox(height: 20),
                    const Text('Fondo', style: label),
                    const SizedBox(height: 8),
                    ColorPickerField(
                      value: _bg,
                      onChanged: (c) => setState(() {
                        _bg = c;
                        _touch();
                      }),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: FilledButton(
                    onPressed: widget.canSend && !sending ? _send : null,
                    child: Text(
                      !widget.canSend
                          ? 'Conectá la hebilla'
                          : (sending ? 'Enviando…' : 'Enviar al display'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (selected is _TextLayer)
          Positioned(
            left: 20,
            right: 20,
            bottom: inset,
            child: ColoredBox(
              color: V.bg,
              child: TextField(
                controller: _text,
                focusNode: _textFocus,
                enabled: !sending,
                maxLength: 60,
                maxLines: 1,
                onChanged: _onText,
              ),
            ),
          ),
      ],
    );
  }
}

class _Gesture {
  _Gesture({required this.layer, required this.last, required this.pointers});

  final _Layer? layer;
  Offset last;
  int pointers;
  double prevScale = 1;
  double prevRot = 0;
}

sealed class _Layer {
  _Layer(this.id);
  final int id;
  double x = _w / 2;
  double y = _h / 2;
  double scale = 1;
  double rotation = 0;
  double contentW = 40;
  double contentH = 40;

  bool contains(Offset p) {
    final dx = p.dx - x;
    final dy = p.dy - y;
    final c = math.cos(-rotation);
    final s = math.sin(-rotation);
    final lx = (dx * c - dy * s) / scale;
    final ly = (dx * s + dy * c) / scale;
    final pad = 8 / scale;
    return lx.abs() <= contentW / 2 + pad && ly.abs() <= contentH / 2 + pad;
  }
}

class _ImageLayer extends _Layer {
  _ImageLayer(super.id, this.image, double width, double height) {
    contentW = width;
    contentH = height;
  }

  final ui.Image image;
  bool flipX = false;
}

class _TextLayer extends _Layer {
  _TextLayer(super.id, this.text, this.color, this.fontSize);
  String text;
  Color color;
  double fontSize;
}

class _ScenePainter extends CustomPainter {
  _ScenePainter({
    required this.draw,
    required this.rev,
    required this.selected,
  });

  final void Function(Canvas canvas) draw;
  final int rev;
  final int? selected;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / _w);
    draw(canvas);
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.rev != rev || old.selected != selected;
}

void _paintLayer(Canvas canvas, _Layer l) {
  canvas.save();
  canvas.translate(l.x, l.y);
  canvas.rotate(l.rotation);
  if (l is _ImageLayer) {
    canvas.scale(l.scale * (l.flipX ? -1 : 1), l.scale);
    canvas.drawImageRect(
      l.image,
      Rect.fromLTWH(0, 0, l.image.width.toDouble(), l.image.height.toDouble()),
      Rect.fromCenter(
        center: Offset.zero,
        width: l.contentW,
        height: l.contentH,
      ),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..isAntiAlias = true,
    );
  } else if (l is _TextLayer) {
    canvas.scale(l.scale);
    final tp = _textPainter(l);
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    tp.dispose();
  }
  canvas.restore();
}

void _paintFrame(Canvas canvas, _Layer l) {
  canvas.save();
  canvas.translate(l.x, l.y);
  canvas.rotate(l.rotation);
  final rect = Rect.fromCenter(
    center: Offset.zero,
    width: l.contentW * l.scale,
    height: l.contentH * l.scale,
  ).inflate(3);
  canvas.drawRect(
    rect,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = V.cyan,
  );
  canvas.restore();
}

void _layoutText(_TextLayer l) {
  final tp = _textPainter(l);
  l.contentW = math.max(tp.width, 8);
  l.contentH = math.max(tp.height, 8);
  tp.dispose();
}

TextPainter _textPainter(_TextLayer l) {
  return TextPainter(
    text: TextSpan(
      text: l.text.isEmpty ? ' ' : l.text,
      style: TextStyle(
        color: l.color,
        fontFamily: 'Silkscreen',
        fontWeight: FontWeight.w700,
        fontSize: l.fontSize,
        height: 1.15,
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
  )..layout(maxWidth: 300);
}

Future<ui.Image> _decode(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  final wide = descriptor.width >= descriptor.height;
  final shrink = descriptor.width > 1280 || descriptor.height > 1280;
  final codec = await descriptor.instantiateCodec(
    targetWidth: shrink && wide ? 1280 : null,
    targetHeight: shrink && !wide ? 1280 : null,
  );
  final frame = await codec.getNextFrame();
  codec.dispose();
  descriptor.dispose();
  buffer.dispose();
  return frame.image;
}

Uint8List _rgb565(Uint8List rgba) {
  final raw = Uint8List(320 * 170 * 2);
  var o = 0;
  for (var i = 0; i < rgba.length; i += 4) {
    final v =
        ((rgba[i] & 0xF8) << 8) |
        ((rgba[i + 1] & 0xFC) << 3) |
        (rgba[i + 2] >> 3);
    raw[o++] = v >> 8;
    raw[o++] = v & 0xFF;
  }
  return raw;
}

double _normDeg(double rad) {
  var d = rad * 180 / math.pi;
  d %= 360;
  if (d > 180) d -= 360;
  if (d <= -180) d += 360;
  return d.clamp(-180.0, 180.0);
}

class _LayerChip extends StatelessWidget {
  const _LayerChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: selected ? V.cyan : V.border),
            color: selected ? const Color(0x243AD4FF) : Colors.transparent,
          ),
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: selected ? V.text : V.muted),
          ),
        ),
      ),
    );
  }
}

class _Tool extends StatelessWidget {
  const _Tool({required this.icon, required this.tip, required this.onTap});

  final IconData icon;
  final String tip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: IconButton(
        tooltip: tip,
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        color: V.text,
        disabledColor: V.dim,
        style: IconButton.styleFrom(
          backgroundColor: V.bg,
          side: const BorderSide(color: V.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          minimumSize: const Size(40, 40),
          fixedSize: const Size(40, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }
}
