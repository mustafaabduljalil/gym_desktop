import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// Plays bundled offline/online reception chimes (notification.mp3 & alarm.mp3)
/// without ever blocking UI or throwing if an audio device is unavailable.
class DesktopSoundService {
  DesktopSoundService._();

  static final DesktopSoundService instance = DesktopSoundService._();
  AudioPlayer? _player;

  void playNotification() {
    unawaited(_playAsset('sounds/notification.mp3'));
  }

  void playAlarm() {
    unawaited(_playAsset('sounds/alarm.mp3'));
  }

  Future<void> _playAsset(String assetPath) async {
    try {
      // Throws synchronously in headless unit tests without ServicesBinding
      ServicesBinding.instance;
      final player = _player ??= AudioPlayer();
      await player.setReleaseMode(ReleaseMode.stop);
      await player.stop();
      await player.play(AssetSource(assetPath), volume: 1.0);
    } catch (_) {
      // Ignore audio hardware or headless test binding errors
    }
  }
}
