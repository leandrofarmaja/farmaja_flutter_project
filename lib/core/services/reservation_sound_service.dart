
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReservationSoundService {
  const ReservationSoundService();

  static const String _enabledKey =
      'farclik_reservation_sound_enabled';

  // AssetSource acrescenta automaticamente o prefixo "assets/".
  // O caminho corresponde a assets/sounds/ no projecto.
  static const String _soundAsset =
      'sounds/leandrolilas - FARCLIK SON - 1796404618689 2026-12-04 18_16.m4a';

  static const Duration _groupInterval =
      Duration(seconds: 10);

  static final AudioPlayer _player = AudioPlayer();

  static DateTime? _lastPlayedAt;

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
  }

  Future<void> playNewReservation() async {
    try {
      if (!await isEnabled()) {
        debugPrint('[FARCLIK SOM] Reprodução desactivada.');
        return;
      }

      if (_player.state == PlayerState.playing) {
        debugPrint('[FARCLIK SOM] Já existe um som em reprodução.');
        return;
      }

      final now = DateTime.now();

      if (_lastPlayedAt != null &&
          now.difference(_lastPlayedAt!) < _groupInterval) {
        debugPrint('[FARCLIK SOM] Reprodução agrupada nos últimos 10 segundos.');
        return;
      }

      await _player.setVolume(1.0);

      await _player.play(
        AssetSource(_soundAsset),
        volume: 1.0,
      );

      _lastPlayedAt = now;

      debugPrint('[FARCLIK SOM] Reprodução iniciada com sucesso.');
    } catch (error, stackTrace) {
      debugPrint('[FARCLIK SOM] ERRO: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }
}
