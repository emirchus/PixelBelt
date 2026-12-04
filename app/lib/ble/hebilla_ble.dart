import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:typed_data';

import 'dart:ui' show Color, Offset;

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../util/palette.dart';

enum LinkState { disconnected, connecting, connected }

/// Cliente BLE de la hebilla. Ver PROTOCOL.md.
class HebillaBle extends ChangeNotifier {
  static final serviceUuid = Guid('6e400001-b5a3-f393-e0a9-e50e24dcca9e');
  static final cmdUuid = Guid('6e400002-b5a3-f393-e0a9-e50e24dcca9e');
  static final stateUuid = Guid('6e400003-b5a3-f393-e0a9-e50e24dcca9e');
  static final imgUuid = Guid('6e400004-b5a3-f393-e0a9-e50e24dcca9e');
  static final gifUuid = Guid('6e400005-b5a3-f393-e0a9-e50e24dcca9e');
  static final inputUuid = Guid('6e400006-b5a3-f393-e0a9-e50e24dcca9e');
  static final drawUuid = Guid('6e400007-b5a3-f393-e0a9-e50e24dcca9e');
  static final doomUuid = Guid('6e400008-b5a3-f393-e0a9-e50e24dcca9e');

  LinkState state = LinkState.disconnected;
  BluetoothDevice? device;
  BluetoothCharacteristic? _cmd;
  BluetoothCharacteristic? _img;
  BluetoothCharacteristic? _gif;
  BluetoothCharacteristic? _state;
  BluetoothCharacteristic? _input;
  BluetoothCharacteristic? _draw;
  BluetoothCharacteristic? _doom;

  /// Estado del juego en curso (lo informa la placa por notificaciones).
  final score = ValueNotifier<String>('0');
  final gameOver = ValueNotifier<bool>(false);

  /// Barra de estado de Doom (320×32 índices de paleta). Null hasta el primer cuadro.
  final doomHud = ValueNotifier<DoomHud?>(null);

  /// PCM 8 bits con signo ya pasado a int16. Lo pone la pantalla de Doom.
  void Function(List<int> samples)? onDoomPcm;

  /// Brillo actual de la pantalla (10..255). Se lee al conectar.
  final brightness = ValueNotifier<int>(200);

  /// Porcentaje de batería (0–100). Null hasta que la placa lo informa.
  final battery = ValueNotifier<int?>(null);

  /// Tama: [comida, ánimo, energía, limpieza, popós, nivel, dormido]. Null fuera del juego.
  final tama = ValueNotifier<List<int>?>(null);
  StreamSubscription<List<int>>? _ackSub;
  StreamSubscription<List<int>>? _doomSub;
  final _hudIdx = Uint8List(320 * 32);
  final _hudPal = List<int>.filled(256, 0xFF000000);
  Uint8List? _rle;
  var _rleGot = 0;
  final _acks = StreamController<String>.broadcast();
  String? error;
  String? lastError;
  StreamSubscription<BluetoothConnectionState>? _sub;

  bool get connected => state == LinkState.connected;

  /// `false` hasta leer si hay una hebilla guardada. Evita un flash de
  /// «primera vez» antes de arrancar la reconexión.
  bool ready = false;
  bool get hasSavedDevice => _savedId != null;

  /// Vuelve a intentar con la última hebilla (después de cancelar).
  void reconnectSaved() {
    if (_savedId == null || connected) return;
    _want = true;
    _reconnectLoop();
  }

  // --- Reconexión automática ---
  bool reconnecting = false;
  bool _want = false; // el usuario quiere estar conectado
  bool _looping = false;
  String? _savedId;

  /// Al abrir la app: si ya hubo una hebilla, vuelve a conectarse sola.
  Future<void> init() async {
    try {
      _savedId = (await SharedPreferences.getInstance()).getString(
        'last_device',
      );
    } catch (_) {}
    ready = true;
    notifyListeners();
    if (_savedId != null) {
      _want = true;
      _reconnectLoop();
    }
  }

  Future<void> _saveId(String id) async {
    _savedId = id;
    try {
      await (await SharedPreferences.getInstance()).setString(
        'last_device',
        id,
      );
    } catch (_) {}
  }

  /// Cancela los reintentos (el usuario tocó la pastilla mientras reconectaba).
  void cancelReconnect() {
    _want = false;
    reconnecting = false;
    notifyListeners();
  }

