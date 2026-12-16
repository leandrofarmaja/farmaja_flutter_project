
import '../../../core/services/supabase_database_service.dart';
import '../domain/pharmacy_model.dart';

class PharmaciesRepository {
  final SupabaseDatabaseService _dbService =
      SupabaseDatabaseService();

  Future<List<PharmacyModel>> getPharmacies({
    String? province,
    bool? only24h,
    String? searchQuery,
    String? municipality,
    String? neighborhood,
    double? userLatitude,
    double? userLongitude,
    bool nearestFirst = false,
  }) async {
    // Obter os dados reais através do Supabase.
    // O serviço mantém o tratamento explícito do filtro 24 horas
    // enquanto essa funcionalidade não for suportada pela tabela.
    final pharmacies = await _dbService.getPharmacies(
      province: province,
      only24h: only24h,
    );

    final normalizedQuery = _normalize(searchQuery);
    final normalizedMunicipality = _normalize(municipality);
    final normalizedNeighborhood = _normalize(neighborhood);

    // Aplicar os filtros locais sem distinguir maiúsculas,
    // minúsculas ou os acentos portugueses suportados.
    final filteredPharmacies = pharmacies.where((pharmacy) {
      final matchesQuery = normalizedQuery.isEmpty ||
          _normalize(pharmacy.name).contains(normalizedQuery) ||
          _normalize(pharmacy.district).contains(normalizedQuery) ||
          _normalize(pharmacy.neighborhood).contains(normalizedQuery);

      final matchesMunicipality =
          normalizedMunicipality.isEmpty ||
              _normalize(pharmacy.district)
                  .contains(normalizedMunicipality);

      final matchesNeighborhood =
          normalizedNeighborhood.isEmpty ||
              _normalize(pharmacy.neighborhood)
                  .contains(normalizedNeighborhood);

      return matchesQuery &&
          matchesMunicipality &&
          matchesNeighborhood;
    }).toList();

    final latitude = userLatitude;
    final longitude = userLongitude;

    // Só ordenar por proximidade quando as coordenadas do
    // utilizador forem numéricas e geograficamente válidas.
    final hasValidUserCoordinates =
        latitude != null &&
        longitude != null &&
        latitude.isFinite &&
        longitude.isFinite &&
        latitude >= -90 &&
        latitude <= 90 &&
        longitude >= -180 &&
        longitude <= 180 &&
        (latitude != 0.0 || longitude != 0.0);

    if (nearestFirst && hasValidUserCoordinates) {
      filteredPharmacies.sort((a, b) {
        final distanceA = a.calculateDistanceFrom(
          latitude,
          longitude,
        );

        final distanceB = b.calculateDistanceFrom(
          latitude,
          longitude,
        );

        return distanceA.compareTo(distanceB);
      });
    }

    return filteredPharmacies;
  }

  String _normalize(String? value) {
    if (value == null || value.trim().isEmpty) {
      return '';
    }

    return value
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[áàâãä]'), 'a')
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[íìîï]'), 'i')
        .replaceAll(RegExp(r'[óòôõö]'), 'o')
        .replaceAll(RegExp(r'[úùûü]'), 'u')
        .replaceAll('ç', 'c');
  }
}
