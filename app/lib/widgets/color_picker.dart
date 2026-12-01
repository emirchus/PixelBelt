import 'package:flutter/material.dart';

import '../theme.dart';

/// Paleta amplia de acceso rápido (incluye grises y tonos de todo el espectro).
const widePalette = <Color>[
  Color(0xFFFFFFFF),
  Color(0xFFBDBDBD),
  Color(0xFF666666),
  Color(0xFF000000),
  Color(0xFFFF4D4D),
  Color(0xFFFF7A00),
  Color(0xFFF5A623),
  Color(0xFFF7DC6F),
  Color(0xFFC6F135),
  Color(0xFF3DDC84),
  Color(0xFF50E3C2),
  Color(0xFF00C2FF),
  Color(0xFF0070F3),
  Color(0xFF4B3AFF),
  Color(0xFF7928CA),
  Color(0xFFD946EF),
  Color(0xFFFF0080),
  Color(0xFF8B4A2B),
];

String colorHex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Fila de colores rápidos + botón "espectro" que abre un selector HSV libre.
/// [value] nulo = ninguno seleccionado (p. ej. modo goma).
class ColorPickerField extends StatelessWidget {
  const ColorPickerField({
    super.key,
    required this.value,
    required this.onChanged,
    this.presets = widePalette,
  });

  final Color? value;
  final ValueChanged<Color> onChanged;
  final List<Color> presets;

  bool get _isCustom => value != null && !presets.contains(value);

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final c in presets)
          GestureDetector(
            onTap: () => onChanged(c),
            child: _Dot(color: c, selected: c == value),
          ),
        GestureDetector(
          onTap: () => _openSheet(context),
          child: _Dot(
            color: _isCustom ? value : null,
            selected: _isCustom,
            rainbow: !_isCustom,
          ),
        ),
      ],
    );
  }

  void _openSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: V.bg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        side: BorderSide(color: V.border),
      ),
      builder: (_) =>
          _PickerSheet(initial: value ?? presets.first, onChanged: onChanged),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({this.color, required this.selected, this.rainbow = false});
  final Color? color;
  final bool selected;
  final bool rainbow;

  @override
  Widget build(BuildContext context) => Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      color: rainbow ? null : color,
      gradient: rainbow
          ? const SweepGradient(
              colors: [
                Color(0xFFFF0000),
                Color(0xFFFFFF00),
                Color(0xFF00FF00),
                Color(0xFF00FFFF),
                Color(0xFF0000FF),
                Color(0xFFFF00FF),
                Color(0xFFFF0000),
              ],
            )
          : null,
      shape: BoxShape.circle,
      border: Border.all(
        color: selected ? V.text : V.border,
        width: selected ? 2 : 1,
      ),
    ),
  );
}

class _PickerSheet extends StatefulWidget {
  const _PickerSheet({required this.initial, required this.onChanged});
  final Color initial;
  final ValueChanged<Color> onChanged;

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);

  void _set(HSVColor c) {
    setState(() => _hsv = c);
    widget.onChanged(c.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    final hueColor = HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: V.borderHi),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  colorHex(color),
                  style: const TextStyle(
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Listo', style: TextStyle(color: V.text)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Cuadro saturación (→) / brillo (↑)
            AspectRatio(
              aspectRatio: 1.6,
              child: LayoutBuilder(
                builder: (context, c) {
                  void pick(Offset p) {
                    final s = (p.dx / c.maxWidth).clamp(0.0, 1.0);
                    final v = 1 - (p.dy / c.maxHeight).clamp(0.0, 1.0);
                    _set(_hsv.withSaturation(s).withValue(v));
                  }

                  return GestureDetector(
                    onPanDown: (d) => pick(d.localPosition),
                    onPanUpdate: (d) => pick(d.localPosition),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              gradient: LinearGradient(
                                colors: [Colors.white, hueColor],
                              ),
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Colors.transparent, Colors.black],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: _hsv.saturation * c.maxWidth - 9,
                          top: (1 - _hsv.value) * c.maxHeight - 9,
                          child: IgnorePointer(
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black54,
                                    blurRadius: 3,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            // Barra de matiz
            SizedBox(
              height: 28,
              child: LayoutBuilder(
                builder: (context, c) {
                  void pick(Offset p) => _set(
                    _hsv.withHue((p.dx / c.maxWidth).clamp(0.0, 1.0) * 359.9),
                  );
                  return GestureDetector(
                    onPanDown: (d) => pick(d.localPosition),
                    onPanUpdate: (d) => pick(d.localPosition),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              gradient: LinearGradient(
                                colors: [
                                  for (var h = 0; h <= 360; h += 60)
                                    HSVColor.fromAHSV(
                                      1,
                                      h.toDouble() % 360,
                                      1,
                                      1,
                                    ).toColor(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: _hsv.hue / 359.9 * c.maxWidth - 11,
                          top: 3,
                          child: IgnorePointer(
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: hueColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