  Future<void> _reconnectLoop() async {
    if (_looping) return;
    _looping = true;
    var wait = 2;
    while (_want && !connected && _savedId != null) {
      reconnecting = true;
      notifyListeners();
      try {
        await FlutterBluePlus.adapterState
            .where((s) => s == BluetoothAdapterState.on)
            .first
            .timeout(const Duration(seconds: 4));
        // Conexión directa por id (la hebilla ya está emparejada): no hace
        // falta escanear, Android se conecta apenas la hebilla aparece.
        if (!_want) break;
        await _connect(BluetoothDevice.fromId(_savedId!));
      } catch (e) {
        debugPrint('HEBILLA reconectar: $e');
      }
      if (connected || !_want) break;
      await Future.delayed(Duration(seconds: wait));
      wait = wait < 10 ? wait * 2 : 10;
    }
    reconnecting = false;
    _looping = false;
    notifyListeners();
  }

  Stream<List<ScanResult>> get scanResults => FlutterBluePlus.scanResults;
  Stream<bool> get isScanning => FlutterBluePlus.isScanning;

  Future<void> startScan() async {
    error = null;
    try {
      await FlutterBluePlus.startScan(
        withServices: [serviceUuid],
        timeout: const Duration(seconds: 8),
      );
    } catch (e) {
      error = e.toString();
      notifyListeners();
    }
  }

  Future<void> stopScan() => FlutterBluePlus.stopScan();

  /// Conexión pedida por el usuario (elige una hebilla de la lista).
  Future<void> connect(BluetoothDevice d) async {
    await _connect(d);
    if (connected) {
      _want = true;
      _saveId(d.remoteId.str);
    }
  }

