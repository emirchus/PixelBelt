import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble/hebilla_ble.dart';
import '../theme.dart';
import '../util/media_bridge.dart';
import '../util/player_frame.dart';
import '../util/text_frame.dart' show frameW, frameH;
import '../widgets/color_picker.dart';

/// Muestra en la hebilla lo que suena en el celu (como un reproductor).
class MusicTab extends StatefulWidget {
  const MusicTab({super.key, required this.ble});
  final HebillaBle ble;

  @override
  State<MusicTab> createState() => _MusicTabState();
}

class _MusicTabState extends State<MusicTab> {
  Timer? _timer;
  Timer? _barTimer;
  bool _access = false;
  NowPlaying? _np;
  Uint8List? _artBytes;
  ui.Image? _art;
  String? _artKey;
  int _artTries = 0;

  PlayerStyle _style = const PlayerStyle();

  bool _show = false;
  bool _busy = false;
  bool _barsBusy = false;
  bool? _barsFlat;
  String? _sentSig;
  final _rng = math.Random();
  double _t = 0;

  HebillaBle get ble => widget.ble;

  String _sigFor(NowPlaying? np) => np == null
      ? 'idle|${_style.frameSig}'
      : '${np.key}|${_art != null}|${_style.frameSig}';

  @override
  void initState() {
    super.initState();
    _loadStyle();
    if (MediaBridge.supported) {
      _poll();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
      _barTimer = Timer.periodic(
        const Duration(milliseconds: 130),
        (_) => _tickBars(),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _barTimer?.cancel();
    if (_show && ble.connected) ble.stopGame();
    super.dispose();
  }

  Future<void> _loadStyle() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(
        'music_style',
      );
      if (raw != null && mounted) {
        setState(
          () => _style = PlayerStyle.fromJson(
            jsonDecode(raw) as Map<String, dynamic>,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _setStyle(PlayerStyle s) async {
    setState(() => _style = s);
    try {
      await (await SharedPreferences.getInstance()).setString(
        'music_style',
        jsonEncode(s.toJson()),
      );
    } catch (_) {}
    if (_show) _poll(); // reenvía el cuadro con los colores nuevos
  }

  Future<void> _loadArt() async {
    final bytes = await MediaBridge.art();
    if (bytes == null) return;
    _artBytes = bytes;
    _art = await decodeImageFromList(bytes);
  }

  Future<void> _poll() async {
    final access = await MediaBridge.hasAccess();
    if (!mounted) return;
    if (!access) {
      if (_access) setState(() => _access = false);
      return;
    }
    final np = await MediaBridge.state();
    if (np != null && np.key != _artKey) {
      _artKey = np.key;
      _art = null;
      _artBytes = null;
      _artTries = 0;
      await _loadArt();
    } else if (np != null && _art == null && _artTries < 3) {
      _artTries++; // algunas apps publican la carátula un poco después
      await _loadArt();
    }
    if (!mounted) return;
    setState(() {
      _access = true;
      _np = np;
    });
    if (!ble.connected && _show) setState(() => _show = false);
    if (_show && !_busy && ble.connected) await _syncDevice();
  }

  /// Reenvía el cuadro completo solo cuando cambia la canción, la carátula
  /// o los colores.
  Future<void> _syncDevice() async {
    final np = _np;
    final sig = _sigFor(np);
    if (sig == _sentSig) return;
    _busy = true;
    final style = _style;
    final data = await rgb565FromPaint(
      (c) => np == null
          ? paintIdleFrame(c, style)
          : paintPlayerFrame(
              c,
              style: style,
              art: _art,
              title: np.title,
              artist: np.artist,
            ),
    );
    final ok = await ble.sendImage(data, showCmd: 'img_blit');
    _busy = false;
    if (ok) {
      _sentSig = sig;
      _barsFlat = null;
      await Future.delayed(const Duration(milliseconds: 400));
    }
  }

  // Barras de ecualizador: animadas mientras suena, planas en pausa. No son el
  // audio real (Android no deja capturar el sonido de otras apps sin permiso
  // de micrófono): siguen el estado de reproducción.
  Future<void> _tickBars() async {
    final np = _np;
    if (!_show || _busy || _barsBusy || !ble.connected || np == null) return;
    if (_sentSig != _sigFor(np)) return; // el cuadro aún no llegó
    if (!np.playing && _barsFlat == true) return;
    _barsBusy = true;
    _t += 0.13;
    final bg = c565(_style.bg), fg = c565(_style.bars);
    final rects = <(int, int, int, int, int)>[];
    for (var i = 0; i < _style.barN; i++) {
      final wave =
          (math.sin(_t * (2.2 + i * 0.35) + i * 1.7).abs() * 0.7) +
          _rng.nextDouble() * 0.3;
      final h = np.playing
          ? (barMin + (barH - barMin) * wave).round().clamp(barMin, barH)
          : barMin;
      final x = _style.barX0 + i * (barW + barGap);
      if (barH - h > 0)
        rects.add((bg, x, barTop, barW, barH - h)); // limpia arriba
      rects.add((fg, x, barTop + barH - h, barW, h));
    }
    await ble.drawRects(rects);
    _barsFlat = !np.playing;
    _barsBusy = false;
  }

  Future<void> _toggleShow(bool on) async {
    if (on) {
      final ok = await ble.startGame('player');
      if (!mounted || !ok) return;
      setState(() {
        _show = true;
        _sentSig = null;
      });
      _poll();
    } else {
      setState(() => _show = false);
      await ble.stopGame();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!MediaBridge.supported) {
      return const _Note(
        'Esta función solo está disponible en Android: iOS no deja leer qué está sonando en otras apps.',
      );
    }
    if (!_access) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          const _Note(
            'Para mostrar lo que suena (Spotify, YouTube Music, etc.) la app necesita "Acceso a notificaciones". Solo lee el título, artista y carátula de la canción.',
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 44,
            child: FilledButton(
              onPressed: MediaBridge.openSettings,
              style: FilledButton.styleFrom(
                backgroundColor: V.text,
                foregroundColor: V.bg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: const Text('Dar acceso'),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Activá "PixelBelt" en la lista que se abre y volvé a la app.',
            style: TextStyle(color: V.dim, fontSize: 12),
          ),
        ],
      );
    }
    final np = _np;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        // Vista previa exacta de lo que se ve en la hebilla.
        Container(
          padding: const EdgeInsets.all(6),
          decoration: card(hi: true),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: AspectRatio(
              aspectRatio: frameW / frameH,
              child: LayoutBuilder(
                builder: (context, c) => CustomPaint(
                  size: Size(c.maxWidth, c.maxHeight),
                  painter: _PreviewPainter(
                    _style,
                    _art,
                    np,
                    _artBytes?.length ?? 0,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        if (np != null && np.durationMs > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(
              value: (np.positionMs / np.durationMs).clamp(0.0, 1.0),
              minHeight: 2,
              color: V.text,
              backgroundColor: V.border,
            ),
          ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _Ctl(Icons.skip_previous, () => MediaBridge.control('prev')),
            const SizedBox(width: 12),
            _Ctl(
              np?.playing == true ? Icons.pause : Icons.play_arrow,
              () => MediaBridge.control('playpause'),
              big: true,
            ),
            const SizedBox(width: 12),
            _Ctl(Icons.skip_next, () => MediaBridge.control('next')),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Mostrar en la hebilla',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            Switch(
              value: _show,
              onChanged: ble.connected ? _toggleShow : null,
              activeThumbColor: V.bg,
              activeTrackColor: V.text,
              inactiveThumbColor: V.muted,
              inactiveTrackColor: V.bg,
            ),
          ],
        ),
        const Text(
          'Se actualiza al cambiar de canción (la carátula tarda unos segundos en llegar). Las barras se animan mientras suena. Al salir de la pestaña, la hebilla vuelve a lo que mostraba.',
          style: TextStyle(color: V.dim, fontSize: 12),
        ),
        const SizedBox(height: 24),
        const Divider(height: 1),
        const SizedBox(height: 16),
        Row(
          children: [
            const Text(
              'Personalizar',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => _setStyle(const PlayerStyle()),
              child: const Text(
                'Restablecer',
                style: TextStyle(color: V.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Mostrar carátula',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            Switch(
              value: _style.showArt,
              onChanged: (v) => _setStyle(_style.copyWith(showArt: v)),
              activeThumbColor: V.bg,
              activeTrackColor: V.text,
              inactiveThumbColor: V.muted,
              inactiveTrackColor: V.bg,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _colorRow('Fondo', _style.bg, (c) => _setStyle(_style.copyWith(bg: c))),
        _colorRow(
          'Título',
          _style.title,
          (c) => _setStyle(_style.copyWith(title: c)),
        ),
        _colorRow(
          'Artista',
          _style.artist,
          (c) => _setStyle(_style.copyWith(artist: c)),
        ),
        _colorRow(
          'Barras',
          _style.bars,
          (c) => _setStyle(_style.copyWith(bars: c)),
        ),
      ],
    );
  }

  Widget _colorRow(String name, Color value, ValueChanged<Color> onChanged) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: label),
            const SizedBox(height: 8),
            ColorPickerField(value: value, onChanged: onChanged),
          ],
        ),
      );
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.style, this.art, this.np, this.artLen);
  final PlayerStyle style;
  final ui.Image? art;
  final NowPlaying? np;
  final int artLen;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / frameW);
    if (np == null) {
      paintIdleFrame(canvas, style);
    } else {
      paintPlayerFrame(
        canvas,
        style: style,
        art: art,
        title: np!.title,
        artist: np!.artist,
      );
      paintBarsSample(canvas, style);
    }
  }

  @override
  bool shouldRepaint(_PreviewPainter o) => true;
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: card(),
      child: Text(text, style: const TextStyle(color: V.muted, fontSize: 13)),
    ),
  );
}

class _Ctl extends StatelessWidget {
  const _Ctl(this.icon, this.onTap, {this.big = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    customBorder: const CircleBorder(),
    child: Container(
      width: big ? 64 : 48,
      height: big ? 64 : 48,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: V.borderHi),
      ),
      child: Icon(icon, size: big ? 32 : 24, color: V.text),
    ),
  );
}
