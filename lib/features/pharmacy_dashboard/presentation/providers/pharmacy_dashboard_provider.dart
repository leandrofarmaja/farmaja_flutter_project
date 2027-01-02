import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/supabase_database_service.dart';
import '../../../../core/services/pharmacy_notification_service.dart';
import '../../../../core/services/reservation_sound_service.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../medicines/domain/medicine_model.dart';
import '../../../pharmacies/domain/pharmacy_model.dart';
import '../../../pharmacies/domain/pharmacy_payment_model.dart';
import '../../../reservations/domain/reservation_model.dart';
import '../../../prescriptions/domain/prescription_model.dart';

class PharmacyDashboardState {
  final List<MedicineModel> medicines;
  final List<ReservationModel> reservations;
  final List<PrescriptionModel> prescriptions;
  final List<PharmacyPaymentModel> payments;
  final PharmacyModel? pharmacyDetails;
  final bool isLoading;
  final String? error;
  final String? activePharmacyName;
  final int unreadReservationsCount;
  final bool reservationsLoadFailed;

  PharmacyDashboardState({
    this.medicines = const [],
    this.reservations = const [],
    this.prescriptions = const [],
    this.payments = const [],
    this.pharmacyDetails,
    this.isLoading = false,
    this.error,
    this.activePharmacyName,
    this.unreadReservationsCount = 0,
    this.reservationsLoadFailed = false,
  });

  PharmacyDashboardState copyWith({
    List<MedicineModel>? medicines,
    List<ReservationModel>? reservations,
    List<PrescriptionModel>? prescriptions,
    List<PharmacyPaymentModel>? payments,
    PharmacyModel? pharmacyDetails,
    bool? isLoading,
    String? error,
    bool clearError = false,
    String? activePharmacyName,
    int? unreadReservationsCount,
    bool? reservationsLoadFailed,
  }) {
    return PharmacyDashboardState(
      medicines: medicines ?? this.medicines,
      reservations: reservations ?? this.reservations,
      prescriptions: prescriptions ?? this.prescriptions,
      payments: payments ?? this.payments,
      pharmacyDetails: pharmacyDetails ?? this.pharmacyDetails,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : error ?? this.error,
      activePharmacyName: activePharmacyName ?? this.activePharmacyName,
      unreadReservationsCount:
          unreadReservationsCount ?? this.unreadReservationsCount,
      reservationsLoadFailed:
          reservationsLoadFailed ?? this.reservationsLoadFailed,
    );
  }

  bool get isBlockedOrExpired =>
      pharmacyDetails?.isBlockedOrExpired ?? false;

  bool get isTrialActive => pharmacyDetails?.isTrialActive ?? false;

  int get daysLeftInTrial => pharmacyDetails?.daysLeftInTrial ?? 0;

  int get daysUntilPaymentDue => pharmacyDetails?.daysUntilPaymentDue ?? 0;

  /// Venda concluída: pagamento confirmado pelas duas partes
  /// e reserva levantada.
  bool _isPaymentConfirmed(ReservationModel reservation) {
    return reservation.clienteConfirmouPagamentoEm != null &&
        reservation.farmaciaConfirmouPagamentoEm != null;
  }

  bool _isCompleted(ReservationModel reservation) {
    return _isPaymentConfirmed(reservation) &&
        reservation.status.trim().toLowerCase() == 'levantada';
  }

  bool _isActive(ReservationModel reservation) {
    final status = reservation.status.trim().toLowerCase();

    return status == 'active' ||
        status == 'pending' ||
        status == 'aguardando confirmação' ||
        status == 'aguardando confirmacao' ||
        status == 'pago';
  }

  double get totalRevenue => reservations
      .where(_isCompleted)
      .fold(0.0, (sum, r) => sum + r.totalPriceKz);

  int get completedReservationsCount =>
      reservations.where(_isCompleted).length;

  int get activeReservationsCount =>
      reservations.where(_isActive).length;

  int get pendingPrescriptionsCount =>
      prescriptions.where((p) => p.status.toLowerCase() == 'pending').length;

  int get totalStockItems =>
      medicines.fold(0, (sum, m) => sum + m.stockQuantity);
}

