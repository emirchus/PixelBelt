import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ble = HebillaBle();
  int _tab = 0;
  int _dir = 1;

  // Futuros scopes: aparecen deshabilitados hasta implementarlos.
  static const _tabs = [
    _Section('Texto', Icons.text_fields),
    _Section('Imagen', Icons.image_outlined),
    _Section('Editar', Icons.edit_outlined),
    _Section('GIF', Icons.gif),
    _Section('Dibujo', Icons.brush_outlined),
    _Section('Juegos', Icons.sports_esports_outlined),
    _Section('Música', Icons.music_note_outlined),
    _Section('Efectos', Icons.auto_awesome_outlined),
  ];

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
        // En Editar el cuerpo no se achica: si no, el teclado se cierra solo.
        resizeToAvoidBottomInset: _tab != 2,
        body: SafeArea(
          child: ble.connected ? _connected() : ConnectHome(ble: ble),
        ),
      ),
    );
  }

  Widget _connected() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final page = switch (_tab) {
      1 => ImageTab(
        onSend: (d, p) => ble.sendImage(d, onProgress: p),
        canSend: true,
      ),
      2 => EditTab(
        onSend: (d, p) => ble.sendImage(d, onProgress: p),
        canSend: true,
      ),
      3 => GifTab(
        onSend: (f, d, p) => ble.sendGif(f, d, onProgress: p),
        lastError: () => ble.lastError,
        canSend: true,
      ),
      4 => DrawTab(
        onSend: (d, p) => ble.sendImage(d, onProgress: p),
        canSend: true,
        ble: ble,
      ),
      5 => GamesTab(ble: ble),
      6 => MusicTab(ble: ble),
      7 => EffectsTab(ble: ble),
      _ => TextTab(
        onSend: ble.send,
        onSendImage: (d, p) => ble.sendImage(d, onProgress: p),
        canSend: true,
      ),
    };

    return Column(
      children: [
        _Header(ble: ble),
        _SectionTabs(
          tabs: _tabs,
          index: _tab,
          enabled: const {0, 1, 2, 3, 4, 5, 6, 7},
          onTap: _selectTab,
        ),
        const Divider(height: 1),
        Expanded(
          child: ClipRect(
            child: TweenAnimationBuilder<double>(
              key: ValueKey(_tab),
              tween: Tween(begin: reduce ? 1 : 0, end: 1),
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: Padding(
                padding: const EdgeInsets.only(top: 16),
                child: page,
              ),
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset((1 - t) * 16 * _dir, 0),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.ble});
  final HebillaBle ble;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Row(
        children: [
          const Text(
            'PixelBelt',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          ValueListenableBuilder<int?>(
            valueListenable: ble.battery,
            builder: (context, pct, _) =>
                pct == null ? const SizedBox.shrink() : _BatteryIndicator(pct),
          ),
          IconButton(
            tooltip: 'Brillo',
            onPressed: () => showBrightnessSheet(context, ble),
            icon: const Icon(Icons.wb_sunny_outlined, size: 20),
            color: V.text,
          ),
          const SizedBox(width: 4),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: ble.disconnect,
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
                    decoration: const BoxDecoration(
                      color: V.green,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('Conectado', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
        ],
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
      Icons.battery_0_bar,
      Icons.battery_1_bar,
      Icons.battery_2_bar,
      Icons.battery_3_bar,
      Icons.battery_4_bar,
      Icons.battery_5_bar,
      Icons.battery_6_bar,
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
            Icon(icons[bars], size: 20, color: color),
            Text('$pct%', style: TextStyle(fontSize: 12, color: color)),
          ],
        ),
      ),
    );
  }
}

class _SectionTabs extends StatefulWidget {
  const _SectionTabs({
    required this.tabs,
    required this.index,
    required this.enabled,
    required this.onTap,
  });

  final List<_Section> tabs;
  final int index;
  final Set<int> enabled;
  final ValueChanged<int> onTap;

  @override
  State<_SectionTabs> createState() => _SectionTabsState();
}

class _SectionTabsState extends State<_SectionTabs> {
  late final List<GlobalKey> _keys = List.generate(
    widget.tabs.length,
    (_) => GlobalKey(),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _reveal(animate: false),
    );
  }

  @override
  void didUpdateWidget(covariant _SectionTabs old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _reveal(animate: true),
      );
    }
  }

  void _reveal({required bool animate}) {
    final target = _keys[widget.index].currentContext;
    if (target == null || !target.mounted) return;
    final reduce = MediaQuery.disableAnimationsOf(target);
    Scrollable.ensureVisible(
      target,
      alignment: 0.5,
      duration: animate && !reduce
          ? const Duration(milliseconds: 280)
          : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Secciones',
      child: SizedBox(
        height: 52,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (var i = 0; i < widget.tabs.length; i++)
              _SectionChip(
                key: _keys[i],
                section: widget.tabs[i],
                selected: i == widget.index,
                enabled: widget.enabled.contains(i),
                onTap: () => widget.onTap(i),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionChip extends StatefulWidget {
  const _SectionChip({
    super.key,
    required this.section,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final _Section section;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_SectionChip> createState() => _SectionChipState();
}

class _SectionChipState extends State<_SectionChip> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 180);
    final color = !widget.enabled
        ? V.dim
        : widget.selected
        ? V.cyan
        : V.muted;

    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: widget.enabled,
      excludeSemantics: true,
      label: widget.enabled
          ? widget.section.label
          : '${widget.section.label}, disponible pronto',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => _setPressed(true) : null,
        onTapUp: widget.enabled ? (_) => _setPressed(false) : null,
        onTapCancel: widget.enabled ? () => _setPressed(false) : null,
        onTap: widget.enabled
            ? () {
                HapticFeedback.selectionClick();
                widget.onTap();
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: AnimatedScale(
            scale: _pressed && !reduce ? 0.96 : 1,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.selected
                    ? const Color(0x243AD4FF)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: widget.selected ? V.cyan : Colors.transparent,
                ),
              ),
              child: AnimatedDefaultTextStyle(
                duration: duration,
                curve: Curves.easeOutCubic,
                style: TextStyle(
                  fontFamily: 'Silkscreen',
                  fontSize: 13,
                  fontWeight: widget.selected
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: color,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _StyleIcon(widget.section.icon),
                    const SizedBox(width: 6),
                    Text(widget.section.label),
                    if (!widget.enabled) ...[
                      const SizedBox(width: 6),
                      const Text(
                        'pronto',
                        style: TextStyle(
                          fontFamily: 'Silkscreen',
                          fontSize: 10,
                          color: V.dim,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StyleIcon extends StatelessWidget {
  const _StyleIcon(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Icon(
      icon,
      size: 15,
      color: DefaultTextStyle.of(context).style.color,
    );
  }
}
