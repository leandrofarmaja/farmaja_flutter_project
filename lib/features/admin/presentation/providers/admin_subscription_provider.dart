import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/supabase_database_service.dart';
import '../../../pharmacies/domain/pharmacy_model.dart';
import '../../../pharmacies/domain/pharmacy_payment_model.dart';

class PharmacySalesSummary {
  final String pharmacyId;
  final int paidReservations;
  final int expiredReservations;
  final int pendingReservations;
  final double confirmedValueKz;

  const PharmacySalesSummary({
    required this.pharmacyId,
    this.paidReservations = 0,
    this.expiredReservations = 0,
    this.pendingReservations = 0,
    required this.confirmedValueKz,
  });

  int get confirmedSales => paidReservations;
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

  int get confirmedPaymentsCount => totalConfirmedSales;

  double get confirmedPaymentsValue => totalConfirmedSalesValue;

  // Os totais globais vêm da RPC administrativa (SECURITY DEFINER).
  // A consulta directa por farmácia permanece como fallback/detalhe.
  int get totalConfirmedSales => _indicatorInt(
        'reservas_levantadas_com_pagamento_confirmado',
        fallback: salesByPharmacy.values.fold(
          0,
          (total, item) => total + item.paidReservations,
        ),
      );

  double get totalConfirmedSalesValue => _indicatorDouble(
        'valor_vendas_levantadas_kwanza',
        fallback: salesByPharmacy.values.fold(
          0.0,
          (total, item) => total + item.confirmedValueKz,
        ),
      );

  int get pendingReservationsCount => _indicatorInt(
        'reservas_pendentes',
        fallback: salesByPharmacy.values.fold(
          0,
          (total, item) => total + item.pendingReservations,
        ),
      );

  int get totalExpiredReservations => _indicatorInt(
        'reservas_expiradas',
        fallback: expiredReservationsCount ??
            salesByPharmacy.values.fold(
              0,
              (total, item) => total + item.expiredReservations,
            ),
      );

  PharmacySalesSummary salesForPharmacy(String pharmacyId) {
    return salesByPharmacy[pharmacyId] ??
        PharmacySalesSummary(
          pharmacyId: pharmacyId,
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

  double _indicatorDouble(String key, {double fallback = 0}) {
    final value = indicators[key];

    if (value is num) return value.toDouble();

    return double.tryParse(value?.toString() ?? '') ?? fallback;
  }
}

class _PharmacySalesAccumulator {
  int paidReservations = 0;
  int expiredReservations = 0;
  int pendingReservations = 0;
  double confirmedValueKz = 0;

  PharmacySalesSummary toSummary(String pharmacyId) {
    return PharmacySalesSummary(
      pharmacyId: pharmacyId,
      paidReservations: paidReservations,
      expiredReservations: expiredReservations,
      pendingReservations: pendingReservations,
      confirmedValueKz: confirmedValueKz,
    );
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

  double _parsePrice(dynamic value) {
    if (value is num) return value.toDouble();

    return double.tryParse(value?.toString() ?? '') ?? 0.0;
  }

  bool _hasBilateralPayment(Map<String, dynamic> row) {
    return row['cliente_confirmou_pagamento_em'] != null &&
        row['farmacia_confirmou_pagamento_em'] != null;
  }

  // Conta todas as reservas com estado Expirada.
  // As confirmações não alteram o estado histórico da reserva.
  Future<int> _getExpiredReservationsCount() async {
    final count = await _dbService.client
        .from('reservas')
        .count(CountOption.exact)
        .eq('status', 'Expirada');

    return count;
  }

  Future<Map<String, PharmacySalesSummary>>
      _getConfirmedSalesByPharmacy() async {
    final grouped = <String, _PharmacySalesAccumulator>{};

    var offset = 0;

    while (true) {
      final rows = await _dbService.client
          .from('reservas')
          .select(
            'farmacia_id, status, preco_kwanza, '
            'cliente_confirmou_pagamento_em, '
            'farmacia_confirmou_pagamento_em',
          )
          .order('criado_em', ascending: true)
          .range(offset, offset + _salesPageSize - 1);

      for (final row in rows) {
        final pharmacyId = row['farmacia_id']?.toString().trim() ?? '';

        if (pharmacyId.isEmpty) continue;

        final summary = grouped.putIfAbsent(
          pharmacyId,
          _PharmacySalesAccumulator.new,
        );

        final status = row['status']?.toString();
        final isCompleted = status == 'Levantada';
        final isPaid = isCompleted && _hasBilateralPayment(row);

        if (isPaid) {
          summary.paidReservations++;
          summary.confirmedValueKz += _parsePrice(row['preco_kwanza']);
        } else if (status == 'Expirada') {
          summary.expiredReservations++;
        } else if (status == 'Aguardando confirmação') {
          summary.pendingReservations++;
        }
      }

      if (rows.length < _salesPageSize) break;

      offset += _salesPageSize;
    }

    return {
      for (final entry in grouped.entries)
        entry.key: entry.value.toSummary(entry.key),
    };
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
            'criado_em, status, preco_kwanza, '
            'cliente_confirmou_pagamento_em, '
            'farmacia_confirmou_pagamento_em',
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

        // Só contabiliza vendas após levantamento e confirmação bilateral.
        if (row['status']?.toString() != 'Levantada' ||
            !_hasBilateralPayment(row)) {
          continue;
        }

        final clientConfirmation =
            _parseDate(row['cliente_confirmou_pagamento_em']);
        final pharmacyConfirmation =
            _parseDate(row['farmacia_confirmou_pagamento_em']);

        if (clientConfirmation == null ||
            pharmacyConfirmation == null) {
          continue;
        }

        final confirmedAt = clientConfirmation.isAfter(pharmacyConfirmation)
            ? clientConfirmation
            : pharmacyConfirmation;

        final price = _parsePrice(row['preco_kwanza']);

        if (confirmedAt.isAfter(now)) continue;

        if (!confirmedAt.isBefore(todayStart)) {
          dailySales++;
          dailySalesValue += price;
        }

        if (!confirmedAt.isBefore(weekStart)) {
          weeklySales++;
          weeklySalesValue += price;
        }

        if (!confirmedAt.isBefore(monthStart)) {
          monthlySales++;
          monthlySalesValue += price;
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
          'Não foi possível carregar os indicadores das reservas por farmácia: $e';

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

  /// Gera um URL temporário para o administrador visualizar o comprovativo.
  /// O caminho recebido é o valor relativo guardado em pharmacy_payments.proof_url.
  Future<String> createPaymentProofSignedUrl(String proofPath) async {
    final path = proofPath.trim();

    if (path.isEmpty) {
      throw ArgumentError('O comprovativo não tem um caminho válido.');
    }

    return _dbService.createPharmacyPaymentProofSignedUrl(path);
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