class PharmacyDashboardNotifier
    extends StateNotifier<PharmacyDashboardState> {
  final SupabaseDatabaseService _dbService;
  final PharmacyNotificationService _notificationService;

  final ReservationSoundService _reservationSoundService =
      const ReservationSoundService();

  final Set<String> _playedReservationNotifications = {};

  static const Duration _saveTimeout = Duration(seconds: 25);

  RealtimeChannel? _notificationChannel;
  RealtimeChannel? _reservationChannel;

  // O Realtime é a via principal. A consulta periódica funciona como
  // salvaguarda quando a ligação Realtime ou as permissões de eventos
  // não entregam uma alteração ao dispositivo.
  static const Duration _reservationPollingInterval =
      Duration(seconds: 15);
  Timer? _reservationPollingTimer;
  String? _reservationPollingPharmacyId;

  String? _subscribedPharmacyId;
  String? _subscribedReservationsPharmacyId;

  bool _refreshingReservations = false;
  bool _reservationRefreshRequested = false;
  bool _configuringReservationSubscription = false;

  // Sincroniza os dados da farmácia (incluindo a subscrição) sem
  // iniciar um carregamento geral nem interferir com reservas/pagamentos.
  bool _refreshingPharmacyDetails = false;
  bool _pharmacyDetailsRefreshRequested = false;

  // Só a consulta de reservas mais recente pode actualizar o estado.
  int _reservationRequestId = 0;

  // Serializa leituras iniciadas pelo carregamento geral e pelo Realtime.
  // Evita consultas concorrentes e permite que o pedido mais recente
  // prevaleça sem perder eventos recebidos durante uma leitura.
  Future<void> _reservationReadQueue = Future<void>.value();
  Future<void>? _dashboardLoadFuture;

  // Garante que pedidos de actualização durante um carregamento
  // sejam executados depois de terminar o carregamento actual.
  bool _dashboardRefreshRequested = false;
  bool _dashboardRefreshSilent = true;

  // Impede que respostas antigas do contador substituam as mais recentes.
  int _unreadCountRequestId = 0;

  PharmacyDashboardNotifier(
    this._dbService, {
    bool autoLoad = true,
  })  : _notificationService = PharmacyNotificationService(_dbService),
        super(PharmacyDashboardState(isLoading: true)) {
    // Mantém compatibilidade com instanciações directas do notifier.
    // O provider principal aguarda a inicialização do AuthProvider.
    if (autoLoad) {
      unawaited(loadDashboardData());
    }
  }

  /// Carrega o painel.
  ///
  /// Se já existir um carregamento, regista um novo pedido
  /// para ser executado assim que o actual terminar.
  ///
  /// Com [silent] = true mantém o conteúdo visível.
  Future<void> loadDashboardData({bool silent = false}) async {
    if (!mounted) return;

    final currentLoad = _dashboardLoadFuture;

    if (currentLoad != null) {
      _dashboardRefreshRequested = true;
      _dashboardRefreshSilent =
          _dashboardRefreshSilent && silent;

      await currentLoad;

      if (!mounted) return;

      final pendingLoad = _dashboardLoadFuture;

      if (pendingLoad != null && !identical(pendingLoad, currentLoad)) {
        await pendingLoad;
      }

      return;
    }

    final completer = Completer<void>();
    _dashboardLoadFuture = completer.future;

    var nextSilent = silent;

    try {
      do {
        _dashboardRefreshRequested = false;
        _dashboardRefreshSilent = true;

        await _loadDashboardDataInternal(silent: nextSilent);

        if (!mounted) return;

        nextSilent = _dashboardRefreshSilent;
      } while (_dashboardRefreshRequested && mounted);
    } finally {
      _dashboardLoadFuture = null;

      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  Future<List<ReservationModel>> _readReservationsForPharmacy(
    String pharmacyId,
  ) async {
    final previousRead = _reservationReadQueue;
    final completer = Completer<void>();
    _reservationReadQueue = completer.future;

    try {
      await previousRead;

      final reservations =
          await _dbService.getAllReservationsForPharmacy();

      return reservations
          .where((reservation) => reservation.pharmacyId == pharmacyId)
          .toList();
    } finally {
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  Future<void> _loadDashboardDataInternal({bool silent = false}) async {
    if (!mounted) return;

    state = silent
        ? state.copyWith(clearError: true)
        : state.copyWith(isLoading: true, clearError: true);

    try {
      final pharmacy = await _dbService.getOwnedPharmacy();

      if (!mounted) return;

      if (pharmacy == null) {
        await _removeNotificationSubscription();
        await _removeReservationSubscription();

        if (!mounted) return;

        state = PharmacyDashboardState(
          isLoading: false,
          error: 'Esta conta não tem uma farmácia associada. '
              'Confirma o registo e a associação da conta no Supabase.',
        );
        return;
      }

      // Publica imediatamente a farmácia activa para que a subscrição
      // Realtime seja iniciada antes das consultas mais demoradas.
      final isSamePharmacy =
          state.pharmacyDetails?.id == pharmacy.id;

      state = state.copyWith(
        pharmacyDetails: pharmacy,
        activePharmacyName: pharmacy.name,
        medicines: isSamePharmacy ? null : [],
        reservations: isSamePharmacy ? null : [],
        prescriptions: isSamePharmacy ? null : [],
        payments: isSamePharmacy ? null : [],
        unreadReservationsCount: isSamePharmacy ? null : 0,
        reservationsLoadFailed: isSamePharmacy ? null : false,
      );

      await _configureReservationSubscription(pharmacy.id);

      if (!mounted) return;

      // Ficam a null se a consulta falhar.
      List<MedicineModel>? medicines;
      List<ReservationModel>? reservations;
      List<PrescriptionModel>? prescriptions;
      List<PharmacyPaymentModel>? payments;

      String? loadingError;

      try {
        medicines = await _dbService.getMedicines(
          pharmacyId: pharmacy.id,
        );
      } catch (e) {
        loadingError = 'Não foi possível carregar os medicamentos: $e';
      }

      final reservationRequestId = ++_reservationRequestId;

      try {
        reservations = await _readReservationsForPharmacy(pharmacy.id);
      } catch (e) {
        if (reservationRequestId == _reservationRequestId) {
          loadingError =
              '${loadingError == null ? '' : '$loadingError\n'}'
              'Não foi possível carregar as reservas: $e';
        }
      }

      try {
        prescriptions = await _dbService.getPrescriptionsForPharmacy();
      } on UnsupportedError {
        // Fica a null: mantém as receitas desta farmácia.
      } catch (e) {
        loadingError =
            '${loadingError == null ? '' : '$loadingError\n'}'
            'Não foi possível carregar as receitas: $e';
      }

      try {
        payments = await _dbService.getOwnedPharmacyPayments();
      } catch (e) {
        loadingError =
            '${loadingError == null ? '' : '$loadingError\n'}'
            'Não foi possível carregar o histórico de pagamentos: $e';
      }

      if (!mounted) return;

      final reservationRequestIsCurrent =
          reservationRequestId == _reservationRequestId;

      // Verificado no momento da escrita: se uma consulta falhar,
      // só se mantêm dados desta mesma farmácia.
      final currentPharmacyIsSame =
          state.pharmacyDetails?.id == pharmacy.id;

      state = state.copyWith(
        pharmacyDetails: pharmacy,
        activePharmacyName: pharmacy.name,
        medicines: medicines ?? (currentPharmacyIsSame ? state.medicines : []),
        reservations: reservationRequestIsCurrent && reservations != null
            ? reservations
            : (currentPharmacyIsSame ? state.reservations : []),
        prescriptions:
            prescriptions ?? (currentPharmacyIsSame ? state.prescriptions : []),
        payments: payments ?? (currentPharmacyIsSame ? state.payments : []),
        reservationsLoadFailed: reservationRequestIsCurrent
            ? reservations == null
            : state.reservationsLoadFailed,
        isLoading: false,
        error: loadingError,
        clearError: loadingError == null,
      );

      await _configureNotificationSubscription(pharmacy.id);
    } catch (e) {
      if (!mounted) return;

      state = state.copyWith(
        isLoading: false,
        error: 'Erro ao carregar o painel da farmácia: $e',
      );
    }
  }

  Future<void> _configureReservationSubscription(
    String pharmacyId,
  ) async {
    if (!mounted || pharmacyId.isEmpty) return;
    if (state.pharmacyDetails?.id != pharmacyId) return;
    if (_configuringReservationSubscription) return;

    _configuringReservationSubscription = true;
    try {
      await _configureReservationSubscriptionInternal(pharmacyId);
    } finally {
      _configuringReservationSubscription = false;
    }
  }

  Future<void> _configureReservationSubscriptionInternal(
    String pharmacyId,
  ) async {
    if (!mounted) return;
    if (state.pharmacyDetails?.id != pharmacyId) return;

    // Mantém uma sincronização de segurança mesmo quando o canal já existe
    // ou quando o servidor não entrega eventos Realtime.
    _startReservationPolling(pharmacyId);

    if (_subscribedReservationsPharmacyId == pharmacyId &&
        _reservationChannel != null) {
      return;
    }

    await _removeReservationChannelOnly();

    if (!mounted) return;
    if (state.pharmacyDetails?.id != pharmacyId) return;

    try {
      if (state.pharmacyDetails?.id != pharmacyId) return;

      final channel = _dbService.client
          .channel('farclik-reservations-$pharmacyId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'reservas',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'farmacia_id',
              value: pharmacyId,
            ),
            callback: (PostgresChangePayload payload) {
              if (!mounted) return;
              if (state.pharmacyDetails?.id != pharmacyId) return;

              unawaited(_refreshPharmacyReservations(pharmacyId));
            },
          );

      _reservationChannel = channel;
      _subscribedReservationsPharmacyId = pharmacyId;

      channel.subscribe((
        RealtimeSubscribeStatus status, [
        Object? error,
      ]) {
        // Ignora notificações tardias de um canal que já foi substituído.
        if (!mounted || !identical(_reservationChannel, channel)) return;
        if (state.pharmacyDetails?.id != pharmacyId) return;

        if (status == RealtimeSubscribeStatus.subscribed) {
          // Faz uma leitura de reconciliação assim que o servidor confirma
          // a subscrição, evitando depender apenas de eventos futuros.
          unawaited(_refreshPharmacyReservations(pharmacyId));
          return;
        }

        if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.closed) {
          _reservationChannel = null;
          _subscribedReservationsPharmacyId = null;

          state = state.copyWith(
            error: 'A ligação em tempo real das reservas foi interrompida. '
                'As reservas serão novamente sincronizadas quando o painel '
                'voltar a carregar.'
                '${error == null ? '' : ' Detalhe: $error'}',
          );

          // Liberta o canal com falha. Não cria ciclos de reconexão
          // automáticos que possam duplicar subscrições.
          unawaited(_dbService.client.removeChannel(channel));
        }
      });
    } catch (e) {
      if (!mounted) return;

      _reservationChannel = null;
      _subscribedReservationsPharmacyId = null;

      state = state.copyWith(
        error: 'Não foi possível activar a actualização em tempo real '
            'das reservas: $e',
      );
    }
  }

  Future<void> _refreshPharmacyReservations(
    String pharmacyId,
  ) async {
    if (!mounted) return;
    if (state.pharmacyDetails?.id != pharmacyId) return;

    if (_refreshingReservations) {
      _reservationRefreshRequested = true;
      return;
    }

    _refreshingReservations = true;

    try {
      do {
        _reservationRefreshRequested = false;

        final requestId = ++_reservationRequestId;

        // O try fica dentro do ciclo: uma falha não descarta
        // um pedido que tenha chegado entretanto.
        try {
          final reservations =
              await _readReservationsForPharmacy(pharmacyId);

          if (!mounted) return;
          if (state.pharmacyDetails?.id != pharmacyId) return;
          if (requestId != _reservationRequestId) continue;

          state = state.copyWith(
            reservations: reservations,
            reservationsLoadFailed: false,
          );
        } catch (e) {
          if (!mounted) return;
          if (state.pharmacyDetails?.id != pharmacyId) return;

          if (requestId == _reservationRequestId) {
            state = state.copyWith(
              error: 'Não foi possível actualizar as reservas '
                  'em tempo real: $e',
              reservationsLoadFailed: true,
            );
          }
        }
      } while (_reservationRefreshRequested && mounted);
    } finally {
      _refreshingReservations = false;
    }
  }

  void _startReservationPolling(String pharmacyId) {
    if (!mounted || pharmacyId.isEmpty) return;

    if (_reservationPollingTimer != null &&
        _reservationPollingPharmacyId == pharmacyId) {
      return;
    }

    _reservationPollingTimer?.cancel();
    _reservationPollingPharmacyId = pharmacyId;

    _reservationPollingTimer = Timer.periodic(
      _reservationPollingInterval,
      (_) {
        if (!mounted) return;
        if (state.pharmacyDetails?.id != pharmacyId) return;

        // Se o canal Realtime caiu, tenta restabelecê-lo. Enquanto isso,
        // o polling continua a reconciliar as reservas sem depender do canal.
        if (_reservationChannel == null &&
            !_configuringReservationSubscription) {
          unawaited(_configureReservationSubscription(pharmacyId));
        } else {
          unawaited(_refreshPharmacyReservations(pharmacyId));
        }
        unawaited(_refreshPharmacyDetails(pharmacyId));
      },
    );
  }

  /// Actualiza apenas os dados da farmácia, sem recarregar reservas,
  /// medicamentos ou pagamentos.
  ///
  /// A consulta é serializada: se chegar um novo pedido durante a leitura,
  /// é feita uma leitura adicional. Respostas de outra farmácia são ignoradas.
  /// Falhas são isoladas para não substituir o estado nem o erro das reservas.
  Future<void> _refreshPharmacyDetails(String pharmacyId) async {
    if (!mounted || pharmacyId.isEmpty) return;
    if (state.pharmacyDetails?.id != pharmacyId) return;

    if (_refreshingPharmacyDetails) {
      _pharmacyDetailsRefreshRequested = true;
      return;
    }

    _refreshingPharmacyDetails = true;

    try {
      do {
        _pharmacyDetailsRefreshRequested = false;

        try {
          final pharmacy = await _dbService
              .getOwnedPharmacy()
              .timeout(_saveTimeout);

          if (!mounted) return;
          if (state.pharmacyDetails?.id != pharmacyId) return;

          // Não limpar nem substituir a farmácia activa se a consulta
          // devolver null ou uma associação diferente.
          if (pharmacy == null || pharmacy.id != pharmacyId) continue;

          state = state.copyWith(
            pharmacyDetails: pharmacy,
            activePharmacyName: pharmacy.name,
          );
        } catch (_) {
          // O polling seguinte tentará novamente. Não alterar o estado
          // de reservas nem apresentar um erro transitório de subscrição.
        }
      } while (_pharmacyDetailsRefreshRequested && mounted &&
          state.pharmacyDetails?.id == pharmacyId);
    } finally {
      _refreshingPharmacyDetails = false;
      _pharmacyDetailsRefreshRequested = false;
    }
  }

  Future<void> _removeReservationChannelOnly() async {
    final channel = _reservationChannel;

    _reservationChannel = null;
    _subscribedReservationsPharmacyId = null;

    if (channel != null) {
      await _dbService.client.removeChannel(channel);
    }
  }

  Future<void> _removeReservationSubscription() async {
    _reservationPollingTimer?.cancel();
    _reservationPollingTimer = null;
    _reservationPollingPharmacyId = null;

    await _removeReservationChannelOnly();
  }

  Future<void> _configureNotificationSubscription(
    String pharmacyId,
  ) async {
    if (!mounted) return;

    if (_subscribedPharmacyId == pharmacyId &&
        _notificationChannel != null) {
      await _refreshUnreadCount(pharmacyId);
      return;
    }

    await _removeNotificationSubscription();

    if (!mounted) return;

    try {
      if (state.pharmacyDetails?.id != pharmacyId) return;

      final channel = _notificationService.subscribeToNewNotifications(
        pharmacyId: pharmacyId,
        onInsert: (PostgresChangePayload payload) {
          if (!mounted) return;
          if (state.pharmacyDetails?.id != pharmacyId) return;

          final record = payload.newRecord;
          if (record.isEmpty) return;

          final notificationKey = record['id']?.toString();

          if (notificationKey != null &&
              notificationKey.isNotEmpty &&
              _playedReservationNotifications.add(notificationKey)) {
            unawaited(
              _reservationSoundService.playNewReservation(),
            );
          }

          unawaited(_refreshUnreadCount(pharmacyId));
        },
      );

      _notificationChannel = channel;
      _subscribedPharmacyId = pharmacyId;

      if (!mounted) return;

      if (state.pharmacyDetails?.id != pharmacyId) {
        await _removeNotificationSubscription();
        return;
      }

      await _refreshUnreadCount(pharmacyId);
    } catch (e) {
      await _removeNotificationSubscription();

      if (!mounted) return;

      state = state.copyWith(
        error: 'Não foi possível activar as notificações '
            'de novas reservas: $e',
      );
    }
  }

  Future<void> _refreshUnreadCount(String pharmacyId) async {
    final requestId = ++_unreadCountRequestId;

    try {
      final count =
          await _notificationService.getUnreadCount(pharmacyId);

      if (!mounted) return;
      if (requestId != _unreadCountRequestId) return;
      if (state.pharmacyDetails?.id != pharmacyId) return;

      state = state.copyWith(
        unreadReservationsCount: count,
      );
    } catch (e) {
      if (!mounted) return;
      if (requestId != _unreadCountRequestId) return;
      if (state.pharmacyDetails?.id != pharmacyId) return;

      state = state.copyWith(
        error:
            'Não foi possível actualizar o contador de reservas: $e',
      );
    }
  }

  Future<void> markReservationNotificationsAsRead() async {
    final pharmacy = state.pharmacyDetails;

    if (pharmacy == null) return;

    try {
      await _notificationService.markAsRead(pharmacy.id);

      if (!mounted) return;

      await _refreshUnreadCount(pharmacy.id);
    } catch (e) {
      if (!mounted) return;

      state = state.copyWith(
        error:
            'Não foi possível marcar as notificações como lidas: $e',
      );
    }
  }

  Future<void> _removeNotificationSubscription() async {
    _unreadCountRequestId++;

    final channel = _notificationChannel;

    _notificationChannel = null;
    _subscribedPharmacyId = null;

    if (channel != null) {
      await _dbService.client.removeChannel(channel);
    }
  }

  @override
  void dispose() {
    unawaited(_removeNotificationSubscription());
    unawaited(_removeReservationSubscription());
    super.dispose();
  }

  Future<void> _refreshMedicinesAfterMutation() async {
    final expectedPharmacyId = state.pharmacyDetails?.id;
    if (expectedPharmacyId == null || expectedPharmacyId.isEmpty) return;

    try {
      final pharmacy = await _dbService
          .getOwnedPharmacy()
          .timeout(_saveTimeout);

      if (!mounted || pharmacy == null) return;
      if (pharmacy.id != expectedPharmacyId ||
          state.pharmacyDetails?.id != expectedPharmacyId) {
        return;
      }

      final medicines = await _dbService
          .getMedicines(pharmacyId: pharmacy.id)
          .timeout(_saveTimeout);

      if (!mounted || state.pharmacyDetails?.id != expectedPharmacyId) {
        return;
      }

      state = state.copyWith(
        pharmacyDetails: pharmacy,
        activePharmacyName: pharmacy.name,
        medicines: medicines,
        clearError: true,
      );
    } catch (e) {
      if (!mounted) return;

      state = state.copyWith(
        error:
            'A operação foi concluída, mas não foi possível '
            'actualizar a lista de medicamentos. Detalhe: $e',
      );
    }
  }

  Future<void> switchPharmacy(PharmacyModel targetPharmacy) async {
    final pharmacy = await _dbService.getOwnedPharmacy();

    if (pharmacy == null || pharmacy.id != targetPharmacy.id) {
      if (!mounted) return;

      state = state.copyWith(
        error:
            'Não podes abrir o painel de uma farmácia '
            'que não esteja associada à tua conta.',
      );
      return;
    }

    await loadDashboardData();
  }

  Future<ReservationModel> confirmarPagamentoComoFarmacia({
    required String reservationId,
  }) async {
    final pharmacy = state.pharmacyDetails;

    if (pharmacy == null) {
      throw Exception(
        'Não foi possível identificar a farmácia da conta.',
      );
    }

    final reservation = state.reservations.where(
      (item) => item.id == reservationId,
    );

    if (reservation.isEmpty ||
        reservation.first.pharmacyId != pharmacy.id) {
      throw Exception(
        'Esta reserva não pertence à farmácia associada à conta.',
      );
    }

    final updatedReservation =
        await _dbService.farmaciaConfirmarPagamento(
      reservationId: reservationId,
    );

    if (updatedReservation.id != reservationId ||
        updatedReservation.pharmacyId != pharmacy.id) {
      throw Exception(
        'O Supabase devolveu uma reserva que não corresponde à farmácia activa.',
      );
    }

    if (updatedReservation.farmaciaConfirmouPagamentoEm == null) {
      throw Exception(
        'O Supabase não confirmou a data da confirmação do pagamento pela farmácia.',
      );
    }

    if (!mounted) return updatedReservation;

    // A farmácia pode ter mudado enquanto o pedido ao Supabase decorria.
    if (state.pharmacyDetails?.id != pharmacy.id) {
      throw Exception(
        'A farmácia activa mudou durante a confirmação. '
        'Actualiza o painel antes de continuar.',
      );
    }

    state = state.copyWith(
      reservations: state.reservations.map((item) {
        return item.id == reservationId
            ? updatedReservation
            : item;
      }).toList(),
    );

    return updatedReservation;
  }

  /// Confirma a entrega física do medicamento ao cliente.
  ///
  /// Exige:
  /// - Reserva pertencente à farmácia autenticada.
  /// - Estado actual da reserva igual a Pago.
  /// - Confirmação do pagamento do cliente.
  /// - Confirmação de pagamento da farmácia.
  /// - QR Code previamente validado.
  Future<void> confirmarLevantamento(
    String reservationId,
  ) async {
    final pharmacy = state.pharmacyDetails;

    if (pharmacy == null) {
      throw Exception(
        'Não foi possível identificar a farmácia da conta.',
      );
    }

    final matchingReservations = state.reservations.where(
      (item) => item.id == reservationId,
    );

    if (matchingReservations.isEmpty) {
      throw Exception(
        'A reserva não foi encontrada no painel desta farmácia.',
      );
    }

    final reservation = matchingReservations.first;

    if (reservation.pharmacyId != pharmacy.id) {
      throw Exception(
        'Esta reserva não pertence à farmácia associada à conta.',
      );
    }

    if (reservation.status.trim().toLowerCase() != 'pago') {
      throw Exception(
        'A reserva ainda não está validada para levantamento.',
      );
    }

    if (reservation.clienteConfirmouPagamentoEm == null) {
      throw Exception('O cliente ainda não confirmou o pagamento.');
    }

    if (reservation.farmaciaConfirmouPagamentoEm == null) {
      throw Exception('A farmácia ainda não confirmou o pagamento.');
    }

    if (reservation.qrValidadoEm == null) {
      throw Exception(
        'O código QR ainda não foi validado pela farmácia.',
      );
    }

    await _dbService.confirmarLevantamento(reservationId);

    // Só há sucesso se o estado persistido for confirmado.
    final List<ReservationModel> reservations;

    try {
      reservations = (await _dbService.getAllReservationsForPharmacy())
          .where((item) => item.pharmacyId == pharmacy.id)
          .toList();
    } catch (e) {
      throw Exception(
        'O pedido foi enviado, mas não foi possível verificar o estado. '
        'Actualiza o painel antes de repetir a operação. Detalhe: $e',
      );
    }

    final confirmed = reservations.any(
      (item) =>
          item.id == reservationId &&
          item.pharmacyId == pharmacy.id &&
          item.status.trim().toLowerCase() == 'levantada' &&
          item.clienteConfirmouPagamentoEm != null &&
          item.farmaciaConfirmouPagamentoEm != null,
    );

    if (!confirmed) {
      throw Exception(
        'O Supabase não confirmou o estado Levantada. '
        'Actualiza o painel antes de repetir a operação.',
      );
    }

    if (!mounted) return;

    state = state.copyWith(
      reservations: reservations,
      reservationsLoadFailed: false,
    );

    // Actualiza o painel, incluindo medicamentos e stock. Se já houver
    // um carregamento em curso, espera pelo ciclo adicional.
    await loadDashboardData(silent: true);
  }

  Future<bool> submitPaymentProof({
    required String paymentMethod,
    required String referenceNumber,
    required int periodMonths,
    required Uint8List proofBytes,
    required String proofFileName,
    String? notes,
  }) async {
    final pharmacy = state.pharmacyDetails;

    if (pharmacy == null || pharmacy.id.trim().isEmpty) {
      if (mounted) {
        state = state.copyWith(
          error: 'Não foi possível identificar a farmácia.',
        );
      }
      return false;
    }

    final subscriptionStatus =
        pharmacy.subscriptionStatus.trim().toLowerCase();
    final renewalWindowStart =
        DateTime.now().add(const Duration(days: 10));

    if (subscriptionStatus == 'trial' &&
        pharmacy.trialEndsAt.isAfter(renewalWindowStart)) {
      state = state.copyWith(
        error: 'A renovação só fica disponível nos últimos 10 dias '
            'do período experimental.',
      );
      return false;
    }

    if (subscriptionStatus == 'active' &&
        pharmacy.paymentDueDate.isAfter(renewalWindowStart)) {
      state = state.copyWith(
        error: 'A renovação só fica disponível nos últimos 10 dias '
            'da subscrição.',
      );
      return false;
    }

    if (subscriptionStatus != 'trial' &&
        subscriptionStatus != 'active' &&
        subscriptionStatus != 'expired' &&
        subscriptionStatus != 'blocked') {
      state = state.copyWith(
        error: 'O estado actual da subscrição não permite submeter '
            'um pedido de pagamento.',
      );
      return false;
    }

    if (periodMonths != 3 && periodMonths != 6 && periodMonths != 12) {
      state = state.copyWith(
        error: 'Selecciona um plano válido de 3, 6 ou 12 meses.',
      );
      return false;
    }

    if (proofBytes.isEmpty || proofFileName.trim().isEmpty) {
      state = state.copyWith(
        error: 'Selecciona um comprovativo válido antes de continuar.',
      );
      return false;
    }

    if (paymentMethod.trim().isEmpty) {
      state = state.copyWith(
        error: 'Selecciona o método de pagamento.',
      );
      return false;
    }

    try {
      await _dbService.submitPharmacyPaymentWithProof(
        paymentMethod: paymentMethod.trim(),
        referenceNumber: referenceNumber.trim(),
        periodMonths: periodMonths,
        proofBytes: proofBytes,
        proofFileName: proofFileName.trim(),
        notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
      );

      if (!mounted) return false;

      // A gravação só é considerada submetida depois de a RPC terminar
      // com sucesso. A actualização do histórico é feita separadamente;
      // uma falha de leitura não transforma uma submissão persistida em falha.
      await loadDashboardData(silent: true);
      return true;
    } on UnsupportedError {
      if (!mounted) return false;

      state = state.copyWith(
        error:
            'O envio de comprovativos ainda não está implementado no serviço.',
      );
      return false;
    } catch (e) {
      if (!mounted) return false;

      state = state.copyWith(
        error: 'Não foi possível enviar o comprovativo: $e',
      );
      return false;
    }
  }

  Future<bool> addMedicine(
    MedicineModel medicine, {
    XFile? image,
  }) async {
    final pharmacy = state.pharmacyDetails;

    if (pharmacy == null || pharmacy.id.trim().isEmpty) {
      state = state.copyWith(
        error:
            'Não foi possível identificar a farmácia da conta. '
            'Actualiza o painel e tenta novamente.',
      );
      return false;
    }

    if (medicine.name.trim().isEmpty) {
      state = state.copyWith(
        error: 'O nome do medicamento é obrigatório.',
      );
      return false;
    }

    if (!medicine.priceKz.isFinite ||
        medicine.priceKz < 0 ||
        medicine.stockQuantity < 0) {
      state = state.copyWith(
        error:
            'O preço e o stock devem ser valores válidos e não negativos.',
      );
      return false;
    }

    final medicineForPharmacy = MedicineModel(
      id: medicine.id,
      pharmacyId: pharmacy.id,
      name: medicine.name.trim(),
      activeIngredient: medicine.activeIngredient,
      category: medicine.category,
      dosage: medicine.dosage,
      priceKz: medicine.priceKz,
      pharmacyName: pharmacy.name,
      province: medicine.province,
      district: medicine.district,
      inStock: medicine.inStock,
      stockQuantity: medicine.stockQuantity,
      requiresPrescription: medicine.requiresPrescription,
      isGeneric: medicine.isGeneric,
      genericAlternative: medicine.genericAlternative,
      description: medicine.description,
      dosageInstructions: medicine.dosageInstructions,
      pharmacyLatitude: medicine.pharmacyLatitude,
      pharmacyLongitude: medicine.pharmacyLongitude,
    );

    try {
      await _dbService
          .addMedicine(
            medicineForPharmacy,
            image: image,
          )
          .timeout(_saveTimeout);

      if (!mounted) return false;

      await _refreshMedicinesAfterMutation();

      return mounted;
    } on TimeoutException {
      if (!mounted) return false;

      state = state.copyWith(
        error:
            'A gravação excedeu 25 segundos. Verifica a ligação '
            'e o estado do Supabase antes de tentares novamente.',
      );
      return false;
    } on UnsupportedError {
      if (!mounted) return false;

      state = state.copyWith(
        error:
            'A criação de medicamentos ainda não está implementada no serviço.',
      );
      return false;
    } catch (e) {
      if (!mounted) return false;

      state = state.copyWith(
        error: 'Não foi possível adicionar o medicamento: $e',
      );
      return false;
    }
  }

  Future<bool> updateMedicine(
    MedicineModel medicine, {
    XFile? image,
  }) async {
    final pharmacy = state.pharmacyDetails;

    if (pharmacy == null) {
      state = state.copyWith(
        error: 'Não foi possível identificar a farmácia da conta.',
      );
      return false;
    }

    if (medicine.pharmacyId.trim().isEmpty ||
        medicine.pharmacyId != pharmacy.id ||
        !state.medicines.any((item) =>
            item.id == medicine.id && item.pharmacyId == pharmacy.id)) {
      state = state.copyWith(
        error:
            'Só podes editar medicamentos da farmácia associada à conta.',
      );
      return false;
    }

    try {
      await _dbService
          .updateMedicine(
            medicine,
            image: image,
          )
          .timeout(_saveTimeout);

      if (!mounted) return false;

      await _refreshMedicinesAfterMutation();

      return mounted;
    } on TimeoutException {
      if (!mounted) return false;

      state = state.copyWith(
        error:
            'A actualização excedeu 25 segundos. Verifica a ligação '
            'e o estado do Supabase antes de tentares novamente.',
      );
      return false;
    } on UnsupportedError {
      if (!mounted) return false;

      state = state.copyWith(
        error:
            'A edição de medicamentos ainda não está implementada no serviço.',
      );
      return false;
    } catch (e) {
      if (!mounted) return false;

      state = state.copyWith(
        error: 'Não foi possível actualizar o medicamento: $e',
      );
      return false;
    }
  }

  bool _ownsMedicine(String medicineId) {
    final pharmacyId = state.pharmacyDetails?.id;
    if (pharmacyId == null || pharmacyId.isEmpty || medicineId.trim().isEmpty) {
      return false;
    }

    return state.medicines.any(
      (medicine) =>
          medicine.id == medicineId && medicine.pharmacyId == pharmacyId,
    );
  }

  Future<bool> updateStock(String medicineId, int newStock) async {
    if (!_ownsMedicine(medicineId)) {
      state = state.copyWith(
        error: 'O medicamento não pertence à farmácia activa.',
      );
      return false;
    }

    if (newStock < 0) {
      state = state.copyWith(
        error: 'O stock não pode ser negativo.',
      );
      return false;
    }

    try {
      await _dbService.updateMedicineStock(
        medicineId,
        newStock,
        newStock > 0,
      );

      await loadDashboardData();
      return mounted;
    } on UnsupportedError {
      if (!mounted) return false;

      state = state.copyWith(
        error:
            'A actualização do stock ainda não está implementada no serviço.',
      );
      return false;
    } catch (e) {
      if (!mounted) return false;

      state = state.copyWith(
        error: 'Não foi possível actualizar o stock: $e',
      );
      return false;
    }
  }

  Future<bool> updatePrice(
    String medicineId,
    double newPrice,
  ) async {
    if (!_ownsMedicine(medicineId)) {
      state = state.copyWith(
        error: 'O medicamento não pertence à farmácia activa.',
      );
      return false;
    }

    if (!newPrice.isFinite || newPrice < 0) {
      state = state.copyWith(
        error: 'O preço não pode ser negativo.',
      );
      return false;
    }

    try {
      await _dbService.updateMedicinePrice(
        medicineId,
        newPrice,
      );

      await loadDashboardData();
      return mounted;
    } on UnsupportedError {
      if (!mounted) return false;

      state = state.copyWith(
        error:
            'A alteração de preços ainda não está implementada no serviço.',
      );
      return false;
    } catch (e) {
      if (!mounted) return false;

      state = state.copyWith(
        error: 'Não foi possível actualizar o preço: $e',
      );
      return false;
    }
  }

  Future<bool> deleteMedicine(String medicineId) async {
    if (!_ownsMedicine(medicineId)) {
      state = state.copyWith(
        error: 'O medicamento não pertence à farmácia activa.',
      );
      return false;
    }

    try {
      await _dbService.deleteMedicine(medicineId);

      await loadDashboardData();
      return mounted;
    } on UnsupportedError {
      if (!mounted) return false;

      state = state.copyWith(
        error:
            'A eliminação de medicamentos ainda não está implementada no serviço.',
      );
      return false;
    } catch (e) {
      if (!mounted) return false;

      state = state.copyWith(
        error: 'Não foi possível eliminar o medicamento: $e',
      );
      return false;
    }
  }

  Future<ReservationModel?> validateQrCode(String code) async {
    try {
      final normalizedCode = code.trim();

      if (normalizedCode.isEmpty) {
        throw Exception('Introduz um código de reserva válido.');
      }

      // A validação do código QR regista apenas a validação presencial.
      // Não confirma o pagamento nem altera o estado da reserva.
      // O pagamento exige confirmação independente do cliente e da farmácia.
      // O levantamento físico continua a exigir confirmação separada.
      return await _dbService.validateReservationByQrCode(
        normalizedCode,
      );
    } on UnsupportedError {
      if (!mounted) return null;

      state = state.copyWith(
        error:
            'A validação de códigos ainda não está implementada no serviço.',
      );
      return null;
    } catch (e) {
      if (!mounted) return null;

      state = state.copyWith(
        error: 'Não foi possível validar o código: $e',
      );
      return null;
    }
  }

  Future<bool> updatePrescription(
    String id,
    String status,
    String? notes,
  ) async {
    try {
      await _dbService.updatePrescriptionStatus(
        id,
        status,
        notes,
      );

      await loadDashboardData();
      return mounted;
    } on UnsupportedError {
      if (!mounted) return false;

      state = state.copyWith(
        error:
            'A actualização de receitas ainda não está implementada no serviço.',
      );
      return false;
    } catch (e) {
      if (!mounted) return false;

      state = state.copyWith(
        error: 'Não foi possível actualizar a receita: $e',
      );
      return false;
    }
  }
}

final pharmacyDashboardProvider = StateNotifierProvider<
    PharmacyDashboardNotifier, PharmacyDashboardState>((ref) {
  final dbService = ref.watch(supabaseDatabaseServiceProvider);
  final notifier = PharmacyDashboardNotifier(
    dbService,
    autoLoad: false,
  );

  String? lastRequestedUserId;

  void loadWhenPharmacyAuthIsReady(AuthState authState) {
    if (!authState.isInitialized || authState.isLoading) return;

    final authenticatedUser = authState.user;
    final role = authenticatedUser?.role.trim().toLowerCase();

    if (role != 'pharmacy' || authenticatedUser == null) {
      lastRequestedUserId = null;
      return;
    }

    // Evita recarregamentos provocados por alterações de estado do perfil
    // da mesma sessão. Uma nova conta autenticada pode iniciar novo ciclo.
    if (lastRequestedUserId == authenticatedUser.id) return;
    lastRequestedUserId = authenticatedUser.id;
    unawaited(notifier.loadDashboardData());
  }

  // Não iniciar consultas antes de o AuthNotifier concluir a recuperação
  // da sessão e validar o perfil da farmácia.
  ref.listen<AuthState>(authProvider, (previous, next) {
    loadWhenPharmacyAuthIsReady(next);
  });

  loadWhenPharmacyAuthIsReady(ref.read(authProvider));
  return notifier;
});
