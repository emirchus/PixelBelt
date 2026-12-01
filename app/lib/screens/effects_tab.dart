import 'package:flutter/material.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';
import '../widgets/color_picker.dart';

class _Fx {
  const _Fx(
    this.id,
    this.name,
    this.desc,
    this.colors, {
    this.usesColor = false,
    this.multicolor = false,
  });
  final String id, name, desc;
  final List<Color> colors; // para la miniatura
  final bool usesColor; // acepta un color elegido
  final bool multicolor; // sin color elegido cicla por el arcoíris
}

const _fxs = <_Fx>[
  _Fx(
    'rainbow',
    'Arcoíris',
    'Franjas de colores que se deslizan en diagonal.',
    [
      Color(0xFFFF0000),
      Color(0xFFFFFF00),
      Color(0xFF00FF00),
      Color(0xFF00FFFF),
      Color(0xFF0000FF),
      Color(0xFFFF00FF),
    ],
  ),
  _Fx(
    'breathing',
    'Respiración',
    'Un color que sube y baja suave, como respirando.',
    [Color(0xFF000000), Color(0xFF7928CA), Color(0xFF000000)],
    usesColor: true,
    multicolor: true,
  ),
  _Fx('plasma', 'Plasma', 'Ondas psicodélicas que se mezclan y mutan.', [
    Color(0xFFFF0080),
    Color(0xFF7928CA),
    Color(0xFF00C2FF),
    Color(0xFFF5A623),
  ]),
  _Fx('tunnel', 'Túnel', 'Un túnel hipnótico que te traga.', [
    Color(0xFF0070F3),
    Color(0xFF000000),
    Color(0xFFFF0080),
    Color(0xFF000000),
  ]),
  _Fx(
    'ripples',
    'Ondas',
    'Anillos de colores que se expanden desde el centro.',
    [
      Color(0xFF00C2FF),
      Color(0xFF0A0A3A),
      Color(0xFF7928CA),
      Color(0xFF0A0A3A),
    ],
  ),
  _Fx('spectrum', 'Espectro', 'Barras de ecualizador con picos que caen.', [
    Color(0xFF3DDC84),
    Color(0xFFF7DC6F),
    Color(0xFFFF4D4D),
  ]),
  _Fx('fire', 'Fuego', 'Llamas que suben desde abajo.', [
    Color(0xFFFFFFFF),
    Color(0xFFF7DC6F),
    Color(0xFFFF7A00),
    Color(0xFF8B0000),
    Color(0xFF000000),
  ]),
  _Fx('stars', 'Estrellas', 'Viaje a velocidad luz por el espacio.', [
    Color(0xFF000000),
    Color(0xFF1A1A4A),
    Color(0xFF000000),
  ], usesColor: true),
  _Fx('matrix', 'Lluvia digital', 'Código cayendo, estilo Matrix.', [
    Color(0xFF000000),
    Color(0xFF00FF46),
    Color(0xFF003B10),
  ], usesColor: true),
];

class EffectsTab extends StatefulWidget {
  const EffectsTab({super.key, required this.ble});
  final HebillaBle ble;

  @override
  State<EffectsTab> createState() => _EffectsTabState();
}

class _EffectsTabState extends State<EffectsTab> {
  String? _active;
  double _speed = 5;
  Color? _color; // null = valor por defecto del efecto
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  HebillaBle get ble => widget.ble;
  _Fx? get _fx =>
      _active == null ? null : _fxs.firstWhere((f) => f.id == _active);

  Future<void> _start({bool save = true}) async {
    final fx = _fx;
    if (fx == null) return;
    await ble.startEffect(
      fx.id,
      speed: _speed.round(),
      color: fx.usesColor ? _color : null,
      save: save,
    );
  }

  void _select(_Fx fx) {
    setState(() {
      _active = fx.id;
      _color = null;
    });
    _start();
  }

  // Al arrastrar se manda en vivo (sin guardar); al soltar se guarda.
  void _live() {
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds >= 80) {
      _last = now;
      _start(save: false);
    }
  }

  Future<void> _stop() async {
    await ble.stopGame();
    if (mounted) setState(() => _active = null);
  }

  @override
  Widget build(BuildContext context) {
    final fx = _fx;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.25,
          children: [
            for (final f in _fxs)
              _FxCard(
                fx: f,
                selected: f.id == _active,
                enabled: ble.connected,
                onTap: () => _select(f),
              ),
          ],
        ),
        if (!ble.connected)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Conectá la hebilla para usar los efectos.',
              style: TextStyle(color: V.dim, fontSize: 12),
            ),
          ),
        if (fx != null) ...[
          const SizedBox(height: 24),
          const Divider(height: 1),
          const SizedBox(height: 16),
          Text(
            fx.name,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(fx.desc, style: const TextStyle(color: V.dim, fontSize: 12)),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('Velocidad', style: label),
              const Spacer(),
              Text('${_speed.round()}', style: const TextStyle(color: V.muted)),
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
              max: 10,
              divisions: 9,
              value: _speed,
              onChanged: (v) {
                setState(() => _speed = v);
                _live();
              },
              onChangeEnd: (_) => _start(),
            ),
          ),
          if (fx.usesColor) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('Color', style: label),
                const Spacer(),
                if (fx.multicolor)
                  Seg2('Multicolor', _color == null, () {
                    setState(() => _color = null);
                    _start();
                  }),
              ],
            ),
            const SizedBox(height: 8),
            ColorPickerField(
              value: _color,
              onChanged: (c) {
                setState(() => _color = c);
                _start();
              },
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: OutlinedButton(
              onPressed: _stop,
              style: OutlinedButton.styleFrom(
                foregroundColor: V.text,
                side: const BorderSide(color: V.borderHi),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: const Text('Detener'),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'El efecto queda guardado: la hebilla lo retoma sola al encenderse. Mandar texto, una imagen u otro modo lo reemplaza.',
            style: TextStyle(color: V.dim, fontSize: 12),
          ),
        ],
      ],
    );
  }
}

class _FxCard extends StatelessWidget {
  const _FxCard({
    required this.fx,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });
  final _Fx fx;
  final bool selected, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: enabled ? 1 : 0.4,
    child: GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? V.text : V.border,
            width: selected ? 2 : 1,
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: fx.colors,
          ),
        ),
        padding: const EdgeInsets.all(12),
        alignment: Alignment.bottomLeft,
        child: Text(
          fx.name,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            shadows: [Shadow(color: Colors.black87, blurRadius: 6)],
          ),
        ),
      ),
    ),
  );
}

/// Mini chip de selección.
class Seg2 extends StatelessWidget {
  const Seg2(this.text, this.on, this.onTap, {super.key});
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: on ? V.text : V.border),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, color: on ? V.text : V.muted),
      ),
    ),
  );
}
