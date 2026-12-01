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
  });

  final String text;
  final Color fg;
  final Color bg;
  final int size;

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
