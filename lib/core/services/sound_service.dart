import 'dart:async';
import 'package:audioplayers/audioplayers.dart';

/// Plays bundled offline/online reception chimes (notification.mp3 & alarm.mp3)
/// without ever blocking UI or throwing if an audio device is unavailable.
class DesktopSoundService {
  DesktopSoundService._() {
    _player.setReleaseMode(ReleaseMode.stop);
  }

  static final DesktopSoundService instance = DesktopSoundService._();
  final AudioPlayer _player = AudioPlayer();

  void playNotification() {
    unawaited(_playAsset('sounds/notification.mp3'));
  }

  void playAlarm() {
    unawaited(_playAsset('sounds/alarm.mp3'));
  }

  Future<void> _playAsset(String assetPath) async {
    try {
      await _player.stop();
      await _player.play(AssetSource(assetPath), volume: 1.0);
    } catch (_) {
      // Ignore audio hardware errors on headless/muted machines
    }
  }
}
