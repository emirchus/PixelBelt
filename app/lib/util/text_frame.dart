import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

const frameW = 320.0, frameH = 170.0;

/// Solo ASCII → el firmware dibuja el texto con su fuente bitmap (instantáneo).
/// Con emojis/acentos raros se renderiza en la app y se envía como imagen.
bool isAscii(String s) => s.codeUnits.every((c) => c < 128);

/// Dibuja el texto centrado en un lienzo de 320x170 (coordenadas del display).
/// Si no entra, achica la letra hasta que entre.
void paintTextFrame(
  Canvas canvas, {
  required String text,
  required Color fg,
  required Color bg,
  required int size,
}) {
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, frameW, frameH),
    Paint()..color = bg,
  );
  if (text.trim().isEmpty) return;
  const pad = 8.0;
  // Mismo criterio que el preview: Silkscreen Bold avanza 0.875 em.
  var fontSize = size * 6 / 0.875;
  late TextPainter tp;
  while (true) {
    tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: fg,
          fontSize: fontSize,
          height: 1.2,
          fontFamily: 'Silkscreen',
          fontWeight: FontWeight.w700,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: frameW - 2 * pad);
    if (tp.height <= frameH - 2 * pad || fontSize <= 8) break;
    fontSize *= 0.92;
  }
  tp.paint(canvas, Offset((frameW - tp.width) / 2, (frameH - tp.height) / 2));
}

/// Renderiza el texto y lo convierte a RGB565 big-endian (108 800 bytes).
Future<Uint8List> renderTextRgb565({
  required String text,
  required Color fg,
  required Color bg,
  required int size,
}) async {
  final rec = ui.PictureRecorder();
  paintTextFrame(Canvas(rec), text: text, fg: fg, bg: bg, size: size);
  final image = await rec.endRecording().toImage(
    frameW.toInt(),
    frameH.toInt(),
  );
  final bd = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final out = Uint8List(frameW.toInt() * frameH.toInt() * 2);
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
