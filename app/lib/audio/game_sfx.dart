import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

/// Efectos del celular. El juego corre en la hebilla; acá solo suenan
/// los toques y los avisos de puntaje que ella manda.
class GameSfx {
  final Map<String, AudioPool> _pools = {};
  var _ready = false;
  var _alive = true;
  Future<void>? _loading;

  static const _ms = {
    'eat': 140,
    'die': 340,
    'tick': 50,
    'flap': 80,
    'point': 160,
    'jump': 110,
    'crash': 240,
    'you': 150,
    'cpu': 180,
    'win': 370,
    'lose': 440,
    'start': 180,
    'step': 120,
  };

  Future<void> load() {
    if (!_alive) return Future.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    final ctx = AudioContext(
      android: AudioContextAndroid(
        contentType: AndroidContentType.sonification,
        usageType: AndroidUsageType.game,
        audioFocus: AndroidAudioFocus.none,
      ),
      iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
    );
    try {
      for (final name in _ms.keys) {
        if (!_alive) return;
        _pools[name] = await AudioPool.create(
          source: AssetSource('sfx/$name.wav'),
          minPlayers: 1,
          maxPlayers: 3,
          playerMode: PlayerMode.lowLatency,
          audioContext: ctx,
        );
      }
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  void begin() => _play('start', 0.8);

  void press(String game, int key, {required bool over}) {
    if (over) {
      if (key == 5) _play('start', 0.8);
      return;
    }
    switch (game) {
      case 'snake':
        if (key >= 1 && key <= 4) _play('tick', 0.35);
      case 'flappy':
        if (key == 5) _play('flap', 0.7);
      case 'dino':
        if (key == 5) _play('jump', 0.75);
    }
  }

  void onScore(String game, String prev, String now) {
    final next = _pair(now);
    final before = _pair(prev);
    if (next.$1 + next.$2 <= before.$1 + before.$2) return;
    switch (game) {
      case 'snake':
        _play('eat', 0.85);
      case 'flappy':
        _play('point', 0.8);
      case 'dino':
        _play('step', 0.65);
      case 'pong':
        _play(next.$1 > before.$1 ? 'you' : 'cpu', 0.8);
    }
  }

  void onOver(String game, String score) {
    switch (game) {
      case 'snake':
        _play('die', 0.9);
      case 'flappy':
      case 'dino':
        _play('crash', 0.9);
      case 'pong':
        final s = _pair(score);
        _play(s.$1 > s.$2 ? 'win' : 'lose', 0.9);
    }
  }

  void _play(String name, double volume) {
    final pool = _pools[name];
    final ms = _ms[name];
    if (!_ready || !_alive || pool == null || ms == null) return;
    unawaited(() async {
      try {
        final stop = await pool.start(volume: volume);
        await Future<void>.delayed(Duration(milliseconds: ms));
        if (_alive) await stop();
      } catch (_) {}
    }());
  }

  Future<void> dispose() async {
    _alive = false;
    _ready = false;
    final pools = _pools.values.toList();
    _pools.clear();
    for (final pool in pools) {
      try {
        await pool.dispose();
      } catch (_) {}
    }
  }
}

(int, int) _pair(String score) {
  final parts = score.split('–');
  final you = int.tryParse(parts.first.trim()) ?? 0;
  final other = parts.length > 1 ? int.tryParse(parts[1].trim()) ?? 0 : 0;
  return (you, other);
}
