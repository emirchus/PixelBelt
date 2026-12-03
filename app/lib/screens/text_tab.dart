import 'package:flutter/material.dart';

import 'dart:typed_data';

import '../theme.dart';
import '../util/text_frame.dart';
import '../widgets/color_picker.dart';
import '../widgets/display_preview.dart';

const _palette = <Color>[
  Color(0xFFFFFFFF),
  Color(0xFF000000),
  Color(0xFFFF4D4D),
  Color(0xFFF5A623),
  Color(0xFFF7DC6F),
  Color(0xFF50E3C2),
  Color(0xFF0070F3),
  Color(0xFF7928CA),
  Color(0xFFFF0080),
];

String hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

class TextTab extends StatefulWidget {
  const TextTab({
    super.key,
    required this.onSend,
    required this.onSendImage,
    required this.canSend,
  });
  final Future<bool> Function(Map<String, dynamic>) onSend;
  final Future<bool> Function(Uint8List, void Function(double)) onSendImage;
  final bool canSend;

  @override
  State<TextTab> createState() => _TextTabState();
}

const _textFx = <(String, String)>[
  ('', 'Ninguno'),
  ('rainbow', 'Arcoíris'),
  ('blink', 'Parpadeo'),
  ('scroll', 'Marquesina'),
  ('wave', 'Ola'),
];

class _TextTabState extends State<TextTab>
    with SingleTickerProviderStateMixin {
  final _ctrl = TextEditingController(text: 'Hola');
  final _clockWatch = Stopwatch();
  late final AnimationController _clock;
  Color _fg = _palette[0];
  Color _bg = _palette[1];
  int _size = 3;
  String _fx = '';
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _clockWatch.start();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncClock();
  }

  @override
  void dispose() {
    _clock.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _syncClock() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final run = _fx.isNotEmpty && !reduce && isAscii(_ctrl.text);
    if (run) {
      if (!_clock.isAnimating) _clock.repeat();
    } else if (_clock.isAnimating) {
      _clock.stop();
    }
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final bool ok;
    if (isAscii(_ctrl.text)) {
      ok = await widget.onSend({
        'c': 'text',
        't': _ctrl.text,
        'fg': hex(_fg),
        'bg': hex(_bg),
        'size': _size,
        'e': _fx,
      });
    } else {
      // Emojis y otros caracteres: se renderiza en la app y viaja como imagen.
      final data = await renderTextRgb565(
        text: _ctrl.text,
        fg: _fg,
        bg: _bg,
        size: _size,
      );
      ok = await widget.onSendImage(data, (_) {});
    }
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No se pudo enviar')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            children: [
              AnimatedBuilder(
                animation: _clock,
                builder: (context, _) {
                  final reduce = MediaQuery.disableAnimationsOf(context);
                  return DisplayPreview(
                    text: _ctrl.text,
                    fg: _fg,
                    bg: _bg,
                    size: _size,
                    effect: reduce || !isAscii(_ctrl.text) ? '' : _fx,
                    ms: _clockWatch.elapsedMilliseconds,
                  );
                },
              ),
              const SizedBox(height: 24),
              const Text('Texto', style: label),
              const SizedBox(height: 8),
              TextField(
                controller: _ctrl,
                maxLength: 40,
                maxLines: 2,
                minLines: 1,
                onChanged: (_) {
                  setState(() {});
                  _syncClock();
                },
                decoration: const InputDecoration(
                  hintText: 'Escribí algo…',
                  counterText: '',
                ),
              ),
              if (!isAscii(_ctrl.text)) ...[
                const SizedBox(height: 8),
                const Text(
                  'Con emojis o acentos raros el texto se envía como imagen (tarda unos segundos).',
                  style: TextStyle(color: V.dim, fontSize: 12),
                ),
              ],
              const SizedBox(height: 20),
              const Text('Efecto', style: label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in _textFx)
                    _FxChip(
                      label: e.$2,
                      selected: _fx == e.$1,
                      onTap: () {
                        setState(() => _fx = e.$1);
                        _syncClock();
                      },
                    ),
                ],
              ),
              if (_fx.isNotEmpty && !isAscii(_ctrl.text)) ...[
                const SizedBox(height: 8),
                const Text(
                  'El efecto corre en la placa y solo con texto simple, sin emojis.',
                  style: TextStyle(color: V.dim, fontSize: 12),
                ),
              ],
              const SizedBox(height: 20),
              const Text('Color del texto', style: label),
              const SizedBox(height: 8),
              _Swatches(value: _fg, onChanged: (c) => setState(() => _fg = c)),
              const SizedBox(height: 20),
              const Text('Fondo', style: label),
              const SizedBox(height: 8),
              _Swatches(value: _bg, onChanged: (c) => setState(() => _bg = c)),
              const SizedBox(height: 20),
              Row(
                children: [
                  const Text('Tamaño', style: label),
                  const Spacer(),
                  Text('$_size', style: const TextStyle(color: V.muted)),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  activeTrackColor: V.text,
                  inactiveTrackColor: V.border,
                  thumbColor: V.text,
                  overlayColor: Colors.transparent,
                ),
                child: Slider(
                  min: 1,
                  max: 8,
                  divisions: 7,
                  value: _size.toDouble(),
                  onChanged: (v) => setState(() => _size = v.round()),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton(
              onPressed: widget.canSend && !_sending ? _send : null,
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
                widget.canSend ? 'Enviar al display' : 'Conectá la hebilla',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FxChip extends StatelessWidget {
  const _FxChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: selected ? V.cyan : V.border),
          color: selected ? const Color(0x243AD4FF) : Colors.transparent,
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 12, color: selected ? V.text : V.muted),
        ),
      ),
    );
  }
}

class _Swatches extends StatelessWidget {
  const _Swatches({required this.value, required this.onChanged});
  final Color value;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) =>
      ColorPickerField(value: value, onChanged: onChanged);
}
