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

class PopularMedicineSummary {
  final String medicineId;
  final String medicineName;
  final int reservationCount;

  const PopularMedicineSummary({
    required this.medicineId,
    required this.medicineName,
    required this.reservationCount,
  });
}

class PlatformPeriodSummary {
  final int reservations;
  final int confirmedSales;
  final double confirmedSalesValueKz;

  const PlatformPeriodSummary({
    this.reservations = 0,
    this.confirmedSales = 0,
    this.confirmedSalesValueKz = 0,
  });
}

class AdminSubscriptionState {
  final List<PharmacyModel> pharmacies;
  final List<PharmacyPaymentModel> payments;
  final Map<String, dynamic> indicators;
  final Map<String, PharmacySalesSummary> salesByPharmacy;
  final List<PopularMedicineSummary> popularMedicines;
  final Map<String, PlatformPeriodSummary> periodicStats;
  final int? expiredReservationsCount;
  final bool isLoading;
  final String? error;
  final String? salesError;
  final String? expiredReservationsError;
  final String? popularMedicinesError;
  final String? periodicStatsError;

  AdminSubscriptionState({
    this.pharmacies = const [],
    this.payments = const [],
    this.indicators = const {},
    this.salesByPharmacy = const {},
    this.popularMedicines = const [],
    this.periodicStats = const {},
    this.expiredReservationsCount,
    this.isLoading = false,
    this.error,
    this.salesError,
    this.expiredReservationsError,
    this.popularMedicinesError,
    this.periodicStatsError,
  });

