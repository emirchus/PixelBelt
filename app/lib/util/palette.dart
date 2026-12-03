import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Cuadros reducidos a una paleta de 256 colores compartida.
class Paletted {
  Paletted(this.palette, this.frames);

  /// 256 colores RGB565 big-endian (512 bytes).
  final Uint8List palette;

  /// Un índice de paleta por pixel, un Uint8List por cuadro.
  final List<Uint8List> frames;
}

/// Reduce cuadros RGB565 big-endian de [w]×[h] a 256 colores. Todos comparten
/// la paleta, así un GIF no parpadea entre cuadros. [dither] suaviza degradados
/// (fotos) pero mete ruido distinto en cada cuadro: no usarlo en animaciones.
/// Es pesado: llamarlo desde un isolate.
Paletted paletteize(
  List<Uint8List> frames,
  int w,
  int h, {
  bool dither = false,
}) {
  final px = w * h;
  final rgb = Uint8List(px * frames.length * 3);
  var o = 0;
  for (final f in frames) {
    for (var i = 0; i < px * 2; i += 2) {
      final v = (f[i] << 8) | f[i + 1];
      final r = (v >> 11) & 31, g = (v >> 5) & 63, b = v & 31;
      rgb[o++] = (r << 3) | (r >> 2);
      rgb[o++] = (g << 2) | (g >> 4);
      rgb[o++] = (b << 3) | (b >> 2);
    }
  }
  // Los cuadros apilados en una sola imagen: un solo cuantizado, una paleta.
  final stacked = img.Image.fromBytes(
    width: w,
    height: h * frames.length,
    bytes: rgb.buffer,
    numChannels: 3,
  );
  final q = img.quantize(
    stacked,
    numberOfColors: 256,
    dither: dither ? img.DitherKernel.floydSteinberg : img.DitherKernel.none,
  );

  final pal = Uint8List(512);
  final colors = q.palette!;
  for (var i = 0; i < colors.numColors && i < 256; i++) {
    final v =
        ((colors.getRed(i).toInt() & 0xF8) << 8) |
        ((colors.getGreen(i).toInt() & 0xFC) << 3) |
        (colors.getBlue(i).toInt() >> 3);
    pal[2 * i] = v >> 8;
    pal[2 * i + 1] = v & 0xFF;
  }
  final out = [for (var n = 0; n < frames.length; n++) Uint8List(px)];
  var n = 0, i = 0;
  for (final p in q) {
    out[n][i] = p.index.toInt();
    if (++i == px) {
      i = 0;
      n++;
    }
  }
  return Paletted(pal, out);
}
