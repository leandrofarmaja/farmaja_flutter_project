import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/supabase_database_service.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../domain/reservation_model.dart';

class ReservationsLoadState {
  final bool isLoading;
  final bool hasLoaded;
  final String? error;

  const ReservationsLoadState({
    this.isLoading = false,
    this.hasLoaded = false,
    this.error,
  });
}

class ReservationStatusNotification {
  final String reservationId;
  final String medicineName;
  final String pharmacyName;
  final String previousStatus;
  final String newStatus;

  const ReservationStatusNotification({
    required this.reservationId,
    required this.medicineName,
    required this.pharmacyName,
    required this.previousStatus,
    required this.newStatus,
  });

  String get title => 'Estado da reserva actualizado';

  String get message {
    return 'A reserva de $medicineName na $pharmacyName '
        'passou para: $newStatus.';
  }
}

class ReservationsNotifier extends StateNotifier<List<ReservationModel>> {
  ReservationsNotifier(
    this._dbService,
    this._userId,
    this._authInitialized,
    this._updateLoadState,
    this._notifyStatusChange,
  ) : super([]) {
    if (!_authInitialized) {
      // A autenticação ainda está a ser resolvida.
      // Não declarar que o cliente não possui reservas.
      _updateLoadState(
        const ReservationsLoadState(
          isLoading: true,
          hasLoaded: false,
        ),
      );
      return;
    }

    if (_userId != null && _userId.isNotEmpty) {
      unawaited(fetchReservations());
      _configureRealtimeSubscription();
    } else {
      _updateLoadState(
        const ReservationsLoadState(hasLoaded: true),
      );
    }
  }

  final SupabaseDatabaseService _dbService;
  final String? _userId;
  final bool _authInitialized;
  final void Function(ReservationsLoadState) _updateLoadState;
  final void Function(ReservationStatusNotification) _notifyStatusChange;

  RealtimeChannel? _reservationsChannel;

  bool _isFetching = false;
  bool _refreshRequested = false;
  bool _hasInitializedStatuses = false;

  // Mantém o último estado conhecido de cada reserva.
  final Map<String, String> _knownStatuses = {};

  Future<void> fetchReservations() async {
    // Nunca consultar nem limpar reservas antes de a autenticação
    // inicial estar resolvida.
    if (!_authInitialized) {
      return;
    }

    final userId = _userId;

    if (userId == null || userId.isEmpty || !mounted) {
      if (mounted) {
        state = [];
        _updateLoadState(
          const ReservationsLoadState(hasLoaded: true),
        );
      }
      return;
    }

    if (_isFetching) {
      _refreshRequested = true;
      return;
    }

    _isFetching = true;

    _updateLoadState(
      const ReservationsLoadState(
        isLoading: true,
        hasLoaded: false,
      ),
    );

    try {
      final reservations = await _dbService.getReservations(userId);

      if (!mounted) return;

      state = reservations;

      // Na primeira carga, inicializa os estados sem notificar.
      // Nas cargas seguintes, preserva os estados já detectados
      // pelo Realtime e regista apenas reservas ainda desconhecidas.
      if (!_hasInitializedStatuses) {
        _knownStatuses
          ..clear()
          ..addEntries(
            reservations.map(
              (reservation) => MapEntry(
                reservation.id,
                _normalizeStatus(reservation.status),
              ),
            ),
          );

        _hasInitializedStatuses = true;
      } else {
        // Sincroniza o mapa com o resultado actual do servidor.
        // putIfAbsent deixava estados antigos depois de um refresh
        // ou de um evento Realtime perdido, podendo provocar
        // notificações incorrectas numa alteração posterior.
        final currentStatuses = <String, String>{
          for (final reservation in reservations)
            reservation.id: _normalizeStatus(reservation.status),
        };

        _knownStatuses
          ..clear()
          ..addAll(currentStatuses);
      }

      _updateLoadState(
        const ReservationsLoadState(hasLoaded: true),
      );
    } catch (e) {
      if (mounted) {
        _updateLoadState(
          ReservationsLoadState(
            hasLoaded: true,
            error: e.toString().replaceFirst('Exception: ', ''),
          ),
        );
      }
    } finally {
      _isFetching = false;

      if (mounted && _refreshRequested) {
        _refreshRequested = false;
        unawaited(fetchReservations());
      }
    }
  }

  String _normalizeStatus(String status) {
    return status.trim().toLowerCase();
  }

