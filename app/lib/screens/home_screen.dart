import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as m;
import 'package:una/una.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';
import 'connect_home.dart';
import 'draw_tab.dart';
import '../widgets/brightness_sheet.dart';
import 'edit_tab.dart';
import 'effects_tab.dart';
import 'games_tab.dart';
import 'music_tab.dart';
import 'gif_tab.dart';
import 'image_tab.dart';
import 'text_tab.dart';

class _Section {
  const _Section(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _Group {
  const _Group(this.label, this.icon, this.selectedIcon, this.tabs);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final List<int> tabs;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ble = HebillaBle();
  int _tab = 0;
  int _dir = 1;
  bool _offline = false;

  // Futuros scopes: aparecen deshabilitados hasta implementarlos.
  static const _tabs = [
    _Section('Texto', PhosphorIconsRegular.textT),
    _Section('Imagen', PhosphorIconsRegular.image),
    _Section('Editar', PhosphorIconsRegular.pencilSimple),
    _Section('GIF', PhosphorIconsRegular.gif),
    _Section('Dibujo', PhosphorIconsRegular.paintBrush),
    _Section('Juegos', PhosphorIconsRegular.gameController),
    _Section('Música', PhosphorIconsRegular.musicNote),
    _Section('Efectos', PhosphorIconsRegular.sparkle),
  ];

  // Las 8 secciones agrupadas en 4 destinos; los grupos con más de una
  // sección muestran un selector bajo la barra superior.
  static const _groups = [
    _Group('Mostrar', PhosphorIconsRegular.monitor, PhosphorIconsFill.monitor, [
      0,
      1,
      3,
    ]),
    _Group(
      'Crear',
      PhosphorIconsRegular.paintBrush,
      PhosphorIconsFill.paintBrush,
      [2, 4],
    ),
    _Group(
      'Jugar',
      PhosphorIconsRegular.gameController,
      PhosphorIconsFill.gameController,
      [5, 6],
    ),
    _Group('Efectos', PhosphorIconsRegular.sparkle, PhosphorIconsFill.sparkle, [
      7,
    ]),
  ];

  int get _group => _groups.indexWhere((g) => g.tabs.contains(_tab));

  void _selectTab(int i) {
    if (i == _tab) return;
    setState(() {
      _dir = i >= _tab ? 1 : -1;
      _tab = i;
    });
  }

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
    UnaToaster.of(context).show(UnaToast(title: Text(e)));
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
      builder: (context, _) {
        if (isMaterial) return _materialShell();
        final land = isLandscape(context);
        if (!ble.connected && !_offline) {
          return UnaScaffold(
            body: SafeArea(
              child: ConnectHome(
                ble: ble,
                onSkip: () => setState(() => _offline = true),
              ),
            ),
          );
        }
        return UnaScaffold(
          // En Editar el cuerpo no se achica: si no, el teclado se cierra solo.
          resizeToAvoidBottomInset: _tab != 2,
          appBar: UnaAppBar(
            automaticallyImplyLeading: false,
            title: land && _groups[_group].tabs.length > 1
                ? Row(
                    children: [
                      const Text('PixelBelt'),
                      const SizedBox(width: 16),
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 340),
                          child: UnaSegmentedControl<int>(
                            value: _tab,
                            onChanged: _selectTab,
                            segments: [
                              for (final i in _groups[_group].tabs)
                                UnaSegment(
                                  value: i,
                                  icon: PhosphorIcon(_tabs[i].icon, size: 16),
                                  label: Text(_tabs[i].label),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  )
                : const Text('PixelBelt'),
            bottom: !land && _groups[_group].tabs.length > 1
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Semantics(
                      label: 'Sección',
                      container: true,
                      child: UnaSegmentedControl<int>(
                        value: _tab,
                        onChanged: _selectTab,
                        segments: [
                          for (final i in _groups[_group].tabs)
                            UnaSegment(
                              value: i,
                              icon: PhosphorIcon(_tabs[i].icon, size: 16),
                              label: Text(_tabs[i].label),
                            ),
                        ],
                      ),
                    ),
                  )
                : null,
            actions: [
              ValueListenableBuilder<int?>(
                valueListenable: ble.battery,
                builder: (context, pct, _) => pct == null
                    ? const SizedBox.shrink()
                    : _BatteryIndicator(pct),
              ),
              UnaIconButton.ghost(
                tooltip: 'Brillo',
                semanticLabel: 'Brillo',
                onPressed: ble.connected
                    ? () => showBrightnessSheet(context, ble)
                    : null,
                icon: const PhosphorIcon(PhosphorIconsRegular.sun, size: 20),
              ),
              ValueListenableBuilder<AppMode>(
                valueListenable: themeController,
                builder: (context, mode, _) => UnaIconButton.ghost(
                  tooltip: switch (mode) {
                    AppMode.system => 'Tema: sistema',
                    AppMode.light => 'Tema: claro',
                    AppMode.dark => 'Tema: oscuro',
                  },
                  semanticLabel: 'Cambiar tema',
                  onPressed: themeController.cycle,
                  icon: PhosphorIcon(switch (mode) {
                    AppMode.system => PhosphorIconsRegular.circleHalf,
                    AppMode.light => PhosphorIconsRegular.sunHorizon,
                    AppMode.dark => PhosphorIconsRegular.moon,
                  }, size: 20),
                ),
              ),
              _StatusPill(
                connected: ble.connected,
                onTap: ble.connected
                    ? ble.disconnect
                    : () => setState(() => _offline = false),
              ),
            ],
          ),
          bottomNavigationBar: UnaBottomNavigationBar(
            selectedIndex: _group,
            showLabels: !land,
            onDestinationSelected: (i) => _selectTab(_groups[i].tabs.first),
            destinations: [
              for (final g in _groups)
                UnaNavigationDestination(
                  icon: PhosphorIcon(g.icon),
                  selectedIcon: PhosphorIcon(g.selectedIcon),
                  label: g.label,
                ),
            ],
          ),
          body: _connected(),
        );
      },
    );
  }


  // Android: Material 3 (app bar pequeña, navigation bar, segmented button).
  Widget _materialShell() {
    if (!ble.connected && !_offline) {
      return m.Scaffold(
        body: SafeArea(
          child: ConnectHome(
            ble: ble,
            onSkip: () => setState(() => _offline = true),
          ),
        ),
      );
    }
    final group = _groups[_group];
    final land = isLandscape(context);
    final seg = m.SegmentedButton<int>(
      showSelectedIcon: false,
      selected: {_tab},
      onSelectionChanged: (v) => _selectTab(v.first),
      segments: [
        for (final i in group.tabs)
          m.ButtonSegment(
            value: i,
            icon: PhosphorIcon(_tabs[i].icon, size: 18),
            label: Text(_tabs[i].label),
          ),
      ],
    );
    return m.Scaffold(
      resizeToAvoidBottomInset: _tab != 2,
      appBar: m.AppBar(
        title: land && group.tabs.length > 1
            ? Row(
                children: [
                  const Text('PixelBelt'),
                  const SizedBox(width: 20),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: SizedBox(width: double.infinity, child: seg),
                    ),
                  ),
                ],
              )
            : const Text('PixelBelt'),
        actions: [
          ValueListenableBuilder<int?>(
            valueListenable: ble.battery,
            builder: (context, pct, _) =>
                pct == null ? const SizedBox.shrink() : _BatteryIndicator(pct),
          ),
          m.IconButton(
            tooltip: 'Brillo',
            onPressed: ble.connected
                ? () => showBrightnessSheet(context, ble)
                : null,
            icon: const PhosphorIcon(PhosphorIconsRegular.sun),
          ),
          ValueListenableBuilder<AppMode>(
            valueListenable: themeController,
            builder: (context, mode, _) => m.IconButton(
              tooltip: switch (mode) {
                AppMode.system => 'Tema: sistema',
                AppMode.light => 'Tema: claro',
                AppMode.dark => 'Tema: oscuro',
              },
              onPressed: themeController.cycle,
              icon: PhosphorIcon(switch (mode) {
                AppMode.system => PhosphorIconsRegular.circleHalf,
                AppMode.light => PhosphorIconsRegular.sunHorizon,
                AppMode.dark => PhosphorIconsRegular.moon,
              }),
            ),
          ),
          m.IconButton(
            tooltip: ble.connected
                ? 'Conectado · desconectar'
                : 'Sin conexión · volver',
            onPressed: ble.connected
                ? ble.disconnect
                : () => setState(() => _offline = false),
            icon: PhosphorIcon(
              ble.connected
                  ? PhosphorIconsRegular.bluetoothConnected
                  : PhosphorIconsRegular.bluetoothSlash,
              color: ble.connected ? V.green : null,
            ),
          ),
        ],
        bottom: !land && group.tabs.length > 1
            ? PreferredSize(
                preferredSize: const Size.fromHeight(56),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SizedBox(width: double.infinity, child: seg),
                ),
              )
            : null,
      ),
      bottomNavigationBar: land
          ? null
          : m.NavigationBar(
              selectedIndex: _group,
              onDestinationSelected: (i) => _selectTab(_groups[i].tabs.first),
              destinations: [
                for (final g in _groups)
                  m.NavigationDestination(
                    icon: PhosphorIcon(g.icon),
                    selectedIcon: PhosphorIcon(g.selectedIcon),
                    label: g.label,
                  ),
              ],
            ),
      body: land
          ? Row(
              children: [
                m.NavigationRail(
                  selectedIndex: _group,
                  labelType: m.NavigationRailLabelType.all,
                  minWidth: 80,
                  onDestinationSelected: (i) =>
                      _selectTab(_groups[i].tabs.first),
                  destinations: [
                    for (final g in _groups)
                      m.NavigationRailDestination(
                        icon: PhosphorIcon(g.icon),
                        selectedIcon: PhosphorIcon(g.selectedIcon),
                        label: Text(g.label),
                      ),
                  ],
                ),
                const m.VerticalDivider(width: 1),
                Expanded(child: _connected()),
              ],
            )
          : _connected(),
    );
  }

  Widget _connected() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final page = switch (_tab) {
      1 => ImageTab(
        onSend: (d, p) => ble.sendImage(d, onProgress: p),
        canSend: ble.connected,
      ),
      2 => EditTab(
        onSend: (d, p) => ble.sendImage(d, onProgress: p),
        canSend: ble.connected,
      ),
      3 => GifTab(
        onSend: (f, d, p) => ble.sendGif(f, d, onProgress: p),
        lastError: () => ble.lastError,
        canSend: ble.connected,
      ),
      4 => DrawTab(
        onSend: (d, p) => ble.sendImage(d, onProgress: p),
        canSend: ble.connected,
        ble: ble,
      ),
      5 => GamesTab(ble: ble),
      6 => MusicTab(ble: ble),
      7 => EffectsTab(ble: ble),
      _ => TextTab(
        onSend: ble.send,
        onSendImage: (d, p) => ble.sendImage(d, onProgress: p),
        canSend: ble.connected,
      ),
    };

    return ClipRect(
      child: TweenAnimationBuilder<double>(
        key: ValueKey(_tab),
        tween: Tween(begin: reduce ? 1 : 0, end: 1),
        duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: page,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset((1 - t) * 16 * _dir, 0),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.connected, required this.onTap});
  final bool connected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return UnaIconButton.ghost(
      tooltip: connected ? 'Conectado · desconectar' : 'Sin conexión · volver',
      semanticLabel: connected ? 'Desconectar' : 'Sin conexión',
      onPressed: onTap,
      icon: PhosphorIcon(
        connected
            ? PhosphorIconsRegular.bluetoothConnected
            : PhosphorIconsRegular.bluetoothSlash,
        size: 20,
        color: connected ? V.green : V.dim,
      ),
    );
  }
}

class _BatteryIndicator extends StatelessWidget {
  const _BatteryIndicator(this.pct);
  final int pct;

  @override
  Widget build(BuildContext context) {
    final bars = pct >= 90
        ? 6
        : pct >= 75
        ? 5
        : pct >= 60
        ? 4
        : pct >= 45
        ? 3
        : pct >= 30
        ? 2
        : pct >= 15
        ? 1
        : 0;
    const icons = [
      PhosphorIconsRegular.batteryEmpty,
      PhosphorIconsRegular.batteryWarning,
      PhosphorIconsRegular.batteryLow,
      PhosphorIconsRegular.batteryLow,
      PhosphorIconsRegular.batteryMedium,
      PhosphorIconsRegular.batteryHigh,
      PhosphorIconsRegular.batteryFull,
    ];
    final low = pct <= 15;
    final color = low ? V.heart : V.muted;
    return Semantics(
      label: 'Batería $pct por ciento',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhosphorIcon(icons[bars], size: 20, color: color),
            Text('$pct%', style: TextStyle(fontSize: 12, color: color)),
          ],
        ),
      ),
    );
  }
}
