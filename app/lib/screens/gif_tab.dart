import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../theme.dart';
import 'image_tab.dart' show OutlineBtn, Seg;

// Los cuadros viajan a 160x85 y el firmware los dibuja al doble (320x170).
const _w = 160, _h = 85, _maxFrames = 60;

class _Gif {
  _Gif(this.previews, this.raws, this.delays);
  final List<Uint8List> previews; // PNG 160x85 por cuadro
  final List<Uint8List> raws; // RGB565 big-endian por cuadro
  final List<int> delays; // ms
}

img.Image _fit(img.Image src, bool cover) {
  final kw = _w / src.width, kh = _h / src.height;
  if (cover) {
    final k = kw > kh ? kw : kh;
    final r = img.copyResize(
      src,
      width: (src.width * k).round().clamp(_w, 100000),
      height: (src.height * k).round().clamp(_h, 100000),
      interpolation: img.Interpolation.average,
    );
    return img.copyCrop(
      r,
      x: (r.width - _w) ~/ 2,
      y: (r.height - _h) ~/ 2,
      width: _w,
      height: _h,
    );
  }
  final k = kw < kh ? kw : kh;
  final r = img.copyResize(
    src,
    width: (src.width * k).round().clamp(1, _w),
    height: (src.height * k).round().clamp(1, _h),
    interpolation: img.Interpolation.average,
  );
  final out = img.Image(width: _w, height: _h, numChannels: 3);
  img.fill(out, color: img.ColorRgb8(0, 0, 0));
  img.compositeImage(
    out,
    r,
    dstX: (_w - r.width) ~/ 2,
    dstY: (_h - r.height) ~/ 2,
  );
  return out;
}

Uint8List _rgb565(img.Image im) {
  final raw = Uint8List(_w * _h * 2);
  var i = 0;
  for (final p in im) {
    final v =
        ((p.r.toInt() & 0xF8) << 8) |
        ((p.g.toInt() & 0xFC) << 3) |
        (p.b.toInt() >> 3);
    raw[i++] = v >> 8; // big-endian: byte alto primero
    raw[i++] = v & 0xFF;
  }
  return raw;
}

Future<_Gif> _process(Uint8List bytes, bool cover) => Isolate.run(() {
  final gif = img.decodeGif(bytes);
  if (gif == null) throw const FormatException('No es un GIF válido');
  final frames = gif.frames;
  // Si hay más de _maxFrames, nos quedamos con uno cada `step` y
  // sumamos la duración de los salteados para conservar la velocidad.
  final step = (frames.length / _maxFrames).ceil().clamp(1, 1000);
  final previews = <Uint8List>[], raws = <Uint8List>[], delays = <int>[];
  for (var i = 0; i < frames.length; i += step) {
    var ms = 0;
    for (var j = i; j < i + step && j < frames.length; j++) {
      ms += frames[j].frameDuration;
    }
    final im = _fit(frames[i], cover);
    previews.add(Uint8List.fromList(img.encodePng(im)));
    raws.add(_rgb565(im));
    delays.add(ms.clamp(40, 2000));
  }
  return _Gif(previews, raws, delays);
});

class GifTab extends StatefulWidget {
  const GifTab({
    super.key,
    required this.onSend,
    required this.canSend,
    required this.lastError,
  });
  final Future<bool> Function(List<Uint8List>, List<int>, void Function(double))
  onSend;
  final bool canSend;
  final String? Function() lastError;

  @override
  State<GifTab> createState() => _GifTabState();
}

class _GifTabState extends State<GifTab> {
  Uint8List? _source;
  _Gif? _gif;
  bool _cover = true;
  bool _busy = false;
  double? _progress;
  int _frame = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _play() {
    _timer?.cancel();
    final g = _gif;
    if (g == null) return;
    _frame = 0;
    void tick() {
      _timer = Timer(Duration(milliseconds: g.delays[_frame]), () {
        if (!mounted) return;
        setState(() => _frame = (_frame + 1) % g.previews.length);
        tick();
      });
    }

    tick();
  }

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
      final g = await _process(s, _cover);
      if (mounted) {
        setState(() => _gif = g);
        _play();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('No se pudo leer el GIF')));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _send() async {
    final g = _gif;
    if (g == null) return;
    setState(() => _progress = 0);
    final ok = await widget.onSend(
      g.raws,
      g.delays,
      (v) => mounted ? setState(() => _progress = v) : null,
    );
    if (!mounted) return;
    setState(() => _progress = null);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo enviar: ${widget.lastError() ?? '?'}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _gif;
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
                    aspectRatio: 320 / 170,
                    child: g == null
                        ? const ColoredBox(
                            color: V.bg,
                            child: Center(
                              child: Text(
                                'Sin GIF',
                                style: TextStyle(color: V.dim),
                              ),
                            ),
                          )
                        : Image.memory(
                            g.previews[_frame % g.previews.length],
                            fit: BoxFit.fill,
                            filterQuality: FilterQuality.none,
                            gaplessPlayback: true,
                          ),
                  ),
                ),
              ),
              if (g != null) ...[
                const SizedBox(height: 10),
                Text(
                  '${g.previews.length} cuadros · '
                  '${(g.raws.length * _w * _h * 2 / 1024).round()} KB',
                  style: const TextStyle(color: V.dim, fontSize: 12),
                ),
              ],
              const SizedBox(height: 20),
              OutlineBtn(
                label: _source == null ? 'Elegir GIF' : 'Cambiar GIF',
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
              const Text(
                'Se guarda en la hebilla a media resolución (160×85) y se ve al doble.',
                style: TextStyle(color: V.dim, fontSize: 12),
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
              onPressed: widget.canSend && g != null && !sending && !_busy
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
                    : (sending ? 'Enviando…' : 'Enviar a la hebilla'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
