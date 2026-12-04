import 'package:flutter/widgets.dart';
import 'package:una/una.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';
import '../ui/adaptive.dart';

Future<void> showBrightnessSheet(BuildContext context, HebillaBle ble) {
  return showASheet<void>(
    context,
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
          Row(
            children: [
              const Text(
                'Ajustes',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text('$pct%', style: TextStyle(color: V.muted)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              PhosphorIcon(PhosphorIconsRegular.sunDim, size: 18, color: V.muted),
              Expanded(
                child: ASlider(
                  min: 10,
                  max: 255,
                  value: _v,
                  onChanged: _live,
                  onChangeEnd: (v) =>
                      widget.ble.setBrightness(v.round(), save: true),
                ),
              ),
              PhosphorIcon(PhosphorIconsRegular.sun, size: 18, color: V.muted),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Menos brillo ahorra batería.',
            style: TextStyle(color: V.dim, fontSize: 12),
          ),
          const SizedBox(height: 20),
          const ADivider(),
          const SizedBox(height: 16),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Energía',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 4),
          Align(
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
            child: AButton.outline(
              onPressed: () async {
                final ok = await showAConfirm(
                  context,
                  title: '¿Apagar la hebilla?',
                  body: 'Para volver a encenderla apretá el botón RST de la placa (o reenchufá el USB). La app no la va a ver hasta entonces.',
                  confirmLabel: 'Apagar',
                  destructive: false,
                );
                if (ok == true) {
                  await widget.ble.sleepDevice();
                  if (context.mounted) Navigator.pop(context);
                }
              },
              child: const Text('Apagar hebilla'),
            ),
          ),
          const SizedBox(height: 20),
          const ADivider(),
          const SizedBox(height: 16),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Seguridad',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 4),
          Align(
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
            child: AButton.outline(
              onPressed: () async {
                final root = Navigator.of(context, rootNavigator: true).context;
                await widget.ble.startPairing();
                if (context.mounted) {
                  Navigator.pop(context);
                  showToast(root, 'Mirá el código en la hebilla e ingresalo en el otro celu (60 s).');
                }
              },
              child: const Text('Emparejar otro celu'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: AButton.ghost(
              unaStyle: (_) => UnaButtonTheme(foregroundColor: V.red),
              onPressed: () async {
                final ok = await showAConfirm(
                  context,
                  title: '¿Olvidar todos los celus?',
                  body: 'Ninguno podrá conectarse hasta volver a emparejar, incluido este.',
                  confirmLabel: 'Olvidar',
                  destructive: true,
                );
                if (ok == true) {
                  await widget.ble.forgetAllDevices();
                  if (context.mounted) Navigator.pop(context);
                }
              },
              child: const Text('Olvidar todos los celus'),
            ),
          ),
      ],
    );
  }
}
