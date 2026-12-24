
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

  final Map<String, String> _knownStatuses = {};

  Future<void> fetchReservations() async {
    if (!_authInitialized) return;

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

  void _upsertReservation(ReservationModel updatedReservation) {
    final index = state.indexWhere(
      (reservation) => reservation.id == updatedReservation.id,
    );

    if (index == -1) {
      state = [
        updatedReservation,
        ...state,
      ];
    } else {
      final updatedState = [...state];
      updatedState[index] = updatedReservation;
      state = updatedState;
    }

    _knownStatuses[updatedReservation.id] =
        _normalizeStatus(updatedReservation.status);

    // Se já existir uma consulta em curso, solicita outra leitura
    // para impedir que uma resposta anterior substitua estes dados.
    if (_isFetching) {
      _refreshRequested = true;
    }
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

    if (previousStatus == null) return;

    final newStatus = _normalizeStatus(newStatusValue);

    if (previousStatus == newStatus) return;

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

    _upsertReservation(newReservation);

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

    if (reservationId.trim().isEmpty) {
      throw Exception('O identificador da reserva é inválido.');
    }

    final updatedReservation =
        await _dbService.clienteConfirmarPagamento(
      reservationId: reservationId,
    );

    if (updatedReservation.id != reservationId) {
      throw Exception(
        'A confirmação foi devolvida para uma reserva diferente.',
      );
    }

    if (!mounted) return updatedReservation;

    _upsertReservation(updatedReservation);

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
