import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'text_frame.dart' show frameW, frameH;

const artRect = Rect.fromLTWH(10, 10, 150, 150);
const accent = Color(0xFF50E3C2);

// Barras de ecualizador (coordenadas del display 320x170).
const barW = 10, barGap = 4, barTop = 118, barH = 42, barMin = 3;

int c565(Color c) {
  final v = c.toARGB32();
  return (((v >> 16) & 0xF8) << 8) |
      (((v >> 8) & 0xFC) << 3) |
      ((v & 0xFF) >> 3);
}

/// Colores y opciones del reproductor.
class PlayerStyle {
  const PlayerStyle({
    this.bg = const Color(0xFF000000),
    this.title = const Color(0xFFFFFFFF),
    this.artist = const Color(0xFFA1A1A1),
    this.bars = accent,
    this.showArt = true,
  });

  final Color bg, title, artist, bars;
  final bool showArt;

  PlayerStyle copyWith({
    Color? bg,
    Color? title,
    Color? artist,
    Color? bars,
    bool? showArt,
  }) => PlayerStyle(
    bg: bg ?? this.bg,
    title: title ?? this.title,
    artist: artist ?? this.artist,
    bars: bars ?? this.bars,
    showArt: showArt ?? this.showArt,
  );

  // Sin carátula, el texto y las barras ocupan todo el ancho.
  double get textX => showArt ? 172 : 16;
  double get textW => showArt ? 138 : 288;
  int get barN => ((textW + barGap) / (barW + barGap)).floor();
  int get barX0 {
    final used = barN * (barW + barGap) - barGap;
    return textX.round() + ((textW - used) / 2).round();
  }

  /// Lo que cambia el cuadro completo (las barras se dibujan aparte).
  String get frameSig =>
      '${bg.toARGB32()}|${title.toARGB32()}|${artist.toARGB32()}|$showArt';

  Map<String, dynamic> toJson() => {
    'bg': bg.toARGB32(),
    'title': title.toARGB32(),
    'artist': artist.toARGB32(),
    'bars': bars.toARGB32(),
    'showArt': showArt,
  };

  static PlayerStyle fromJson(Map<String, dynamic> j) => PlayerStyle(
    bg: Color(j['bg'] as int? ?? Color(0xFF000000).toARGB32()),
    title: Color(j['title'] as int? ?? Color(0xFFFFFFFF).toARGB32()),
    artist: Color(j['artist'] as int? ?? 0xFFA1A1A1),
    bars: Color(j['bars'] as int? ?? accent.toARGB32()),
    showArt: j['showArt'] as bool? ?? true,
  );
}

/// Cuadro del reproductor: carátula + título + artista. Las barras de
/// ecualizador se animan aparte con rectángulos.
void paintPlayerFrame(
  Canvas canvas, {
  required PlayerStyle style,
  required ui.Image? art,
  required String title,
  required String artist,
}) {
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, frameW, frameH),
    Paint()..color = style.bg,
  );

  if (style.showArt) {
    final rr = RRect.fromRectAndRadius(artRect, const Radius.circular(8));
    if (art != null) {
      canvas.save();
      canvas.clipRRect(rr);
      final s = art.width < art.height ? art.width : art.height;
      final src = Rect.fromLTWH(
        (art.width - s) / 2,
        (art.height - s) / 2,
        s.toDouble(),
        s.toDouble(),
      );
      canvas.drawImageRect(
        art,
        src,
        artRect,
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
    } else {
      canvas.drawRRect(rr, Paint()..color = const Color(0xFF1C1C1C));
      const note = Size(36, 32);
      paintPixelNote(
        canvas,
        artRect.center - Offset(note.width / 2, note.height / 2),
        const Color(0xFF555555),
        px: 4,
      );
    }
  }

  void text(
    String s,
    double y,
    double size,
    Color color,
    FontWeight w,
    int lines,
    double maxH,
  ) {
    if (s.isEmpty) return;
    var fs = size;
    late TextPainter tp;
    while (true) {
      tp = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            color: color,
            fontSize: fs,
            fontWeight: w,
            height: 1.2,
            fontFamily: 'Silkscreen',
          ),
        ),
        maxLines: lines,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: style.textW);
      if (tp.height <= maxH || fs <= 11) break;
      fs -= 1;
    }
    tp.paint(canvas, Offset(style.textX, y));
  }

  text(
    title.isEmpty ? 'Sin título' : title,
    12,
    22,
    style.title,
    FontWeight.w700,
    3,
    64,
  );
  text(artist, 80, 15, style.artist, FontWeight.w500, 2, 32);
}

/// Barras de muestra (para la vista previa en la app).
void paintBarsSample(Canvas canvas, PlayerStyle style) {
  const sample = [
    14,
    30,
    22,
    40,
    18,
    34,
    26,
    42,
    16,
    28,
    36,
    20,
    38,
    12,
    32,
    24,
    40,
    18,
    30,
    22,
  ];
  final p = Paint()..color = style.bars;
  for (var i = 0; i < style.barN; i++) {
    final h = sample[i % sample.length].toDouble();
    canvas.drawRect(
      Rect.fromLTWH(
        (style.barX0 + i * (barW + barGap)).toDouble(),
        (barTop + barH) - h,
        barW.toDouble(),
        h,
      ),
      p,
    );
  }
}

/// Cuadro cuando no suena nada.
void paintIdleFrame(Canvas canvas, PlayerStyle style) {
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, frameW, frameH),
    Paint()..color = style.bg,
  );
  final tp = TextPainter(
    text: TextSpan(
      text: 'Nada sonando',
      style: TextStyle(
        color: style.artist,
        fontSize: 16,
        height: 1.2,
        fontFamily: 'Silkscreen',
        fontWeight: FontWeight.w700,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  const note = Size(18, 16);
  const gap = 10.0;
  final total = note.width + gap + tp.width;
  final x = (frameW - total) / 2;
  final y = (frameH - tp.height) / 2;
  paintPixelNote(
    canvas,
    Offset(x, y + (tp.height - note.height) / 2),
    style.artist,
  );
  tp.paint(canvas, Offset(x + note.width + gap, y));
}

/// Corchea en pixeles. Silkscreen no incluye el glifo ♪.
void paintPixelNote(Canvas canvas, Offset o, Color color, {double px = 2}) {
  final p = Paint()..color = color;
  void r(double x, double y, double w, double h) {
    canvas.drawRect(
      Rect.fromLTWH(o.dx + x * px, o.dy + y * px, w * px, h * px),
      p,
    );
  }

  r(5, 0, 1, 7);
  r(0, 6, 6, 2);
  r(1, 5, 4, 1);
  r(6, 0, 2, 1);
  r(7, 1, 2, 1);
  r(8, 2, 1, 2);
}

/// Pinta lo que se le pase y lo convierte a RGB565 big-endian (108 800 bytes).
Future<Uint8List> rgb565FromPaint(void Function(Canvas) paint) async {
  final rec = ui.PictureRecorder();
  paint(Canvas(rec));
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
