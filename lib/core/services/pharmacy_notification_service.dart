
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_database_service.dart';

class PharmacyNotificationService {
  final SupabaseDatabaseService _dbService;

  PharmacyNotificationService(this._dbService);

  SupabaseClient get _client => _dbService.client;

  Future<int> getUnreadCount(String pharmacyId) async {
    if (_client.auth.currentUser == null) {
      throw Exception('Inicia sessão com a conta da farmácia.');
    }

    if (pharmacyId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador da farmácia é obrigatório.',
      );
    }

    final response = await _client
        .from('notificacoes_farmacias')
        .select('id')
        .eq('farmacia_id', pharmacyId.trim())
        .isFilter('lida_em', null);

    return response.length;
  }

  Future<void> _requestNotificationPermission() async {
    try {
      final status = await Permission.notification.status;

      if (status.isGranted || status.isLimited) {
        debugPrint(
          '[FARCLIK PERMISSÕES] Notificações já autorizadas.',
        );
        return;
      }

      final result = await Permission.notification.request();

      debugPrint(
        '[FARCLIK PERMISSÕES] Resultado da autorização: $result.',
      );

      if (result.isPermanentlyDenied) {
        debugPrint(
          '[FARCLIK PERMISSÕES] Autorização bloqueada. '
          'O utilizador terá de a activar nas definições do Android.',
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[FARCLIK PERMISSÕES] Não foi possível solicitar autorização: '
        '$error',
      );
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  RealtimeChannel subscribeToNewNotifications({
    required String pharmacyId,
    required void Function(PostgresChangePayload payload) onInsert,
    void Function(
      RealtimeSubscribeStatus status, [
      Object? error,
    ])? onStatus,
  }) {
    final normalizedPharmacyId = pharmacyId.trim();

    if (normalizedPharmacyId.isEmpty) {
      throw ArgumentError(
        'O identificador da farmácia é obrigatório.',
      );
    }

    debugPrint(
      '[FARCLIK REALTIME] A preparar subscrição. '
      'Farmácia: $normalizedPharmacyId',
    );

    // O pedido de autorização não bloqueia a subscrição Realtime.
    unawaited(_requestNotificationPermission());

    final channel = _client
        .channel('farmacia-notificacoes-$normalizedPharmacyId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notificacoes_farmacias',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'farmacia_id',
            value: normalizedPharmacyId,
          ),
          callback: (PostgresChangePayload payload) {
            debugPrint(
              '[FARCLIK REALTIME] Nova notificação recebida. '
              'Farmácia: $normalizedPharmacyId. '
              'ID: ${payload.newRecord['id']}.',
            );

            try {
              onInsert(payload);
            } catch (error, stackTrace) {
              debugPrint(
                '[FARCLIK REALTIME] Erro ao processar notificação: $error',
              );
              debugPrintStack(stackTrace: stackTrace);
            }
          },
        );

    channel.subscribe((
      RealtimeSubscribeStatus status, [
      Object? error,
    ]) {
      debugPrint(
        '[FARCLIK REALTIME] Estado da subscrição: $status.',
      );

      if (error != null) {
        debugPrint(
          '[FARCLIK REALTIME] Erro da subscrição: $error',
        );
      }

      onStatus?.call(status, error);
    });

    return channel;
  }

  Future<int> markAsRead(String pharmacyId) async {
    if (_client.auth.currentUser == null) {
      throw Exception('Inicia sessão com a conta da farmácia.');
    }

    if (pharmacyId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador da farmácia é obrigatório.',
      );
    }

    final result = await _client.rpc(
      'marcar_notificacoes_farmacia_lidas',
      params: {
        'p_farmacia_id': pharmacyId.trim(),
      },
    );

    if (result is num) {
      return result.toInt();
    }

    throw Exception(
      'O Supabase devolveu uma resposta inesperada ao marcar notificações.',
    );
  }
}
