
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/medicines_repository.dart';
import '../../domain/medicine_model.dart';

final medicinesRepositoryProvider = Provider<MedicinesRepository>((ref) {
  return MedicinesRepository();
});

class MedicineFilterState {
  final String query;
  final String selectedProvince;
  final String selectedDistrict;
  final bool onlyInStock;
  final bool genericsOnly;
  final bool only24h;
  final double userLat;
  final double userLng;

  MedicineFilterState({
    this.query = '',
    this.selectedProvince = '',
    this.selectedDistrict = 'Todos os Municípios',
    this.onlyInStock = true,
    this.genericsOnly = false,
    this.only24h = false,
    this.userLat = -8.8383,
    this.userLng = 13.2344,
  });

  MedicineFilterState copyWith({
    String? query,
    String? selectedProvince,
    String? selectedDistrict,
    bool? onlyInStock,
    bool? genericsOnly,
    bool? only24h,
    double? userLat,
    double? userLng,
  }) {
    return MedicineFilterState(
      query: query ?? this.query,
      selectedProvince: selectedProvince ?? this.selectedProvince,
      selectedDistrict: selectedDistrict ?? this.selectedDistrict,
      onlyInStock: onlyInStock ?? this.onlyInStock,
      genericsOnly: genericsOnly ?? this.genericsOnly,
      only24h: only24h ?? this.only24h,
      userLat: userLat ?? this.userLat,
      userLng: userLng ?? this.userLng,
    );
  }
}

final medicineFilterProvider =
    StateNotifierProvider<MedicineFilterNotifier, MedicineFilterState>((ref) {
  return MedicineFilterNotifier();
});

class MedicineFilterNotifier extends StateNotifier<MedicineFilterState> {
  static const String _provincePreferenceKey =
      'farclik_selected_province';

  MedicineFilterNotifier() : super(MedicineFilterState()) {
    _loadSavedProvince();
  }

  Future<void> _loadSavedProvince() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final savedProvince =
          preferences.getString(_provincePreferenceKey)?.trim();

      if (!mounted) return;

      if (savedProvince != null && savedProvince.isNotEmpty) {
        state = state.copyWith(
          selectedProvince: savedProvince,
          selectedDistrict: 'Todos os Municípios',
        );
      }
    } catch (_) {
      // A falha na leitura local não deve impedir a utilização da aplicação.
    }
  }

  Future<void> _saveProvince(String province) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        _provincePreferenceKey,
        province,
      );
    } catch (_) {
      // A falha na gravação local não deve interromper a aplicação.
    }
  }

  void setQuery(String q) {
    state = state.copyWith(query: q);
  }

  void setProvince(String province) {
    final selectedProvince = province.trim();

    if (selectedProvince.isEmpty) return;

    state = state.copyWith(
      selectedProvince: selectedProvince,
      selectedDistrict: 'Todos os Municípios',
    );

    unawaited(_saveProvince(selectedProvince));
  }

  void setDistrict(String district) {
    state = state.copyWith(selectedDistrict: district);
  }

  void toggleOnlyInStock(bool value) {
    state = state.copyWith(onlyInStock: value);
  }

  void toggleGenericsOnly(bool value) {
    state = state.copyWith(genericsOnly: value);
  }

  void toggleOnly24h(bool value) {
    state = state.copyWith(only24h: value);
  }

  void resetFilters() {
    state = MedicineFilterState(
      selectedProvince: state.selectedProvince,
    );
  }
}

/// Mantém uma única subscrição Realtime para o catálogo de medicamentos.
/// Qualquer inserção, alteração ou remoção actualiza a lista consultada.
final Provider<void> medicinesRealtimeProvider =
    Provider<void>((ref) {
  final client = Supabase.instance.client;

  final channel = client
      .channel('farclik-medicines-catalog')
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'medicamentos',
        callback: (_) {
          ref.invalidate(medicinesListProvider);
        },
      );

  channel.subscribe();

  ref.onDispose(() {
    unawaited(client.removeChannel(channel));
  });
});

final FutureProvider<List<MedicineModel>> medicinesListProvider =
    FutureProvider<List<MedicineModel>>((ref) async {
  ref.watch(medicinesRealtimeProvider);

  final repository = ref.watch(medicinesRepositoryProvider);
  final filter = ref.watch(medicineFilterProvider);

  final selectedProvince = filter.selectedProvince.trim();

  // Não apresentar medicamentos antes de existir uma província escolhida.
  if (selectedProvince.isEmpty) {
    return <MedicineModel>[];
  }

  return repository.getMedicines(
    query: filter.query.trim(),
    province: selectedProvince,
    onlyInStock: filter.onlyInStock,
    genericsOnly: false,
    only24h: false,
  );
});