  void _handleReservationStatusChange(
    PostgresChangePayload payload,
  ) {
    if (!mounted ||
        !_hasInitializedStatuses ||
        payload.eventType != PostgresChangeEvent.update) {
      return;
    }

    final newRecord = payload.newRecord;

    final reservationId = newRecord['id']?.toString();
    final newStatusValue = newRecord['status']?.toString();

    if (reservationId == null ||
        reservationId.isEmpty ||
        newStatusValue == null ||
        newStatusValue.trim().isEmpty) {
      return;
    }

    final previousStatus = _knownStatuses[reservationId];

    // Não notifica reservas que não pertenciam ao histórico
    // inicial ou cujo estado anterior ainda é desconhecido.
    if (previousStatus == null) return;

    final newStatus = _normalizeStatus(newStatusValue);

    if (previousStatus == newStatus) return;

    // Actualiza imediatamente o registo interno para impedir
    // notificações duplicadas do mesmo evento.
    _knownStatuses[reservationId] = newStatus;

    ReservationModel? reservation;

    for (final item in state) {
      if (item.id == reservationId) {
        reservation = item;
        break;
      }
    }

    if (reservation == null) return;

    _notifyStatusChange(
      ReservationStatusNotification(
        reservationId: reservationId,
        medicineName: reservation.medicineName,
        pharmacyName: reservation.pharmacyName,
        previousStatus: previousStatus,
        newStatus: newStatusValue.trim(),
      ),
    );
  }

  void _configureRealtimeSubscription() {
    final userId = _userId;

    if (!_authInitialized ||
        userId == null ||
        userId.isEmpty ||
        !mounted) {
      return;
    }

    _reservationsChannel = _dbService.client
        .channel('farclik-client-reservations-$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'reservas',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (payload) {
            if (!mounted) return;

            _handleReservationStatusChange(payload);

            // Mantém o histórico sincronizado com o Supabase.
            unawaited(fetchReservations());
          },
        )
        .subscribe();
  }

  Future<void> _removeRealtimeSubscription() async {
    final channel = _reservationsChannel;
    _reservationsChannel = null;

    if (channel != null) {
      await _dbService.client.removeChannel(channel);
    }
  }

  Future<ReservationModel> addReservation({
    required String medicineId,
    required String pharmacyId,
    required bool prescriptionUploaded,
    String? prescriptionPath,
  }) async {
    final userId = _userId;

    if (!_authInitialized || userId == null || userId.isEmpty) {
      throw Exception(
        'Inicia sessão para poderes efectuar uma reserva.',
      );
    }

    final newReservation = await _dbService.createReservation(
      userId: userId,
      medicineId: medicineId,
      pharmacyId: pharmacyId,
      prescriptionUploaded: prescriptionUploaded,
      prescriptionPath: prescriptionPath,
    );

    if (!mounted) return newReservation;

    _knownStatuses[newReservation.id] =
        _normalizeStatus(newReservation.status);

    state = [
      newReservation,
      ...state.where((item) => item.id != newReservation.id),
    ];

    return newReservation;
  }

  Future<ReservationModel> confirmarPagamentoComoCliente({
    required String reservationId,
  }) async {
    final userId = _userId;

    if (!_authInitialized || userId == null || userId.isEmpty) {
      throw Exception(
        'Inicia sessão para confirmares a compra.',
      );
    }

    final updatedReservation =
        await _dbService.clienteConfirmarPagamento(
      reservationId: reservationId,
    );

    if (!mounted) return updatedReservation;

    _knownStatuses[reservationId] =
        _normalizeStatus(updatedReservation.status);

    state = state.map((reservation) {
      return reservation.id == reservationId
          ? updatedReservation
          : reservation;
    }).toList();

    return updatedReservation;
  }

  void cancelReservation(String id) {
    throw UnsupportedError(
      'O cancelamento de reservas ainda não está implementado no Supabase.',
    );
  }

  void markReservationReviewed(
    String reservationId,
    double rating,
  ) {
    state = state.map((reservation) {
      if (reservation.id == reservationId) {
        return reservation.copyWith(
          isReviewed: true,
          reviewRating: rating,
        );
      }

      return reservation;
    }).toList();
  }

  @override
  void dispose() {
    unawaited(_removeRealtimeSubscription());
    super.dispose();
  }
}

final reservationsLoadStateProvider =
    StateProvider<ReservationsLoadState>(
  (ref) => const ReservationsLoadState(),
);

final reservationStatusNotificationProvider =
    StateProvider<ReservationStatusNotification?>(
  (ref) => null,
);

final reservationsProvider =
    StateNotifierProvider<ReservationsNotifier, List<ReservationModel>>(
  (ref) {
    final dbService = ref.watch(supabaseDatabaseServiceProvider);

    // Observar apenas o ID e a conclusão da inicialização.
    // Alterações de isLoading durante login ou outras operações
    // não devem reconstruir desnecessariamente este provider.
    final userId = ref.watch(
      authProvider.select((authState) => authState.user?.id),
    );

    final authInitialized = ref.watch(
      authProvider.select((authState) => authState.isInitialized),
    );

    final loadStateController =
        ref.read(reservationsLoadStateProvider.notifier);

    final notificationController =
        ref.read(reservationStatusNotificationProvider.notifier);

    return ReservationsNotifier(
      dbService,
      userId,
      authInitialized,
      (value) {
        loadStateController.state = value;
      },
      (notification) {
        notificationController.state = notification;
      },
    );
  },
);
