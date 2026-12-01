import 'package:flutter/material.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';
import '../widgets/device_sheet.dart';
import 'draw_tab.dart';
import '../widgets/brightness_sheet.dart';
import 'effects_tab.dart';
import 'games_tab.dart';
import 'music_tab.dart';
import 'gif_tab.dart';
import 'image_tab.dart';
import 'text_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ble = HebillaBle();
  int _tab = 0;

  // Futuros scopes: aparecen deshabilitados hasta implementarlos.
  static const _tabs = [
    'Texto',
    'Imagen',
    'GIF',
    'Dibujo',
    'Juegos',
    'Música',
    'Efectos',
  ];

  @override
  void initState() {
    super.initState();
    ble.addListener(_onBle);
    ble.init(); // reconecta sola con la última hebilla
  }

  // Muestra los errores de conexión (p. ej. falta emparejar).
  void _onBle() {
    final e = ble.error;
    if (e == null || !mounted) return;
    ble.error = null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e)));
  }

  @override
  void dispose() {
    ble.removeListener(_onBle);
    ble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ble,
      builder: (context, _) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _Header(ble: ble),
              _TabBar(
                tabs: _tabs,
                index: _tab,
                enabled: const {0, 1, 2, 3, 4, 5, 6},
                onTap: (i) => setState(() => _tab = i),
              ),
              const Divider(height: 1),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: switch (_tab) {
                    1 => ImageTab(
                      onSend: (d, p) => ble.sendImage(d, onProgress: p),
                      canSend: ble.connected,
                    ),
                    2 => GifTab(
                      onSend: (f, d, p) => ble.sendGif(f, d, onProgress: p),
                      lastError: () => ble.lastError,
                      canSend: ble.connected,
                    ),
                    3 => DrawTab(
                      onSend: (d, p) => ble.sendImage(d, onProgress: p),
                      canSend: ble.connected,
                      ble: ble,
                    ),
                    4 => GamesTab(ble: ble),
                    5 => MusicTab(ble: ble),
                    6 => EffectsTab(ble: ble),
                    _ => TextTab(
                      onSend: ble.send,
                      onSendImage: (d, p) => ble.sendImage(d, onProgress: p),
                      canSend: ble.connected,
                    ),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.ble});
  final HebillaBle ble;

  @override
  Widget build(BuildContext context) {
    final (dot, text) = switch (ble.state) {
      LinkState.connected => (V.green, 'Conectado'),
      _ when ble.reconnecting => (V.blue, 'Reconectando…'),
      LinkState.connecting => (V.blue, 'Conectando…'),
      LinkState.disconnected => (V.dim, 'Sin conexión'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Row(
        children: [
          const Spacer(),
          IconButton(
            tooltip: 'Brillo',
            onPressed: ble.connected
                ? () => showBrightnessSheet(context, ble)
                : null,
            icon: const Icon(Icons.wb_sunny_outlined, size: 20),
            color: V.text,
            disabledColor: V.dim,
          ),
          const SizedBox(width: 4),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              if (ble.connected) {
                ble.disconnect();
              } else if (ble.reconnecting) {
                ble.cancelReconnect();
              } else {
                showDeviceSheet(context, ble);
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: V.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(text, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.tabs,
    required this.index,
    required this.enabled,
    required this.onTap,
  });
  final List<String> tabs;
  final int index;
  final Set<int> enabled;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: tabs.length,
      itemBuilder: (_, i) {
        final on = enabled.contains(i);
        final sel = i == index;
        return GestureDetector(
          onTap: on ? () => onTap(i) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: sel ? V.text : Colors.transparent,
                  width: 1.5,
                ),
              ),
            ),
            child: Row(
              children: [
                Text(
                  tabs[i],
                  style: TextStyle(
                    fontSize: 14,
                    color: !on ? V.dim : (sel ? V.text : V.muted),
                  ),
                ),
                if (!on) ...[
                  const SizedBox(width: 6),
                  const Text(
                    'pronto',
                    style: TextStyle(fontSize: 10, color: V.dim),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}
