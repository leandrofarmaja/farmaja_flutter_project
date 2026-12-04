
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReservationSoundService {
  const ReservationSoundService();

  static const String _enabledKey =
      'farclik_reservation_sound_enabled';

  static const String _soundAsset =
      'sounds/leandrolilas - FARCLIK SON - 1796404618689 2026-12-04 18_16.m4a';

  static final AudioPlayer _player = AudioPlayer();

  Future<bool> isEnabled() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool(_enabledKey) ?? true;
  }

  Future<void> setEnabled(bool enabled) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_enabledKey, enabled);
  }

  Future<void> playNewReservation() async {
    try {
      if (!await isEnabled()) return;

      await _player.stop();

      await _player.play(
        AssetSource(_soundAsset),
        volume: 1.0,
      );
    } catch (_) {
      // Uma falha na reprodução não interrompe as reservas.
    }
  }

  Future<void> dispose() async {
    await _player.dispose();
  }
}