  AdminSubscriptionState copyWith({
    List<PharmacyModel>? pharmacies,
    List<PharmacyPaymentModel>? payments,
    Map<String, dynamic>? indicators,
    Map<String, PharmacySalesSummary>? salesByPharmacy,
    List<PopularMedicineSummary>? popularMedicines,
    Map<String, PlatformPeriodSummary>? periodicStats,
    int? expiredReservationsCount,
    bool? isLoading,
    String? error,
    String? salesError,
    String? expiredReservationsError,
    String? popularMedicinesError,
    String? periodicStatsError,
    bool clearError = false,
    bool clearSalesError = false,
    bool clearExpiredReservationsError = false,
    bool clearExpiredReservationsCount = false,
    bool clearPopularMedicinesError = false,
    bool clearPeriodicStatsError = false,
  }) {
    return AdminSubscriptionState(
      pharmacies: pharmacies ?? this.pharmacies,
      payments: payments ?? this.payments,
      indicators: indicators ?? this.indicators,
      salesByPharmacy: salesByPharmacy ?? this.salesByPharmacy,
      popularMedicines: popularMedicines ?? this.popularMedicines,
      periodicStats: periodicStats ?? this.periodicStats,
      expiredReservationsCount: clearExpiredReservationsCount
          ? null
          : expiredReservationsCount ?? this.expiredReservationsCount,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      salesError: clearSalesError ? null : (salesError ?? this.salesError),
      expiredReservationsError: clearExpiredReservationsError
          ? null
          : expiredReservationsError ?? this.expiredReservationsError,
      popularMedicinesError: clearPopularMedicinesError
          ? null
          : popularMedicinesError ?? this.popularMedicinesError,
      periodicStatsError: clearPeriodicStatsError
          ? null
          : periodicStatsError ?? this.periodicStatsError,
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

  PopularMedicineSummary? get mostPopularMedicine =>
      popularMedicines.isEmpty ? null : popularMedicines.first;

  PlatformPeriodSummary get dailyStats =>
      periodicStats['daily'] ?? const PlatformPeriodSummary();

  PlatformPeriodSummary get weeklyStats =>
      periodicStats['weekly'] ?? const PlatformPeriodSummary();

  PlatformPeriodSummary get monthlyStats =>
      periodicStats['monthly'] ?? const PlatformPeriodSummary();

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

  DateTime? _parseDate(dynamic value) {
    if (value == null) return null;

    final text = value.toString().trim();
    if (text.isEmpty) return null;

    return DateTime.tryParse(text)?.toLocal();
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
          .not('qr_validado_em', 'is', null)
          .order('criado_em', ascending: true)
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

      if (rows.length < _salesPageSize) break;

      offset += _salesPageSize;
    }

    return groupedSales;
  }

  Future<List<PopularMedicineSummary>>
      _getMostPopularMedicines() async {
    final groupedMedicines = <String, PopularMedicineSummary>{};

    var offset = 0;

    while (true) {
      final rows = await _dbService.client
          .from('reservas')
          .select('medicamento_id, medicamentos(nome_medicamento)')
          .not('medicamento_id', 'is', null)
          .order('criado_em', ascending: true)
          .range(offset, offset + _salesPageSize - 1);

      for (final row in rows) {
        final medicineId =
            row['medicamento_id']?.toString().trim() ?? '';

        if (medicineId.isEmpty) continue;

        final relation = row['medicamentos'];
        String medicineName = 'Medicamento sem nome';

        if (relation is Map) {
          medicineName =
              relation['nome_medicamento']?.toString().trim() ??
                  medicineName;
        } else if (relation is List && relation.isNotEmpty) {
          final first = relation.first;

          if (first is Map) {
            medicineName =
                first['nome_medicamento']?.toString().trim() ??
                    medicineName;
          }
        }

        if (medicineName.isEmpty) {
          medicineName = 'Medicamento sem nome';
        }

        final previous = groupedMedicines[medicineId];

        groupedMedicines[medicineId] = PopularMedicineSummary(
          medicineId: medicineId,
          medicineName: medicineName,
          reservationCount: (previous?.reservationCount ?? 0) + 1,
        );
      }

      if (rows.length < _salesPageSize) break;

      offset += _salesPageSize;
    }

    final result = groupedMedicines.values.toList();

    result.sort((a, b) {
      final countComparison =
          b.reservationCount.compareTo(a.reservationCount);

      if (countComparison != 0) return countComparison;

      return a.medicineName.toLowerCase().compareTo(
            b.medicineName.toLowerCase(),
          );
    });

    return result;
  }

  Future<Map<String, PlatformPeriodSummary>>
      _getPeriodicPlatformStats() async {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = todayStart.subtract(const Duration(days: 6));
    final monthStart = DateTime(now.year, now.month, 1);

    var dailyReservations = 0;
    var weeklyReservations = 0;
    var monthlyReservations = 0;

    var dailySales = 0;
    var weeklySales = 0;
    var monthlySales = 0;

    var dailySalesValue = 0.0;
    var weeklySalesValue = 0.0;
    var monthlySalesValue = 0.0;

    var offset = 0;

    while (true) {
      final rows = await _dbService.client
          .from('reservas')
          .select(
            'status, criado_em, preco_kwanza, '
            'cliente_confirmou_pagamento_em, '
            'farmacia_confirmou_pagamento_em, '
            'qr_validado_em',
          )
          .order('criado_em', ascending: true)
          .range(offset, offset + _salesPageSize - 1);

      for (final row in rows) {
        final createdAt = _parseDate(row['criado_em']);

        if (createdAt != null) {
          if (!createdAt.isBefore(todayStart) &&
              !createdAt.isAfter(now)) {
            dailyReservations++;
          }

          if (!createdAt.isBefore(weekStart) &&
              !createdAt.isAfter(now)) {
            weeklyReservations++;
          }

          if (!createdAt.isBefore(monthStart) &&
              !createdAt.isAfter(now)) {
            monthlyReservations++;
          }
        }

        final isCompleted = row['status'] == 'Levantada';
        if (!isCompleted) continue;

        final clientConfirmation =
            _parseDate(row['cliente_confirmou_pagamento_em']);
        final pharmacyConfirmation =
            _parseDate(row['farmacia_confirmou_pagamento_em']);
        final qrValidation =
            _parseDate(row['qr_validado_em']);

        if (clientConfirmation == null ||
            pharmacyConfirmation == null ||
            qrValidation == null) {
          continue;
        }

        // A venda só é contabilizada quando existem as três validações.
        // A data considerada é a mais recente das três.
        var completedAt = clientConfirmation;

        if (pharmacyConfirmation.isAfter(completedAt)) {
          completedAt = pharmacyConfirmation;
        }

        if (qrValidation.isAfter(completedAt)) {
          completedAt = qrValidation;
        }

        final priceValue = row['preco_kwanza'];
        final price = priceValue is num
            ? priceValue.toDouble()
            : double.tryParse(priceValue?.toString() ?? '') ?? 0.0;

        if (!completedAt.isAfter(now)) {
          if (!completedAt.isBefore(todayStart)) {
            dailySales++;
            dailySalesValue += price;
          }

          if (!completedAt.isBefore(weekStart)) {
            weeklySales++;
            weeklySalesValue += price;
          }

          if (!completedAt.isBefore(monthStart)) {
            monthlySales++;
            monthlySalesValue += price;
          }
        }
      }

      if (rows.length < _salesPageSize) break;

      offset += _salesPageSize;
    }

    return {
      'daily': PlatformPeriodSummary(
        reservations: dailyReservations,
        confirmedSales: dailySales,
        confirmedSalesValueKz: dailySalesValue,
      ),
      'weekly': PlatformPeriodSummary(
        reservations: weeklyReservations,
        confirmedSales: weeklySales,
        confirmedSalesValueKz: weeklySalesValue,
      ),
      'monthly': PlatformPeriodSummary(
        reservations: monthlyReservations,
        confirmedSales: monthlySales,
        confirmedSalesValueKz: monthlySalesValue,
      ),
    };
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
      clearPopularMedicinesError: true,
      clearPeriodicStatsError: true,
      salesByPharmacy: const {},
      popularMedicines: const [],
      periodicStats: const {},
    );

    String? pharmacyError;
    String? paymentError;
    String? indicatorError;
    String? salesError;
    String? expiredReservationsError;
    String? popularMedicinesError;
    String? periodicStatsError;

    try {
      final pharmList = await _dbService.getPharmacies();
      state = state.copyWith(pharmacies: pharmList);
    } catch (e) {
      pharmacyError = 'Não foi possível carregar as farmácias: $e';
    }

    try {
      final payList = await _dbService.getAllPharmacyPayments();
      state = state.copyWith(payments: payList);
    } on UnsupportedError catch (e) {
      paymentError =
          'Os pagamentos de subscrições ainda não estão implementados: $e';
    } catch (e) {
      paymentError =
          'Os pagamentos de subscrições não estão disponíveis: $e';
    }

    try {
      final result = await _dbService.client.rpc(
        'farclik_obter_indicadores_admin',
      );

      state = state.copyWith(
        indicators: _parseIndicators(result),
      );
    } catch (e) {
      indicatorError = 'Não foi possível carregar os indicadores: $e';
    }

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

    try {
      final groupedSales = await _getConfirmedSalesByPharmacy();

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

    try {
      final popularMedicines = await _getMostPopularMedicines();

      state = state.copyWith(
        popularMedicines: popularMedicines,
        clearPopularMedicinesError: true,
      );
    } catch (e) {
      popularMedicinesError =
          'Não foi possível carregar os medicamentos mais procurados: $e';

      state = state.copyWith(
        popularMedicines: const [],
        popularMedicinesError: popularMedicinesError,
      );
    }

    try {
      final periodicStats = await _getPeriodicPlatformStats();

      state = state.copyWith(
        periodicStats: periodicStats,
        clearPeriodicStatsError: true,
      );
    } catch (e) {
      periodicStatsError =
          'Não foi possível carregar as estatísticas por período: $e';

      state = state.copyWith(
        periodicStats: const {},
        periodicStatsError: periodicStatsError,
      );
    }

    final errors = <String>[
      if (pharmacyError != null) pharmacyError,
      if (paymentError != null) paymentError,
      if (indicatorError != null) indicatorError,
      if (expiredReservationsError != null) expiredReservationsError,
      if (salesError != null) salesError,
      if (popularMedicinesError != null) popularMedicinesError,
      if (periodicStatsError != null) periodicStatsError,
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

      await _reloadAdminData(
        completedOperation: 'A aprovação do pagamento',
      );

      return true;
    } on UnsupportedError catch (e) {
      state = state.copyWith(
        error: 'A aprovação de pagamentos ainda não está disponível: $e',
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
        error: 'A rejeição de pagamentos ainda não está disponível: $e',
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
        error: 'A alteração de subscrições ainda não está disponível: $e',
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
