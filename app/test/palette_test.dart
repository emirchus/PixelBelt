import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pixelbelt/util/palette.dart';

// Cuadro RGB565 big-endian con degradados y un cuadrado que se mueve con [t].
Uint8List _frame(int w, int h, int t) {
  final b = Uint8List(w * h * 2);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final inBox = (x - t * 4).abs() < 12 && (y - h ~/ 2).abs() < 12;
      final r = inBox ? 31 : (x * 31 ~/ w);
      final g = inBox ? 0 : (y * 63 ~/ h);
      final bl = inBox ? 0 : ((x + y) * 31 ~/ (w + h));
      final v = (r << 11) | (g << 5) | bl;
      b[(y * w + x) * 2] = v >> 8;
      b[(y * w + x) * 2 + 1] = v & 0xFF;
    }
  }
  return b;
}

// Error medio por canal (0..255) entre el original y lo que dibujaría la placa.
double _err(Uint8List orig, Paletted p, int frame) {
  var sum = 0, n = 0;
  final idx = p.frames[frame];
  for (var i = 0; i < idx.length; i++) {
    final a = (orig[2 * i] << 8) | orig[2 * i + 1];
    final c = (p.palette[2 * idx[i]] << 8) | p.palette[2 * idx[i] + 1];
    sum +=
        ((((a >> 11) - (c >> 11)).abs() << 3) +
                ((((a >> 5) & 63) - ((c >> 5) & 63)).abs() << 2) +
                (((a & 31) - (c & 31)).abs() << 3))
            .toInt();
    n += 3;
  }
  return sum / n;
}

void main() {
  test('imagen 320x170: tamaño y error', () {
    final f = _frame(320, 170, 5);
    final sw = Stopwatch()..start();
    final p = paletteize([f], 320, 170, dither: true);
    // ignore: avoid_print
    print('imagen: ${sw.elapsedMilliseconds} ms');
    expect(p.palette.length, 512);
    expect(p.frames.single.length, 320 * 170);
    expect(_err(f, p, 0), lessThan(8));
  });

  test('gif 40 cuadros 160x85: paleta compartida', () {
    final fs = [for (var t = 0; t < 40; t++) _frame(160, 85, t)];
    final sw = Stopwatch()..start();
    final p = paletteize(fs, 160, 85);
    // ignore: avoid_print
    print('gif: ${sw.elapsedMilliseconds} ms');
    expect(p.frames.length, 40);
    expect(p.frames.every((f) => f.length == 160 * 85), isTrue);
    final worst = [
      for (var i = 0; i < 40; i++) _err(fs[i], p, i),
    ].reduce(math.max);
    expect(worst, lessThan(10));
  });
}
