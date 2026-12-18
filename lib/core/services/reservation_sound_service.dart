
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReservationSoundService {
  const ReservationSoundService();

  static const String _enabledKey =
      'farclik_reservation_sound_enabled';

  static const String _soundAsset =
      'sounds/leandrolilas - FARCLIK SON - 1796404618689 2026-12-04 18_16.m4a';

  static const Duration _groupInterval =
      Duration(seconds: 10);

  static final AudioPlayer _player = AudioPlayer();

  static DateTime? _lastPlayedAt;
  static bool _audioConfigured = false;

  Future<bool> isEnabled() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool(_enabledKey) ?? true;
  }

  Future<void> setEnabled(bool enabled) async {
    final preferences = await SharedPreferences.getInstance();

    await preferences.setBool(_enabledKey, enabled);

    if (!enabled && _player.state == PlayerState.playing) {
      await _player.stop();
    }

    debugPrint(
      '[FARCLIK SOM] Estado: ${enabled ? "activado" : "desactivado"}.',
    );
  }

  Future<void> _configureAudio() async {
    if (_audioConfigured) return;

    await _player.setAudioContext(
      AudioContext(
        android: AudioContextAndroid(
          usageType: AndroidUsageType.notification,
          contentType: AndroidContentType.sonification,
          audioFocus: AndroidAudioFocus.gainTransient,
        ),
      ),
    );

    await _player.setReleaseMode(ReleaseMode.stop);
    await _player.setVolume(1.0);

    _audioConfigured = true;

    debugPrint('[FARCLIK SOM] Contexto de áudio configurado.');
  }

  Future<void> playNewReservation() async {
    try {
      if (!await isEnabled()) {
        debugPrint('[FARCLIK SOM] Reprodução desactivada.');
        return;
      }

      if (_player.state == PlayerState.playing) {
        debugPrint('[FARCLIK SOM] Já existe áudio em reprodução.');
        return;
      }

      final now = DateTime.now();

      if (_lastPlayedAt != null &&
          now.difference(_lastPlayedAt!) < _groupInterval) {
        debugPrint(
          '[FARCLIK SOM] Alerta agrupado nos últimos 10 segundos.',
        );
        return;
      }

      await _configureAudio();

      debugPrint('[FARCLIK SOM] A iniciar reprodução do alerta.');

      await _player.play(
        AssetSource(_soundAsset),
        volume: 1.0,
      );

      _lastPlayedAt = DateTime.now();

      debugPrint('[FARCLIK SOM] Comando de reprodução enviado.');
    } catch (error, stackTrace) {
      debugPrint('[FARCLIK SOM] FALHA: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }
}
