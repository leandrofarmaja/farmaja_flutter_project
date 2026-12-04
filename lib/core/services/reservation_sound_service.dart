
import 'package:audioplayers/audioplayers.dart';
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
      if (!await isEnabled()) return;

      // Não interromper um som que já esteja em reprodução.
      if (_player.state == PlayerState.playing) return;

      final now = DateTime.now();

      // Agrupar novas reservas num intervalo de 10 segundos.
      if (_lastPlayedAt != null &&
          now.difference(_lastPlayedAt!) < _groupInterval) {
        return;
      }

      // Evitar reproduções repetidas em simultâneo.
      _lastPlayedAt = now;

      await _player.play(
        AssetSource(_soundAsset),
        volume: 1.0,
      );
    } catch (_) {
      // Uma falha de áudio não deve interromper as reservas.
    }
  }
}
