import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';

Future<void> showDeviceSheet(BuildContext context, HebillaBle ble) {
  ble.startScan();
  return showModalBottomSheet(
    context: context,
    backgroundColor: V.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      side: BorderSide(color: V.border),
    ),
    builder: (_) => _DeviceSheet(ble: ble),
  ).whenComplete(ble.stopScan);
}

class _DeviceSheet extends StatelessWidget {
  const _DeviceSheet({required this.ble});
  final HebillaBle ble;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Dispositivos',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                StreamBuilder<bool>(
                  stream: ble.isScanning,
                  builder: (_, s) => s.data == true
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: V.muted,
                          ),
                        )
                      : TextButton(
                          onPressed: ble.startScan,
                          child: const Text(
                            'Buscar de nuevo',
                            style: TextStyle(color: V.text),
                          ),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            StreamBuilder<List<ScanResult>>(
              stream: ble.scanResults,
              builder: (_, s) {
                final r = s.data ?? [];
                if (r.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'Buscando "Hebilla"…\n\nPrimera vez: mantené BOOT 2 s en la hebilla; muestra un código para emparejar.',
                      style: TextStyle(color: V.muted),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final x in r)
                      _Tile(
                        name: x.device.platformName.isEmpty
                            ? 'Hebilla'
                            : x.device.platformName,
                        sub: '${x.rssi} dBm',
                        onTap: () {
                          ble.connect(x.device);
                          Navigator.pop(context);
                        },
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.name, required this.sub, required this.onTap});
  final String name, sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: card(),
        child: Row(
          children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w500)),
            const Spacer(),
            Text(sub, style: const TextStyle(color: V.muted, fontSize: 12)),
          ],
        ),
      ),
    ),
  );
}
