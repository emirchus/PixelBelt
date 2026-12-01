import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../theme.dart';

const _w = 320, _h = 170;

class _Processed {
  _Processed(this.preview, this.rgb565);
  final Uint8List preview; // PNG de lo que se verá en el display
  final Uint8List rgb565; // 320x170 RGB565 big-endian
}

/// Escala a 320x170 (cover = recorta, contain = bandas negras) y convierte.
Future<_Processed> _process(Uint8List bytes, bool cover) => Isolate.run(() {
  final src = img.decodeImage(bytes);
  if (src == null) throw const FormatException('Imagen inválida');
  img.Image out;
  if (cover) {
    final k = _w / src.width > _h / src.height
        ? _w / src.width
        : _h / src.height;
    final r = img.copyResize(
      src,
      width: (src.width * k).round().clamp(_w, 100000),
      height: (src.height * k).round().clamp(_h, 100000),
      interpolation: img.Interpolation.average,
    );
    out = img.copyCrop(
      r,
      x: (r.width - _w) ~/ 2,
      y: (r.height - _h) ~/ 2,
      width: _w,
      height: _h,
    );
  } else {
    final k = _w / src.width < _h / src.height
        ? _w / src.width
        : _h / src.height;
    final r = img.copyResize(
      src,
      width: (src.width * k).round().clamp(1, _w),
      height: (src.height * k).round().clamp(1, _h),
      interpolation: img.Interpolation.average,
    );
    out = img.Image(width: _w, height: _h, numChannels: 3);
    img.fill(out, color: img.ColorRgb8(0, 0, 0));
    img.compositeImage(
      out,
      r,
      dstX: (_w - r.width) ~/ 2,
      dstY: (_h - r.height) ~/ 2,
    );
  }
  final raw = Uint8List(_w * _h * 2);
  var i = 0;
  for (final p in out) {
    final v =
        ((p.r.toInt() & 0xF8) << 8) |
        ((p.g.toInt() & 0xFC) << 3) |
        (p.b.toInt() >> 3);
    raw[i++] = v >> 8;
    raw[i++] = v & 0xFF;
  }
  return _Processed(Uint8List.fromList(img.encodePng(out)), raw);
});

class ImageTab extends StatefulWidget {
  const ImageTab({super.key, required this.onSend, required this.canSend});
  final Future<bool> Function(Uint8List, void Function(double)) onSend;
  final bool canSend;

  @override
  State<ImageTab> createState() => _ImageTabState();
}

class _ImageTabState extends State<ImageTab> {
  Uint8List? _source;
  _Processed? _proc;
  bool _cover = true;
  bool _busy = false;
  double? _progress;

  Future<void> _pick() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (f == null) return;
    _source = await f.readAsBytes();
    await _reprocess();
  }

  Future<void> _reprocess() async {
    final s = _source;
    if (s == null) return;
    setState(() => _busy = true);
    try {
      final p = await _process(s, _cover);
      if (mounted) setState(() => _proc = p);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo leer la imagen')),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _send() async {
    final p = _proc;
    if (p == null) return;
    setState(() => _progress = 0);
    final ok = await widget.onSend(
      p.rgb565,
      (v) => mounted ? setState(() => _progress = v) : null,
    );
    if (!mounted) return;
    setState(() => _progress = null);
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
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: card(hi: true),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: AspectRatio(
                    aspectRatio: _w / _h,
                    child: _proc == null
                        ? const ColoredBox(
                            color: V.bg,
                            child: Center(
                              child: Text(
                                'Sin imagen',
                                style: TextStyle(color: V.dim),
                              ),
                            ),
                          )
                        : Image.memory(
                            _proc!.preview,
                            fit: BoxFit.fill,
                            gaplessPlayback: true,
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              OutlineBtn(
                label: _source == null ? 'Elegir imagen' : 'Cambiar imagen',
                onTap: _busy || sending ? null : _pick,
              ),
              const SizedBox(height: 20),
              const Text('Ajuste', style: label),
              const SizedBox(height: 8),
              Row(
                children: [
                  Seg('Cubrir', _cover, () {
                    setState(() => _cover = true);
                    _reprocess();
                  }),
                  const SizedBox(width: 8),
                  Seg('Ajustar', !_cover, () {
                    setState(() => _cover = false);
                    _reprocess();
                  }),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _cover
                    ? 'Llena toda la pantalla y recorta lo que sobra.'
                    : 'Muestra la imagen entera con bandas negras.',
                style: const TextStyle(color: V.dim, fontSize: 12),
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
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton(
              onPressed: widget.canSend && _proc != null && !sending && !_busy
                  ? _send
                  : null,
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

class OutlineBtn extends StatelessWidget {
  const OutlineBtn({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 44,
    child: OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: V.text,
        side: const BorderSide(color: V.borderHi),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      child: Text(label),
    ),
  );
}

class Seg extends StatelessWidget {
  const Seg(this.text, this.on, this.onTap, {super.key});
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: on ? V.text : V.border),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, color: on ? V.text : V.muted),
      ),
    ),
  );
}
