
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/supabase_database_service.dart';
import '../../../pharmacies/domain/pharmacy_model.dart';
import '../../../pharmacies/domain/pharmacy_payment_model.dart';

class PharmacySalesSummary {
  final String pharmacyId;
  final int confirmedSales;
  final double confirmedValueKz;

  const PharmacySalesSummary({
    required this.pharmacyId,
    required this.confirmedSales,
    required this.confirmedValueKz,
  });
}

class AdminSubscriptionState {
  final List<PharmacyModel> pharmacies;
  final List<PharmacyPaymentModel> payments;
  final Map<String, dynamic> indicators;
  final Map<String, PharmacySalesSummary> salesByPharmacy;
  final int? expiredReservationsCount;
  final bool isLoading;
  final String? error;
  final String? salesError;
  final String? expiredReservationsError;

  AdminSubscriptionState({
    this.pharmacies = const [],
    this.payments = const [],
    this.indicators = const {},
    this.salesByPharmacy = const {},
    this.expiredReservationsCount,
    this.isLoading = false,
    this.error,
    this.salesError,
    this.expiredReservationsError,
  });

  AdminSubscriptionState copyWith({
    List<PharmacyModel>? pharmacies,
    List<PharmacyPaymentModel>? payments,
    Map<String, dynamic>? indicators,
    Map<String, PharmacySalesSummary>? salesByPharmacy,
    int? expiredReservationsCount,
    bool? isLoading,
    String? error,
    String? salesError,
    String? expiredReservationsError,
    bool clearError = false,
    bool clearSalesError = false,
    bool clearExpiredReservationsError = false,
    bool clearExpiredReservationsCount = false,
  }) {
    return AdminSubscriptionState(
      pharmacies: pharmacies ?? this.pharmacies,
      payments: payments ?? this.payments,
      indicators: indicators ?? this.indicators,
      salesByPharmacy: salesByPharmacy ?? this.salesByPharmacy,
      expiredReservationsCount: clearExpiredReservationsCount
          ? null
          : expiredReservationsCount ?? this.expiredReservationsCount,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      salesError:
          clearSalesError ? null : (salesError ?? this.salesError),
      expiredReservationsError: clearExpiredReservationsError
          ? null
          : expiredReservationsError ?? this.expiredReservationsError,
    );
  }

  int get totalPharmacies => _indicatorInt(
        'total_farmacias',
        fallback: pharmacies.length,
      );

  int get totalCustomers => _indicatorInt('total_clientes');

  int get totalReservations => _indicatorInt('total_reservas');

  int get customersWithConfirmedPayment =>
      _indicatorInt('clientes_com_pagamento_confirmado');

  int get confirmedPaymentsCount =>
      _indicatorInt('reservas_com_pagamento_confirmado');

  double get confirmedPaymentsValue =>
      _indicatorDouble('valor_pagamentos_confirmados_kwanza');

  int get totalConfirmedSales => salesByPharmacy.values.fold(
        0,
        (total, item) => total + item.confirmedSales,
      );

  double get totalConfirmedSalesValue =>
      salesByPharmacy.values.fold(
        0.0,
        (total, item) => total + item.confirmedValueKz,
      );

  PharmacySalesSummary salesForPharmacy(String pharmacyId) {
    return salesByPharmacy[pharmacyId] ??
        PharmacySalesSummary(
          pharmacyId: pharmacyId,
          confirmedSales: 0,
          confirmedValueKz: 0,
        );
  }

  int get activeCount => _indicatorInt(
        'farmacias_activas',
        fallback: pharmacies
            .where((p) => p.subscriptionStatus == 'active')
            .length,
      );

  int get trialCount => _indicatorInt(
        'farmacias_trial',
        fallback: pharmacies
            .where((p) => p.subscriptionStatus == 'trial')
            .length,
      );

  int get expiredCount => _indicatorInt(
        'farmacias_expiradas',
        fallback: pharmacies
            .where((p) => p.subscriptionStatus == 'expired')
            .length,
      );

  int get blockedCount => _indicatorInt(
        'farmacias_bloqueadas',
        fallback: pharmacies
            .where((p) => p.subscriptionStatus == 'blocked')
            .length,
      );