  /// Empareja (Android) y descubre las characteristics. Si la hebilla olvidó
  /// el emparejamiento, borra el viejo del celu y reintenta una vez.
  Future<void> _authAndDiscover(BluetoothDevice d) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        if (Platform.isAndroid &&
            await d.bondState.first != BluetoothBondState.bonded) {
          // El sistema pide el código de 6 dígitos que muestra la hebilla.
          await d.createBond(timeout: 90);
        }
        final services = await d.discoverServices();
        final svc = services.firstWhere((s) => s.uuid == serviceUuid);
        BluetoothCharacteristic ch(Guid u) =>
            svc.characteristics.firstWhere((c) => c.uuid == u);
        _cmd = ch(cmdUuid);
        _img = ch(imgUuid);
        _gif = ch(gifUuid);
        _state = ch(stateUuid);
        _input = ch(inputUuid);
        _draw = ch(drawUuid);
        try {
          _doom = ch(doomUuid);
          await _doom!.setNotifyValue(true);
          _doomSub?.cancel();
          _doomSub = _doom!.onValueReceived.listen(_onDoom);
        } catch (_) {
          _doom = null;
        }
        try {
          _applyState(utf8.decode(await _state!.read()));
        } catch (e) {
          // La lectura exige autenticación: si falla, el emparejamiento no sirve.
          if (attempt == 0 && Platform.isAndroid) rethrow;
        }
        await _state!.setNotifyValue(true);
        _ackSub?.cancel();
        _ackSub = _state!.onValueReceived.listen((v) {
          final m = utf8.decode(v, allowMalformed: true);
          _handleGame(m);
          _applyState(m);
          _acks.add(m);
        });
        return;
      } catch (e) {
        if (attempt == 1 || !Platform.isAndroid) rethrow;
        try {
          await d.removeBond();
        } catch (_) {}
      }
    }
  }

  Future<void> _connect(BluetoothDevice d) async {
    if (!_looping) error = null;
    state = LinkState.connecting;
    notifyListeners();
    try {
      await stopScan();
      await d.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 10),
      );
      if (Platform.isAndroid) {
        try {
          await d.requestMtu(247);
        } catch (_) {}
      }
      await _authAndDiscover(d);
      device = d;
      _sub?.cancel();
      _sub = d.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected) _reset();
      });
      state = LinkState.connected;
      debugPrint('HEBILLA conectado ${d.remoteId.str}');
    } catch (e) {
      debugPrint('HEBILLA error al conectar: $e');
      if (!_looping) {
        error =
            'No se pudo conectar. Si es la primera vez, mantené BOOT 2 s en la hebilla y probá de nuevo.';
      }
      await d.disconnect().catchError((_) {});
      _reset();
      return;
    }
    notifyListeners();
  }

  Future<void> disconnect() async {
    _want = false;
    await device?.disconnect();
    _reset();
  }

  void _reset() {
    _sub?.cancel();
    _sub = null;
    device = null;
    _cmd = null;
    _img = null;
    _gif = null;
    _state = null;
    _input = null;
    _draw = null;
    _doom = null;
    _ackSub?.cancel();
    _ackSub = null;
    _doomSub?.cancel();
    _doomSub = null;
    doomHud.value = null;
    battery.value = null;
    tama.value = null;
    state = LinkState.disconnected;
    notifyListeners();
    // Si se cortó solo (fuera de alcance, apagada…), vuelve a conectarse.
    if (_want && !_looping) _reconnectLoop();
  }

  /// Apaga la hebilla (sueño profundo). Para encenderla hay que apretar RST.
  /// La app deja de reconectar sola: la placa no va a estar.
  Future<void> sleepDevice() async {
    final d = device;
    _want = false;
    await send({'c': 'sleep'});
    await Future.delayed(const Duration(milliseconds: 300));
    await d?.disconnect().catchError((_) {});
    _reset();
  }

  /// Abre 60 s de emparejamiento en la hebilla (muestra un código en pantalla).
  Future<bool> startPairing() => send({'c': 'pair'});

  /// La hebilla olvida a todos los celus; este también borra el emparejamiento.
  Future<void> forgetAllDevices() async {
    final d = device;
    _want = false;
    await send({'c': 'forget'});
    try {
      await d?.removeBond();
    } catch (_) {}
    await d?.disconnect().catchError((_) {});
    _reset();
  }

  /// Envía un comando JSON. Devuelve false si no hay conexión o falla.
  Future<bool> send(Map<String, dynamic> cmd) async {
    final c = _cmd;
    if (c == null) return false;
    try {
      await c.write(utf8.encode(jsonEncode(cmd)), withoutResponse: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Envía una imagen RGB565 big-endian (320x170) reducida a 256 colores:
  /// [paleta 512 B][índices 54 400 B], en chunks [offset u32 LE][datos], y
  /// luego pide mostrarla. [onProgress] recibe 0..1.
  Future<bool> sendImage(
    Uint8List data, {
    void Function(double)? onProgress,
    String showCmd = 'img_show',
  }) async {
    final c = _img;
    final d = device;
    if (c == null || d == null) return false;
    final payload = (d.mtuNow - 3).clamp(20, 182) - 4;
    try {
      final p = await Isolate.run(
        () => paletteize([data], 320, 170, dither: true),
      );
      final packed =
          (BytesBuilder()
                ..add(p.palette)
                ..add(p.frames[0]))
              .toBytes();
      for (var off = 0; off < packed.length; off += payload) {
        final end = (off + payload).clamp(0, packed.length);
        final b = BytesBuilder()
          ..add(
            (ByteData(
              4,
            )..setUint32(0, off, Endian.little)).buffer.asUint8List(),
          )
          ..add(packed.sublist(off, end));
        await c.write(b.toBytes(), withoutResponse: true);
        onProgress?.call(end / packed.length);
      }
      return send({'c': showCmd});
    } catch (_) {
      return false;
    }
  }

  void _applyState(String m) {
    if (!m.startsWith('{')) return;
    try {
      final j = jsonDecode(m);
      if (j is! Map) return;
      if (j['b'] is int) brightness.value = j['b'] as int;
      if (j['bat'] is int) battery.value = (j['bat'] as int).clamp(0, 100);
      if (j['t'] is List && (j['t'] as List).length >= 7) {
        tama.value = [for (final v in j['t'] as List) (v as num).toInt()];
      }
    } catch (_) {}
  }

  void _onDoom(List<int> v) {
    if (v.isEmpty) return;
    if (v[0] == 0xA1) {
      final fn = onDoomPcm;
      if (fn == null || v.length < 2) return;
      final s = List<int>.filled(v.length - 1, 0);
      for (var i = 1; i < v.length; i++) {
        s[i - 1] = (v[i] - 128) << 8;
      }
      fn(s);
      return;
    }
    final b = Uint8List.fromList(v);
    final d = ByteData.sublistView(b);
    if (v[0] == 0xB1 && v.length >= 4) {
      var at = v[1];
      for (var i = 2; i + 1 < v.length && at < 256; i += 2) {
        final c = d.getUint16(i, Endian.little);
        final r = ((c >> 11) & 31) * 255 ~/ 31;
        final g = ((c >> 5) & 63) * 255 ~/ 63;
        final bl = (c & 31) * 255 ~/ 31;
        _hudPal[at++] = 0xFF000000 | (r << 16) | (g << 8) | bl;
      }
      return;
    }
    if (v[0] != 0xB0 || v.length < 6) return;
    final off = d.getUint16(1, Endian.little);
    final total = d.getUint16(3, Endian.little);
    if (total == 0 || total > 20480) return;
    if (off == 0 || _rle == null || _rle!.length != total) {
      _rle = Uint8List(total);
      _rleGot = 0;
    }
    final n = v.length - 5;
    if (off + n > total) return;
    _rle!.setRange(off, off + n, b.sublist(5));
    if (off == _rleGot) _rleGot = off + n;
    if (_rleGot < total) return;
    var o = 0, i = 0;
    final rle = _rle!;
    while (i + 1 < rle.length && o < _hudIdx.length) {
      final cnt = rle[i++];
      final px = rle[i++];
      final end = (o + cnt).clamp(0, _hudIdx.length);
      _hudIdx.fillRange(o, end, px);
      o = end;
    }
    doomHud.value = DoomHud(Uint8List.fromList(_hudIdx), List<int>.of(_hudPal));
  }

  // Avisos del juego: "s<puntos>" mientras juega, "o<puntos>" al perder.
  void _handleGame(String m) {
    if (m.length < 2 || (m[0] != 's' && m[0] != 'o')) return;
    // Snake manda "s5"; Pong manda "s3:2" (vos:máquina).
    score.value = m.substring(1).replaceAll(':', ' – ');
    gameOver.value = m[0] == 'o';
  }

  /// [save] false = vista previa mientras se arrastra (no escribe a flash).
  Future<bool> setBrightness(int v, {bool save = true}) {
    brightness.value = v;
    return send({'c': 'bright', 'v': v, if (!save) 'p': 1});
  }

  Future<bool> startGame(String name) async {
    score.value = name == 'pong' ? '0 – 0' : '0';
    gameOver.value = false;
    return send({'c': 'game', 'n': name});
  }

  /// Efecto animado generado en la placa. [color] solo lo usan algunos
  /// (respiración, estrellas, lluvia, marea). [save] false = vista previa (no se guarda).
  Future<bool> startEffect(
    String name, {
    int speed = 5,
    Color? color,
    bool save = true,
  }) {
    String? hex;
    if (color != null) {
      hex =
          '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    }
    return send({
      'c': 'fx',
      'n': name,
      's': speed,
      'col': ?hex,
      if (!save) 'p': 1,
    });
  }

  Future<void> stopGame() => send({'c': 'game', 'n': 'off'});

  /// Rectángulo relleno (color RGB565) en coordenadas del display 320x170.
  Future<void> drawRect(int color565, int x, int y, int w, int h) async {
    try {
      final b = ByteData(11)
        ..setUint8(0, 3)
        ..setUint16(1, color565, Endian.big)
        ..setUint16(3, x, Endian.big)
        ..setUint16(5, y, Endian.big)
        ..setUint16(7, w, Endian.big)
        ..setUint16(9, h, Endian.big);
      await _draw?.write(b.buffer.asUint8List(), withoutResponse: true);
    } catch (_) {}
  }

  /// Varios rectángulos en un solo paquete (hasta 16): (color565, x, y, w, h).
  Future<void> drawRects(List<(int, int, int, int, int)> rects) async {
    try {
      for (var i = 0; i < rects.length; i += 16) {
        final chunk = rects.sublist(i, (i + 16).clamp(0, rects.length));
        final b = ByteData(2 + chunk.length * 10)
          ..setUint8(0, 4)
          ..setUint8(1, chunk.length);
        for (var k = 0; k < chunk.length; k++) {
          final (c, x, y, w, h) = chunk[k];
          final o = 2 + k * 10;
          b
            ..setUint16(o, c, Endian.big)
            ..setUint16(o + 2, x, Endian.big)
            ..setUint16(o + 4, y, Endian.big)
            ..setUint16(o + 6, w, Endian.big)
            ..setUint16(o + 8, h, Endian.big);
        }
        await _draw?.write(b.buffer.asUint8List(), withoutResponse: true);
      }
    } catch (_) {}
  }

  /// Dibujo en vivo: borra la pantalla de la hebilla.
  Future<void> drawClear() async {
    try {
      await _draw?.write([1], withoutResponse: true);
    } catch (_) {}
  }

  /// Dibujo en vivo: manda un trazo (puntos en coordenadas del display 320x170).
  Future<void> drawStroke(int color565, int width, List<Offset> pts) async {
    if (_draw == null || pts.isEmpty) return;
    try {
      // Hasta 40 puntos por paquete; cada paquete repite el último punto
      // del anterior para que el trazo quede continuo.
      var i = 0;
      do {
        final start = i == 0 ? 0 : i - 1;
        final end = (start + 40).clamp(0, pts.length);
        final chunk = pts.sublist(start, end);
        final b = BytesBuilder()
          ..add([
            2,
            color565 >> 8,
            color565 & 0xFF,
            width.clamp(1, 60),
            chunk.length,
          ]);
        for (final p in chunk) {
          final x = p.dx.round().clamp(0, 319), y = p.dy.round().clamp(0, 169);
          b.add([x >> 8, x & 0xFF, y >> 8, y & 0xFF]);
        }
        await _draw!.write(b.toBytes(), withoutResponse: true);
        i = end;
      } while (i < pts.length);
    } catch (_) {}
  }

  /// Tecla del control: 1=arriba 2=abajo 3=izquierda 4=derecha 5=A 6=B.
  /// Tama: 9=comer 10=jugar 11=luz 12=bañar 13=mimar.
  Future<void> sendKey(int key) async {
    try {
      await _input?.write([key], withoutResponse: true);
    } catch (_) {}
  }

  /// Prepara la espera de un ack del firmware ("begin", "f3", "ok"…).
  /// Se crea ANTES de escribir, para no perder un ack rápido.
  Future<void> _expect(String ack) => _acks.stream
      .firstWhere((m) => m == ack || m == 'err')
      .timeout(const Duration(seconds: 8))
      .then((m) {
        if (m == 'err') throw StateError('El firmware rechazó el paso $ack');
      });

  Future<void> _gifWrite(List<int> bytes) =>
      _gif!.write(bytes, withoutResponse: true);

  /// Manda [data] en chunks DATA y el FRAME_END [idx] (0xFFFF = paleta);
  /// espera el ack [ack] del firmware.
  Future<void> _gifFrame(
    Uint8List data,
    int idx,
    int payload,
    String ack,
  ) async {
    for (var off = 0; off < data.length; off += payload) {
      final end = (off + payload).clamp(0, data.length);
      final b = BytesBuilder()
        ..addByte(2)
        ..add(
          (ByteData(2)..setUint16(0, off, Endian.little)).buffer.asUint8List(),
        )
        ..add(data.sublist(off, end));
      await _gifWrite(b.toBytes());
    }
    final w = _expect(ack);
    await _gifWrite([3, idx & 0xFF, idx >> 8]);
    await w;
  }

  /// Envía una animación: [frames] son cuadros 160x85 RGB565 big-endian,
  /// [delaysMs] la duración de cada uno. Se reducen a una paleta de 256 colores
  /// común, se guardan en flash y se reproduce.
  Future<bool> sendGif(
    List<Uint8List> frames,
    List<int> delaysMs, {
    void Function(double)? onProgress,
  }) async {
    final d = device;
    if (_gif == null || d == null || frames.isEmpty) return false;
    final payload = (d.mtuNow - 3).clamp(20, 182) - 3;
    var step = 'inicio';
    try {
      step = 'reduciendo colores';
      final pal = await Isolate.run(() => paletteize(frames, 160, 85));
      // BEGIN
      final begin = BytesBuilder()..addByte(1);
      final hdr = ByteData(2 + 2 * frames.length)
        ..setUint16(0, frames.length, Endian.little);
      for (var i = 0; i < frames.length; i++) {
        hdr.setUint16(2 + 2 * i, delaysMs[i].clamp(20, 5000), Endian.little);
      }
      begin.add(hdr.buffer.asUint8List());
      step = 'esperando ack begin';
      var w = _expect('begin');
      await _gifWrite(begin.toBytes());
      await w;
      step = 'enviando paleta';
      await _gifFrame(pal.palette, 0xFFFF, payload, 'pal');
      step = 'enviando cuadros';

      for (var i = 0; i < frames.length; i++) {
        step = 'cuadro $i';
        await _gifFrame(pal.frames[i], i, payload, 'f$i');
        onProgress?.call((i + 1) / frames.length);
      }

      step = 'esperando ack ok';
      w = _expect('ok');
      await _gifWrite([4]);
      await w;
      return true;
    } catch (e) {
      lastError = '$step (mtu ${d.mtuNow}): ${e.runtimeType}';
      return false;
    }
  }

  @override
  void dispose() {
    score.dispose();
    brightness.dispose();
    battery.dispose();
    tama.dispose();
    gameOver.dispose();
    doomHud.dispose();
    _ackSub?.cancel();
    _doomSub?.cancel();
    _acks.close();
    _sub?.cancel();
    super.dispose();
  }
}

/// Barra de Doom: 320×32 índices y paleta ARGB.
class DoomHud {
  DoomHud(this.indices, this.palette);
  final Uint8List indices;
  final List<int> palette;
}
