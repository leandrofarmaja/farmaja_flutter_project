
import 'package:flutter/services.dart';

class ReservationSoundService {
  const ReservationSoundService();

  Future<void> playNewReservation() async {
    try {
      await SystemSound.play(SystemSoundType.alert);
    } catch (e) {
      // A falha na reprodução do som não deve interromper
      // o funcionamento das notificações ou das reservas.
    }
  }
}