  int get pendingPaymentsCount =>
      payments.where((p) => p.status == 'pending').length;

  int _indicatorInt(String key, {int fallback = 0}) {
    final value = indicators[key];

    if (value is num) return value.toInt();

    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  double _indicatorDouble(String key) {
    final value = indicators[key];

    if (value is num) return value.toDouble();

    return double.tryParse(value?.toString() ?? '') ?? 0.0;
  }
}

class AdminSubscriptionNotifier
    extends StateNotifier<AdminSubscriptionState> {
  final SupabaseDatabaseService _dbService;

  static const int _salesPageSize = 500;

  AdminSubscriptionNotifier(this._dbService)
      : super(AdminSubscriptionState(isLoading: true)) {
    loadAdminData();
  }

  Future<void> loadAdminData() async {
    await _reloadAdminData();
  }

  Map<String, dynamic> _parseIndicators(dynamic result) {
    if (result is Map) {
      return Map<String, dynamic>.from(result);
    }

    if (result is List && result.length == 1 && result.first is Map) {
      return Map<String, dynamic>.from(result.first as Map);
    }

    throw Exception(
      'O Supabase devolveu um formato inesperado para os indicadores.',
    );
  }

  Future<int> _getExpiredReservationsCount() async {
    final count = await _dbService.client
        .from('reservas')
        .count(CountOption.exact)
        .eq('status', 'Expirada');

    return count;
  }

  Future<Map<String, PharmacySalesSummary>>
      _getConfirmedSalesByPharmacy() async {
    final groupedSales = <String, PharmacySalesSummary>{};

    var offset = 0;

    while (true) {
      final rows = await _dbService.client
          .from('reservas')
          .select('farmacia_id, preco_kwanza')
          .eq('status', 'Levantada')
          .not('cliente_confirmou_pagamento_em', 'is', null)
          .not('farmacia_confirmou_pagamento_em', 'is', null)
          .range(offset, offset + _salesPageSize - 1);

      for (final row in rows) {
        final pharmacyId = row['farmacia_id']?.toString();

        if (pharmacyId == null || pharmacyId.trim().isEmpty) {
          continue;
        }

        final priceValue = row['preco_kwanza'];

        final price = priceValue is num
            ? priceValue.toDouble()
            : double.tryParse(priceValue?.toString() ?? '') ?? 0.0;

        final previous = groupedSales[pharmacyId];

        groupedSales[pharmacyId] = PharmacySalesSummary(
          pharmacyId: pharmacyId,
          confirmedSales: (previous?.confirmedSales ?? 0) + 1,
          confirmedValueKz:
              (previous?.confirmedValueKz ?? 0.0) + price,
        );
      }

      if (rows.length < _salesPageSize) {
        break;
      }

      offset += _salesPageSize;
    }

    return groupedSales;
  }

  Future<bool> _reloadAdminData({
    String? completedOperation,
  }) async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearSalesError: true,
      clearExpiredReservationsError: true,
      clearExpiredReservationsCount: true,
      salesByPharmacy: const {},
    );

    String? pharmacyError;
    String? paymentError;
    String? indicatorError;
    String? salesError;
    String? expiredReservationsError;

    // 1. Carregar farmácias.
    try {
      final pharmList = await _dbService.getPharmacies();

      state = state.copyWith(
        pharmacies: pharmList,
      );
    } catch (e) {
      pharmacyError =
          'Não foi possível carregar as farmácias: $e';
    }

    // 2. Carregar pagamentos de subscrições.
    try {
      final payList = await _dbService.getAllPharmacyPayments();

      state = state.copyWith(
        payments: payList,
      );
    } on UnsupportedError catch (e) {
      paymentError =
          'Os pagamentos de subscrições ainda não estão implementados: $e';
    } catch (e) {
      paymentError =
          'Os pagamentos de subscrições não estão disponíveis: $e';
    }

    // 3. Carregar indicadores administrativos.
    try {
      final result = await _dbService.client.rpc(
        'farclik_obter_indicadores_admin',
      );

      final parsedIndicators = _parseIndicators(result);

      state = state.copyWith(
        indicators: parsedIndicators,
      );
    } catch (e) {
      indicatorError =
          'Não foi possível carregar os indicadores: $e';
    }

