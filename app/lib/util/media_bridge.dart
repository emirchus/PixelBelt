import 'dart:io' show Platform;

import 'package:flutter/services.dart';

class NowPlaying {
  NowPlaying({
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.positionMs,
    required this.playing,
  });
  final String title, artist, album;
  final int durationMs, positionMs;
  final bool playing;

  String get key => '$title|$artist|$album';
}

/// Qué está sonando en el celu (Android: sesiones de medios + acceso a
/// notificaciones). En iOS no existe una API equivalente.
class MediaBridge {
  static const _ch = MethodChannel('pixelbelt/media');
  static bool get supported => Platform.isAndroid;

  static Future<bool> hasAccess() async {
    try {
      return await _ch.invokeMethod<bool>('hasAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openSettings() async {
    try {
      await _ch.invokeMethod('openSettings');
    } catch (_) {}
  }

  static Future<NowPlaying?> state() async {
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('state');
      if (m == null) return null;
      return NowPlaying(
        title: (m['title'] as String?) ?? '',
        artist: (m['artist'] as String?) ?? '',
        album: (m['album'] as String?) ?? '',
        durationMs: (m['duration'] as num?)?.toInt() ?? 0,
        positionMs: (m['position'] as num?)?.toInt() ?? 0,
        playing: m['playing'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> art() async {
    try {
      return await _ch.invokeMethod<Uint8List>('art');
    } catch (_) {
      return null;
    }
  }

  /// 'playpause' | 'next' | 'prev'
  static Future<void> control(String action) async {
    try {
      await _ch.invokeMethod('control', action);
    } catch (_) {}
  }
}
