import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';

/// Reproduce el PCM que manda la hebilla (11025 Hz, mono, int16).
/// Cada paquete se encola apenas llega; la hebilla ya lo manda a ritmo de audio.
class DoomSpeaker {
  static const _rate = 11025;
  final _clock = Stopwatch();
  var _fed = 0; // muestras encoladas desde que arrancó el reloj
  var _on = false;

  Future<void> start() async {
    if (_on) return;
    await FlutterPcmSound.setLogLevel(LogLevel.none);
    // setup abre el AudioTrack y lo deja reproduciendo: no hace falta feed callback.
    await FlutterPcmSound.setup(sampleRate: _rate, channelCount: 1);
    _fed = 0;
    _clock.reset();
    _on = true;
  }

  void push(List<int> samples) {
    if (!_on) return;
    final played = _clock.isRunning
        ? _clock.elapsedMicroseconds * _rate ~/ 1000000
        : 0;
    if (_fed < played) {
      // Se vació (corte de BLE): empezar de cero con colchón nuevo.
      _fed = 0;
      _clock.reset();
    } else if (_fed - played > _rate ~/ 2) {
      return; // más de 0,5 s adelantado: tirar para no acumular latencia
    }
    if (!_clock.isRunning) {
      // Colchón de 100 ms de silencio para absorber el jitter de BLE.
      _clock.start();
      _fed = _rate ~/ 10;
      FlutterPcmSound.feed(PcmArrayInt16.zeros(count: _fed));
    }
    _fed += samples.length;
    FlutterPcmSound.feed(PcmArrayInt16.fromList(samples));
  }

  Future<void> stop() async {
    if (!_on) return;
    _on = false;
    _clock.stop();
    await FlutterPcmSound.release();
  }
}