    // 4. Contar exactamente as reservas expiradas.
    // Consulta exclusivamente de leitura.
    try {
      final expiredCount = await _getExpiredReservationsCount();

      state = state.copyWith(
        expiredReservationsCount: expiredCount,
        clearExpiredReservationsError: true,
      );
    } catch (e) {
      expiredReservationsError =
          'Não foi possível carregar o total de reservas expiradas: $e';

      state = state.copyWith(
        expiredReservationsError: expiredReservationsError,
        clearExpiredReservationsCount: true,
      );
    }

    // 5. Carregar vendas confirmadas por farmácia.
    // Apenas reservas levantadas e confirmadas pelas duas partes.
    // A consulta é paginada para evitar omissões por limite da API.
    try {
      final groupedSales =
          await _getConfirmedSalesByPharmacy();

      state = state.copyWith(
        salesByPharmacy: groupedSales,
        clearSalesError: true,
      );
    } catch (e) {
      salesError =
          'Não foi possível carregar as vendas confirmadas por farmácia: $e';

      state = state.copyWith(
        salesError: salesError,
        salesByPharmacy: const {},
      );
    }

    final errors = <String>[
      if (pharmacyError != null) pharmacyError,
      if (paymentError != null) paymentError,
      if (indicatorError != null) indicatorError,
      if (expiredReservationsError != null)
        expiredReservationsError,
      if (salesError != null) salesError,
    ];

    String? finalError;

    if (errors.isNotEmpty) {
      final details = errors.join('\n');

      if (completedOperation != null) {
        finalError =
            '$completedOperation foi concluída, mas alguns dados '
            'não puderam ser actualizados:\n$details';
      } else {
        finalError = details;
      }
    }

    state = state.copyWith(
      isLoading: false,
      error: finalError,
      clearError: finalError == null,
    );

    return errors.isEmpty;
  }

  Future<bool> approvePayment(
    String paymentId,
    String pharmacyId,
    int months,
  ) async {
    state = state.copyWith(clearError: true);

    try {
      await _dbService.approvePharmacyPayment(
        paymentId: paymentId,
        pharmacyId: pharmacyId,
        periodMonths: months,
      );

      // A aprovação já foi concluída no servidor.
      // Uma falha de actualização dos indicadores não anula a operação.
      await _reloadAdminData(
        completedOperation: 'A aprovação do pagamento',
      );

      return true;
    } on UnsupportedError catch (e) {
      state = state.copyWith(
        error:
            'A aprovação de pagamentos ainda não está disponível: $e',
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        error: 'Não foi possível aprovar o pagamento: $e',
      );
      return false;
    }
  }

  Future<bool> rejectPayment(
    String paymentId,
    String? reason,
  ) async {
    state = state.copyWith(clearError: true);

    try {
      await _dbService.rejectPharmacyPayment(
        paymentId,
        reason,
      );

      await _reloadAdminData(
        completedOperation: 'A rejeição do pagamento',
      );

      return true;
    } on UnsupportedError catch (e) {
      state = state.copyWith(
        error:
            'A rejeição de pagamentos ainda não está disponível: $e',
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        error: 'Não foi possível rejeitar o pagamento: $e',
      );
      return false;
    }
  }

  Future<bool> setPharmacyStatus(
    String pharmacyId,
    String status, {
    DateTime? customDueDate,
  }) async {
    state = state.copyWith(clearError: true);

    try {
      await _dbService.updatePharmacySubscription(
        pharmacyId: pharmacyId,
        status: status,
        nextDueDate: customDueDate,
      );

      await _reloadAdminData(
        completedOperation: 'A alteração da subscrição',
      );

      return true;
    } on UnsupportedError catch (e) {
      state = state.copyWith(
        error:
            'A alteração de subscrições ainda não está disponível: $e',
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        error: 'Não foi possível alterar a subscrição: $e',
      );
      return false;
    }
  }
}

final adminSubscriptionProvider = StateNotifierProvider<
    AdminSubscriptionNotifier, AdminSubscriptionState>((ref) {
  final dbService = ref.watch(supabaseDatabaseServiceProvider);

  return AdminSubscriptionNotifier(dbService);
});
