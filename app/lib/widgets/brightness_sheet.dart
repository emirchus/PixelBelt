import 'package:flutter/material.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';

Future<void> showBrightnessSheet(BuildContext context, HebillaBle ble) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: V.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      side: BorderSide(color: V.border),
    ),
    builder: (_) => _BrightnessSheet(ble: ble),
  );
}

class _BrightnessSheet extends StatefulWidget {
  const _BrightnessSheet({required this.ble});
  final HebillaBle ble;

  @override
  State<_BrightnessSheet> createState() => _BrightnessSheetState();
}

class _BrightnessSheetState extends State<_BrightnessSheet> {
  late double _v = widget.ble.brightness.value.toDouble();
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  // Mientras arrastrás se manda en vivo (sin guardar); al soltar se guarda.
  void _live(double v) {
    setState(() => _v = v);
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds >= 60) {
      _last = now;
      widget.ble.setBrightness(v.round(), save: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pct = ((_v - 10) / 245 * 100).round();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Text(
                  'Ajustes',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text('$pct%', style: const TextStyle(color: V.muted)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.brightness_low, size: 18, color: V.muted),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      activeTrackColor: V.text,
                      inactiveTrackColor: V.border,
                      thumbColor: V.text,
                      overlayColor: Colors.transparent,
                    ),
                    child: Slider(
                      min: 10,
                      max: 255,
                      value: _v,
                      onChanged: _live,
                      onChangeEnd: (v) =>
                          widget.ble.setBrightness(v.round(), save: true),
                    ),
                  ),
                ),
                const Icon(Icons.brightness_high, size: 18, color: V.muted),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Menos brillo ahorra batería.',
              style: TextStyle(color: V.dim, fontSize: 12),
            ),
            const SizedBox(height: 20),
            const Divider(height: 1),
            const SizedBox(height: 16),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Energía',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 4),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Sueño profundo: pantalla y Bluetooth apagados, consumo mínimo.',
                style: TextStyle(color: V.dim, fontSize: 12),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: V.surface,
                      title: const Text('¿Apagar la hebilla?'),
                      content: const Text(
                        'Para volver a encenderla apretá el botón RST de la placa (o reenchufá el USB). La app no la va a ver hasta entonces.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancelar'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Apagar'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await widget.ble.sleepDevice();
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: V.text,
                  side: const BorderSide(color: V.borderHi),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                child: const Text('Apagar hebilla'),
              ),
            ),
            const SizedBox(height: 20),
            const Divider(height: 1),
            const SizedBox(height: 16),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Seguridad',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 4),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Solo los celus emparejados pueden controlar la hebilla.',
                style: TextStyle(color: V.dim, fontSize: 12),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton(
                onPressed: () async {
                  await widget.ble.startPairing();
                  if (context.mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Mirá el código en la hebilla e ingresalo en el otro celu (60 s).',
                        ),
                      ),
                    );
                  }
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: V.text,
                  side: const BorderSide(color: V.borderHi),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                child: const Text('Emparejar otro celu'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: TextButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: V.surface,
                      title: const Text('¿Olvidar todos los celus?'),
                      content: const Text(
                        'Ninguno podrá conectarse hasta volver a emparejar, incluido este.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancelar'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text(
                            'Olvidar',
                            style: TextStyle(color: V.red),
                          ),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await widget.ble.forgetAllDevices();
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                child: const Text(
                  'Olvidar todos los celus',
                  style: TextStyle(color: V.red),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
