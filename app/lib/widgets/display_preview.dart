import 'package:flutter/material.dart';

import '../theme.dart';
import '../util/text_frame.dart';

/// Simula el display de la hebilla (T-Display-S3 en horizontal: 320x170).
class DisplayPreview extends StatelessWidget {
  const DisplayPreview({
    super.key,
    required this.text,
    required this.fg,
    required this.bg,
    required this.size,
    this.effect = '',
    this.ms = 0,
  });

  final String text;
  final Color fg;
  final Color bg;
  final int size;

  /// `rainbow`, `blink`, `scroll`, `wave`. Vacío = texto fijo.
  final String effect;

  /// Reloj de la animación, en milisegundos. Misma escala que el firmware.
  final int ms;

  static const w = 320.0, h = 170.0;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: card(hi: true),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: AspectRatio(
          aspectRatio: w / h,
          child: LayoutBuilder(
            builder: (context, c) {
              final scale = c.maxWidth / w;
              if (effect.isNotEmpty && isAscii(text)) {
                return CustomPaint(
                  painter: _TextFxPainter(
                    text: text,
                    fg: fg,
                    bg: bg,
                    size: size,
                    effect: effect,
                    ms: ms,
                    scale: scale,
                  ),
                );
              }
              if (!isAscii(text)) {
                // Emojis / caracteres no ASCII: se envía renderizado como imagen.
                return CustomPaint(painter: _FramePainter(text, fg, bg, size));
              }
              return Container(
                color: bg,
                alignment: Alignment.center,
                padding: EdgeInsets.all(8 * scale),
                child: Text(
                  text.isEmpty ? ' ' : text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: fg,
                    // Celda del firmware: 6 px de ancho por unidad de tamaño.
                    // Silkscreen Bold avanza 0.875 em en las mayúsculas.
                    fontSize: size * 6 / 0.875 * scale,
                    height: 1.2,
                    fontFamily: 'Silkscreen',
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.text, this.fg, this.bg, this.size);
  final String text;
  final Color fg, bg;
  final int size;

  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.width / frameW);
    paintTextFrame(canvas, text: text, fg: fg, bg: bg, size: size);
  }

  @override
  bool shouldRepaint(_FramePainter o) =>
      o.text != text || o.fg != fg || o.bg != bg || o.size != size;
}

class _TextFxPainter extends CustomPainter {
  _TextFxPainter({
    required this.text,
    required this.fg,
    required this.bg,
    required this.size,
    required this.effect,
    required this.ms,
    required this.scale,
  });

  final String text;
  final Color fg, bg;
  final int size, ms;
  final String effect;
  final double scale;

  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = bg);
    final fontSize = size * 6 / 0.875 * scale;
    final style = TextStyle(
      color: fg,
      fontSize: fontSize,
      height: 1.2,
      fontFamily: 'Silkscreen',
      fontWeight: FontWeight.w700,
    );
    final shown = text.isEmpty ? ' ' : text;
    if (effect == 'scroll') {
      final tp = TextPainter(
        text: TextSpan(text: shown.replaceAll('\n', ' '), style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final span = tp.width + s.width;
      final x = s.width - ((ms / 25.0) * scale) % span;
      tp.paint(canvas, Offset(x, (s.height - tp.height) / 2));
      tp.dispose();
      return;
    }

    final maxW = s.width - 16 * scale;
    final lines = _wrap(shown, style, maxW);
    final lineH = lines.isEmpty ? 0.0 : lines.first.height;
    var y = (s.height - lineH * lines.length) / 2;
    var glyph = 0;
    for (final line in lines) {
      var x = (s.width - line.width) / 2;
      for (final ch in line.chars) {
        var color = fg;
        var dy = 0.0;
        if (effect == 'rainbow') {
          color = HSVColor.fromAHSV(
            1,
            ((ms / 16 + glyph * 28) % 360).toDouble(),
            1,
            1,
          ).toColor();
        } else if (effect == 'blink') {
          final k = (_tri(ms ~/ 4) + 1) / 2;
          color = Color.lerp(bg, fg, k)!;
        } else if (effect == 'wave') {
          dy = _tri(ms ~/ 6 + glyph * 40) * fontSize * 0.28;
        }
        final tp = TextPainter(
          text: TextSpan(
            text: ch,
            style: style.copyWith(color: color),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x, y + dy));
        x += tp.width;
        tp.dispose();
        glyph++;
      }
      y += line.height;
    }
  }

  /// Misma forma que `isin` del firmware: -1..1 en diente de sierra.
  double _tri(int deg) {
    var d = deg % 360;
    if (d < 0) d += 360;
    final q = d % 180;
    final up = (q < 90 ? q : 180 - q) / 90;
    return d >= 180 ? -up : up;
  }

  List<_Line> _wrap(String text, TextStyle style, double maxW) {
    final words = text.split(' ');
    final lines = <_Line>[];
    var cur = <String>[];
    var width = 0.0;

    void push() {
      if (cur.isEmpty) return;
      final tp = TextPainter(
        text: TextSpan(text: cur.join(), style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      lines.add(_Line([...cur], tp.width, tp.height));
      tp.dispose();
      cur = [];
      width = 0;
    }

    for (final word in words) {
      final glyphs = word.split('');
      final wordW = _measure(word.isEmpty ? ' ' : word, style);
      final spaceW = cur.isEmpty ? 0.0 : _measure(' ', style);
      if (cur.isNotEmpty && width + spaceW + wordW > maxW) push();
      if (cur.isNotEmpty) {
        cur.add(' ');
        width += _measure(' ', style);
      }
      if (wordW > maxW && glyphs.isNotEmpty) {
        for (final g in glyphs) {
          final gw = _measure(g, style);
          if (cur.isNotEmpty && width + gw > maxW) push();
          cur.add(g);
          width += gw;
        }
      } else if (word.isNotEmpty) {
        for (final g in glyphs) {
          cur.add(g);
        }
        width += wordW;
      }
    }
    push();
    return lines;
  }

  double _measure(String t, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final w = tp.width;
    tp.dispose();
    return w;
  }

  @override
  bool shouldRepaint(_TextFxPainter o) =>
      o.text != text ||
      o.fg != fg ||
      o.bg != bg ||
      o.size != size ||
      o.effect != effect ||
      o.ms != ms ||
      o.scale != scale;
}

class _Line {
  _Line(this.chars, this.width, this.height);
  final List<String> chars;
  final double width, height;
}
