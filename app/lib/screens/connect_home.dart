import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';
import '../widgets/device_sheet.dart';

/// Pantalla de entrada: mientras no hay placa, la app se dedica a conectarla.
class ConnectHome extends StatelessWidget {
  const ConnectHome({super.key, required this.ble});
  final HebillaBle ble;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<BluetoothAdapterState>(
      stream: FlutterBluePlus.adapterState,
      initialData: BluetoothAdapterState.unknown,
      builder: (context, snap) {
        final view = _viewFor(ble, snap.data ?? BluetoothAdapterState.unknown);
        return LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 44,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'PixelBelt',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Column(
                        children: [
                          const _DisplayMark(),
                          const SizedBox(height: 28),
                          Text(
                            view.title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            view.body,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: V.muted,
                              fontSize: 14,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ..._actions(context, view),
                        if (view.showSteps) ...[
                          const SizedBox(height: 20),
                          const _Steps(),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  List<Widget> _actions(BuildContext context, _ConnectView view) {
    switch (view.kind) {
      case _Kind.unavailable:
      case _Kind.unauthorized:
        return const [];
      case _Kind.opening:
      case _Kind.connecting:
        return const [
          Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: V.muted,
              ),
            ),
          ),
        ];
      case _Kind.off:
        if (!Platform.isAndroid) return const [];
        return [
          _PrimaryButton(
            label: 'Activar Bluetooth',
            onPressed: () => FlutterBluePlus.turnOn(),
          ),
        ];
      case _Kind.reconnecting:
        return [
          _PrimaryButton(label: 'Cancelar', onPressed: ble.cancelReconnect),
          const SizedBox(height: 8),
          _TextAction(
            label: 'Buscar otra',
            onPressed: () {
              ble.cancelReconnect();
              showDeviceSheet(context, ble);
            },
          ),
        ];
      case _Kind.idle:
        if (ble.hasSavedDevice) {
          return [
            _PrimaryButton(label: 'Reconectar', onPressed: ble.reconnectSaved),
            const SizedBox(height: 8),
            _TextAction(
              label: 'Buscar otra',
              onPressed: () => showDeviceSheet(context, ble),
            ),
          ];
        }
        return [
          _PrimaryButton(
            label: 'Buscar dispositivo',
            onPressed: () => showDeviceSheet(context, ble),
          ),
        ];
    }
  }
}

enum _Kind {
  opening,
  off,
  unauthorized,
  unavailable,
  reconnecting,
  connecting,
  idle,
}

class _ConnectView {
  const _ConnectView({
    required this.kind,
    required this.title,
    required this.body,
    this.showSteps = false,
  });
  final _Kind kind;
  final String title;
  final String body;
  final bool showSteps;
}

_ConnectView _viewFor(HebillaBle ble, BluetoothAdapterState adapter) {
  if (!ble.ready) {
    return const _ConnectView(
      kind: _Kind.opening,
      title: 'PixelBelt',
      body: 'Preparando la conexión.',
    );
  }
  if (adapter == BluetoothAdapterState.off ||
      adapter == BluetoothAdapterState.turningOff) {
    return _ConnectView(
      kind: _Kind.off,
      title: 'Bluetooth apagado',
      body: Platform.isAndroid
          ? 'Activá el Bluetooth para buscar la hebilla.'
          : 'Activalo desde Ajustes para buscar la hebilla.',
    );
  }
  if (adapter == BluetoothAdapterState.unauthorized) {
    return const _ConnectView(
      kind: _Kind.unauthorized,
      title: 'Sin permiso de Bluetooth',
      body: 'Permití el Bluetooth para que PixelBelt pueda conectarse.',
    );
  }
  if (adapter == BluetoothAdapterState.unavailable) {
    return const _ConnectView(
      kind: _Kind.unavailable,
      title: 'Sin Bluetooth',
      body: 'Hace falta un celular con Bluetooth LE.',
    );
  }
  if (adapter == BluetoothAdapterState.unknown ||
      adapter == BluetoothAdapterState.turningOn) {
    return const _ConnectView(
      kind: _Kind.opening,
      title: 'Preparando Bluetooth',
      body: 'Esperando a que quede listo.',
    );
  }
  if (ble.reconnecting) {
    return const _ConnectView(
      kind: _Kind.reconnecting,
      title: 'Buscando tu hebilla',
      body:
          'Si está encendida y cerca, se conecta sola. Si pide un código, es el que muestra la pantalla.',
    );
  }
  if (ble.state == LinkState.connecting) {
    return const _ConnectView(
      kind: _Kind.connecting,
      title: 'Conectando',
      body:
          'Si es la primera vez, ingresá el código de 6 dígitos que muestra la placa.',
    );
  }
  if (ble.hasSavedDevice) {
    return const _ConnectView(
      kind: _Kind.idle,
      title: 'Hebilla desconectada',
      body: 'Podés volver a la última, o buscar otra.',
    );
  }
  return const _ConnectView(
    kind: _Kind.idle,
    title: 'Conectá tu hebilla',
    body: 'Encendé la placa y emparejala para usar el display.',
    showSteps: true,
  );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: V.text,
          foregroundColor: V.bg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    );
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(foregroundColor: V.muted),
        child: Text(label),
      ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps();

  static const _items = [
    (
      '1',
      'Mantené BOOT 2 segundos. La pantalla muestra EMPAREJAR y un código.',
    ),
    (
      '2',
      'Elegí «Hebilla» en la lista y, cuando el celu lo pida, ingresá ese código.',
    ),
    ('3', 'Después se reconecta sola cada vez que abrís PixelBelt.'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: card(),
      child: Column(
        children: [
          for (var i = 0; i < _items.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 16,
                  child: Text(
                    _items[i].$1,
                    style: const TextStyle(
                      color: V.dim,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    _items[i].$2,
                    style: const TextStyle(
                      color: V.muted,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Display en miniatura. Dos señales se encuentran y después arman el logo
/// de Bluetooth, en loop.
class _DisplayMark extends StatefulWidget {
  const _DisplayMark();

  @override
  State<_DisplayMark> createState() => _DisplayMarkState();
}

class _DisplayMarkState extends State<_DisplayMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _play;

  @override
  void initState() {
    super.initState();
    _play = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat();
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: AspectRatio(
        aspectRatio: 320 / 170,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: V.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: V.border),
          ),
          child: AnimatedBuilder(
            animation: _play,
            builder: (context, _) =>
                CustomPaint(painter: _PixelPainter(_play.value)),
          ),
        ),
      ),
    );
  }
}

class _PixelPainter extends CustomPainter {
  const _PixelPainter(this.t);
  final double t;

  /// Trazo del logo: primero el palo, después el lado derecho y el izquierdo.
  static const _bt = <(int, int)>[
    (8, 0),
    (8, 1),
    (8, 2),
    (8, 3),
    (8, 4),
    (8, 5),
    (8, 6),
    (8, 7),
    (9, 0),
    (10, 1),
    (11, 2),
    (12, 3),
    (11, 4),
    (10, 5),
    (9, 6),
    (6, 2),
    (5, 3),
    (6, 4),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const cols = 16;
    const rows = 8;
    final cw = size.width / cols;
    final ch = size.height / rows;
    final d = math.min(cw, ch) * 0.42;

    final scanT = (t / 0.38).clamp(0.0, 1.0);
    final eased = Curves.easeInOut.transform((scanT / 0.72).clamp(0.0, 1.0));
    final left = eased * 7.5;
    final right = (cols - 1) - left;
    final linked = ((scanT - 0.62) / 0.28).clamp(0.0, 1.0);
    final scanFade = t < 0.36 ? 1.0 : (1 - (t - 0.36) / 0.1).clamp(0.0, 1.0);
    final logoFade = t < 0.9 ? 1.0 : (1 - (t - 0.9) / 0.1).clamp(0.0, 1.0);

    final logo = <(int, int), double>{};
    for (var i = 0; i < _bt.length; i++) {
      final start = 0.4 + (i / _bt.length) * 0.34;
      final on = ((t - start) / 0.05).clamp(0.0, 1.0) * logoFade;
      if (on > 0) logo[_bt[i]] = on;
    }

    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        var level = logo[(x, y)] ?? 0.0;
        if (y == 3 || y == 4) {
          final head = math.max(1 - (x - left).abs(), 1 - (x - right).abs());
          var trail = 0.0;
          final behindL = left - x;
          final behindR = x - right;
          if (behindL > 0 && behindL < 3.2) {
            trail = math.max(trail, (1 - behindL / 3.2) * 0.4);
          }
          if (behindR > 0 && behindR < 3.2) {
            trail = math.max(trail, (1 - behindR / 3.2) * 0.4);
          }
          final between = x > left && x < right ? linked : 0.0;
          final scan = math.max(head, math.max(trail, between)).clamp(0.0, 1.0);
          level = math.max(level, scan * scanFade);
        }
        final rect = Rect.fromCenter(
          center: Offset(cw * x + cw / 2, ch * y + ch / 2),
          width: d,
          height: d,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(1)),
          Paint()..color = Color.lerp(const Color(0xFF1A1A28), V.cyan, level)!,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PixelPainter oldDelegate) => oldDelegate.t != t;
}
