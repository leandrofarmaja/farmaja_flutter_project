import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/medicines/domain/medicine_model.dart';
import '../../features/pharmacies/domain/pharmacy_model.dart';
import '../../features/pharmacies/domain/pharmacy_payment_model.dart';
import '../../features/reservations/domain/reservation_model.dart';
import '../../features/prescriptions/domain/prescription_model.dart';
import '../../features/auth/domain/user_model.dart';
import '../../features/reviews/domain/review_model.dart';
import '../../features/admin/domain/admin_notification_model.dart';

class SupabaseDatabaseService {
  final SupabaseClient _client = Supabase.instance.client;

  SupabaseClient get client => _client;

  /// Aguarda a recuperação da sessão antes de executar operações
  /// exclusivas da farmácia. Não altera nem contorna as regras RLS.
  Future<User> _requirePharmacyUser() async {
    final currentUser = _client.auth.currentUser;
    if (currentUser != null) return currentUser;

    final currentSession = _client.auth.currentSession;
    if (currentSession?.user != null) return currentSession!.user;

    // Inicia a subscrição antes da segunda verificação para reduzir
    // o risco de perder um evento de recuperação da sessão.
    final authEventFuture = _client.auth.onAuthStateChange
        .firstWhere((state) => state.session?.user != null)
        .timeout(const Duration(seconds: 12));

    final userAfterSubscription = _client.auth.currentUser;
    if (userAfterSubscription != null) return userAfterSubscription;

    try {
      final event = await authEventFuture;

      final recoveredUser = event.session?.user;
      if (recoveredUser != null) return recoveredUser;
    } on TimeoutException {
      throw Exception(
        'Não foi possível recuperar a sessão da farmácia. '
        'Confirma a ligação e inicia sessão novamente.',
      );
    }

    throw Exception(
      'Não existe uma sessão autenticada da farmácia.',
    );
  }

  static const String _prescriptionUnavailableMessage =
      'Envio de receitas indisponível. Por enquanto, apresente '
      'a receita médica directamente na farmácia, quando necessário.';

  static const String _medicineImagesBucket = 'medicamentos';
  static const int _maxMedicineImageSize = 5 * 1024 * 1024;

  static const String _reservationSelect =
      'id, medicamento_id, farmacia_id, status, '
      'codigo_reserva, url_foto_receita, criado_em, '
      'user_id, preco_kwanza, expira_em, receita_enviada, '
      'metodo_pagamento, cliente_confirmou_pagamento_em, '
      'farmacia_confirmou_pagamento_em, qr_validado_em, '
      'receita_autorizada, receita_verificada_em, '
      'medicamentos(nome_medicamento, imagem_url), farmacias(nome)';

  // ============================================================
  // IMAGENS DOS MEDICAMENTOS
  // ============================================================

  String _medicineImageExtension(XFile image) {
    final fileName = image.name.trim().toLowerCase();
    final dotIndex = fileName.lastIndexOf('.');

    if (dotIndex < 0 || dotIndex == fileName.length - 1) {
      throw ArgumentError(
        'A imagem deve ter uma extensão JPEG, JPG, PNG ou WebP.',
      );
    }

    final extension = fileName.substring(dotIndex + 1);

    const allowedExtensions = <String>{
      'jpg',
      'jpeg',
      'png',
      'webp',
    };

    if (!allowedExtensions.contains(extension)) {
      throw ArgumentError(
        'Formato de imagem não permitido. '
        'Utiliza JPEG, PNG ou WebP.',
      );
    }

    return extension;
  }

  String _medicineImageContentType(String extension) {
    switch (extension) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        throw ArgumentError(
          'Formato de imagem não suportado.',
        );
    }
  }

  Future<String> _uploadMedicineImage({
    required XFile image,
    required String pharmacyId,
  }) async {
    final normalizedPharmacyId = pharmacyId.trim();

    if (normalizedPharmacyId.isEmpty ||
        normalizedPharmacyId.contains('/') ||
        normalizedPharmacyId.contains('\\') ||
        normalizedPharmacyId == '.' ||
        normalizedPharmacyId == '..') {
      throw ArgumentError(
        'O identificador da farmácia é inválido.',
      );
    }

    final extension = _medicineImageExtension(image);
    final contentType = _medicineImageContentType(extension);
    final bytes = await image.readAsBytes();

    if (bytes.isEmpty) {
      throw Exception(
        'O ficheiro da imagem está vazio.',
      );
    }

    if (bytes.length > _maxMedicineImageSize) {
      throw Exception(
        'A imagem excede o limite permitido de 5 MB.',
      );
    }

    final fileName =
        '${DateTime.now().microsecondsSinceEpoch}.$extension';

    final storagePath = '$normalizedPharmacyId/$fileName';

    await _client.storage
        .from(_medicineImagesBucket)
        .uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: false,
          ),
        );

    return _client.storage
        .from(_medicineImagesBucket)
        .getPublicUrl(storagePath);
  }

  Future<void> _removeUploadedMedicineImage(
    String? imageUrl,
  ) async {
    if (imageUrl == null || imageUrl.trim().isEmpty) {
      return;
    }

    try {
      final uri = Uri.tryParse(imageUrl);

      if (uri == null) return;

      const marker =
          '/storage/v1/object/public/$_medicineImagesBucket/';

      final pathIndex = uri.path.indexOf(marker);

      if (pathIndex < 0) return;

      final storagePath = Uri.decodeComponent(
        uri.path.substring(
          pathIndex + marker.length,
        ),
      );

      if (storagePath.isEmpty) return;

      await _client.storage
          .from(_medicineImagesBucket)
          .remove([storagePath]);
    } catch (_) {
      // A limpeza da imagem é secundária.
      // Não deve substituir o erro da operação principal.
    }
  }

  // ============================================================
  // MEDICAMENTOS
  // ============================================================

  Future<List<MedicineModel>> getMedicines({
    String? query,
    String? province,
    String? pharmacyId,
    bool? onlyInStock,
    bool? genericsOnly,
  }) async {
    if (province != null && province.trim().isNotEmpty) {
      throw UnsupportedError(
        'A tabela medicamentos ainda não possui uma coluna de província.',
      );
    }

    if (genericsOnly == true) {
      throw UnsupportedError(
        'A tabela medicamentos ainda não possui informação sobre genéricos.',
      );
    }

    if (pharmacyId != null && pharmacyId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador da farmácia não pode estar vazio.',
      );
    }

    try {
      var request = _client
          .from('medicamentos')
          .select(
            'id, nome_medicamento, preco_kwanza, farmacia_id, '
            'disponivel, quantidade_stock, '
            'receita_obrigatoria, imagem_url, '
            // ALTERAÇÃO: localização real da farmácia.
            'farmacias(id, nome, endereco, telefone, aberta_agora, '
            'avaliacao, provincia, municipio, latitude, longitude)',
          );

      if (pharmacyId != null) {
        request = request.eq('farmacia_id', pharmacyId.trim());
      }

      final response = await request.order('nome_medicamento');

      final rows = List<Map<String, dynamic>>.from(response);

      final filteredRows = rows.where((row) {
        final stockValue = row['quantidade_stock'];

        final stockQuantity =
            stockValue is num ? stockValue.toInt() : 0;

        final available =
            row['disponivel'] == true && stockQuantity > 0;

        if (onlyInStock == true && !available) {
          return false;
        }

        if (query != null && query.trim().isNotEmpty) {
          final name = (row['nome_medicamento'] ?? '')
              .toString()
              .toLowerCase();

          if (!name.contains(query.trim().toLowerCase())) {
            return false;
          }
        }

        return true;
      });

      return filteredRows.map(_medicineFromDatabase).toList();
    } catch (e) {
      throw Exception(
        'Não foi possível carregar os medicamentos: $e',
      );
    }
  }

  Future<MedicineModel?> getMedicineById(String id) async {
    if (id.trim().isEmpty) {
      throw ArgumentError(
        'O identificador do medicamento é obrigatório.',
      );
    }

    try {
      final response = await _client
          .from('medicamentos')
          .select(
            'id, nome_medicamento, preco_kwanza, farmacia_id, '
            'disponivel, quantidade_stock, '
            'receita_obrigatoria, imagem_url, '
            // ALTERAÇÃO: localização real da farmácia.
            'farmacias(id, nome, endereco, telefone, aberta_agora, '
            'avaliacao, provincia, municipio, latitude, longitude)',
          )
          .eq('id', id.trim())
          .maybeSingle();

      if (response == null) return null;

      return _medicineFromDatabase(
        Map<String, dynamic>.from(response),
      );
    } catch (e) {
      throw Exception(
        'Não foi possível consultar o medicamento: $e',
      );
    }
  }

  MedicineModel _medicineFromDatabase(
    Map<String, dynamic> row,
  ) {
    final pharmacyValue = row['farmacias'];

    final pharmacy = pharmacyValue is Map
        ? Map<String, dynamic>.from(pharmacyValue)
        : <String, dynamic>{};

    final price = row['preco_kwanza'];
    final stockValue = row['quantidade_stock'];

    final stockQuantity =
        stockValue is num ? stockValue.toInt() : 0;

    final available =
        row['disponivel'] == true && stockQuantity > 0;

    final rawImageUrl = row['imagem_url']?.toString().trim();

    // ALTERAÇÃO: leitura e conversão das coordenadas reais.
    final latitude = pharmacy['latitude'];
    final longitude = pharmacy['longitude'];

    return MedicineModel(
      id: (row['id'] ?? '').toString(),
      pharmacyId: (row['farmacia_id'] ?? '').toString(),
      name: (row['nome_medicamento'] ?? '').toString(),
      activeIngredient: '',
      category: '',
      dosage: '',
      priceKz: price is num ? price.toDouble() : 0.0,
      pharmacyName: (pharmacy['nome'] ?? '').toString(),

      // ALTERAÇÃO: província e município da farmácia.
      province: (pharmacy['provincia'] ?? '').toString(),
      district: (pharmacy['municipio'] ?? '').toString(),

      inStock: available,
      stockQuantity: stockQuantity,
      requiresPrescription: row['receita_obrigatoria'] == true,
      isGeneric: false,
      genericAlternative: null,
      description: '',
      dosageInstructions: '',

      // ALTERAÇÃO: coordenadas verdadeiras, sem valores fictícios.
      pharmacyLatitude:
          latitude is num ? latitude.toDouble() : 0.0,
      pharmacyLongitude:
          longitude is num ? longitude.toDouble() : 0.0,

      imageUrl: rawImageUrl == null || rawImageUrl.isEmpty
          ? null
          : rawImageUrl,
    );
  }

  // ============================================================
  // RESERVAS DO CLIENTE
  // ============================================================

  Future<List<ReservationModel>> getReservations(
    String userId,
  ) async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null || currentUser.id != userId) {
      throw Exception(
        'Só podes consultar as reservas da conta autenticada.',
      );
    }

    try {
      final response = await _client
          .from('reservas')
          .select(_reservationSelect)
          .eq('user_id', currentUser.id)
          .order('criado_em', ascending: false);

      final reservationRows =
          List<Map<String, dynamic>>.from(response);

      if (reservationRows.isEmpty) {
        return <ReservationModel>[];
      }

      // Reservas com qualquer avaliação registada (a nota é opcional).
      final reviewedReservationIds = <String>{};
      final ratingByReservation = <String, double>{};
      var reviewStatusKnown = true;

      // As avaliações são complementares.
      // A sua falha nunca deve impedir o carregamento das reservas.
      try {
        final reviewResponse = await _client
            .from('avaliacoes')
            .select('reservation_id, pharmacy_rating, created_at')
            .eq('user_id', currentUser.id)
            .order('created_at', ascending: false);

        for (final review
            in List<Map<String, dynamic>>.from(reviewResponse)) {
          final reservationId =
              (review['reservation_id'] ?? '').toString();

          if (reservationId.isEmpty) continue;

          // Existir uma linha já significa "avaliada",
          // mesmo que a nota venha nula ou num formato inesperado.
          reviewedReservationIds.add(reservationId);

          final rating = review['pharmacy_rating'];

          // As linhas vêm da mais recente para a mais antiga:
          // mantém-se a primeira nota válida de cada reserva.
          if (rating is num &&
              !ratingByReservation.containsKey(reservationId)) {
            ratingByReservation[reservationId] = rating.toDouble();
          }
        }
      } catch (_) {
        reviewStatusKnown = false;
      }

      return reservationRows.map((row) {
        final reservationId = (row['id'] ?? '').toString();

        return _reservationFromDatabase({
          ...row,
          '_is_reviewed':
              reviewedReservationIds.contains(reservationId),
          '_review_rating': ratingByReservation[reservationId],
          '_review_status_known': reviewStatusKnown,
        });
      }).toList();
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível carregar as reservas: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Não foi possível carregar as reservas: $e',
      );
    }
  }

  // ============================================================
  // RESERVAS DA FARMÁCIA
  // ============================================================

  Future<List<ReservationModel>> getAllReservationsForPharmacy({
    String? pharmacyName,
  }) async {
    try {
      // Aguarda a recuperação da sessão antes de chamar a RPC.
      await _requirePharmacyUser();

      // A RPC é a fonte principal e aplica a autorização no servidor.
      // Se falhar, não se tenta consultar reservas por outra via.
      final rpcResult = await _client.rpc('listar_reservas_farmacia');

      if (rpcResult is! List) {
        throw Exception(
          'O Supabase devolveu um formato inesperado para as reservas.',
        );
      }

      final reservationRows = rpcResult
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

      if (reservationRows.isEmpty) {
        return <ReservationModel>[];
      }

      final pharmacyIds = reservationRows
          .map((row) => row['farmacia_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      final medicineIds = reservationRows
          .map((row) => row['medicamento_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      // O enriquecimento é complementar: nenhuma destas consultas
      // pode impedir a apresentação das reservas já obtidas pela RPC.
      final pharmacyNames = <String, String>{};
      final medicineNames = <String, String>{};
      final medicineImages = <String, String?>{};

      if (pharmacyIds.isNotEmpty) {
        try {
          final response = await _client
              .from('farmacias')
              .select('id, nome')
              .inFilter('id', pharmacyIds);

          for (final row in List<Map<String, dynamic>>.from(response)) {
            final id = (row['id'] ?? '').toString();
            final name = (row['nome'] ?? '').toString();

            if (id.isNotEmpty && name.trim().isNotEmpty) {
              pharmacyNames[id] = name;
            }
          }
        } catch (_) {
          // Mantém as reservas mesmo sem conseguir obter o nome.
        }
      }

      if (medicineIds.isNotEmpty) {
        try {
          final response = await _client
              .from('medicamentos')
              .select('id, nome_medicamento, imagem_url')
              .inFilter('id', medicineIds);

          for (final row in List<Map<String, dynamic>>.from(response)) {
            final id = (row['id'] ?? '').toString();
            if (id.isEmpty) continue;

            final name = (row['nome_medicamento'] ?? '').toString();
            final imageUrl = row['imagem_url']?.toString().trim();

            if (name.trim().isNotEmpty) {
              medicineNames[id] = name;
            }

            medicineImages[id] =
                imageUrl == null || imageUrl.isEmpty ? null : imageUrl;
          }
        } catch (_) {
          // Mantém as reservas mesmo sem nome/imagem do medicamento.
        }
      }

      final reservations = reservationRows.map((row) {
        final pharmacyId = (row['farmacia_id'] ?? '').toString();
        final medicineId = (row['medicamento_id'] ?? '').toString();

        // Preserva relações caso a RPC venha a devolvê-las.
        final pharmacyValue = row['farmacias'];
        final medicineValue = row['medicamentos'];

        final pharmacyData = pharmacyValue is Map
            ? Map<String, dynamic>.from(pharmacyValue)
            : <String, dynamic>{};

        final medicineData = medicineValue is Map
            ? Map<String, dynamic>.from(medicineValue)
            : <String, dynamic>{};

        final rpcPharmacyName =
            (pharmacyData['nome'] ?? '').toString().trim();
        final rpcMedicineName =
            (medicineData['nome_medicamento'] ?? '').toString().trim();
        final rpcImageUrl = medicineData['imagem_url']?.toString().trim();

        pharmacyData['nome'] = rpcPharmacyName.isNotEmpty
            ? rpcPharmacyName
            : (pharmacyNames[pharmacyId] ?? '');

        medicineData['nome_medicamento'] = rpcMedicineName.isNotEmpty
            ? rpcMedicineName
            : (medicineNames[medicineId] ?? '');

        medicineData['imagem_url'] =
            rpcImageUrl != null && rpcImageUrl.isNotEmpty
                ? rpcImageUrl
                : medicineImages[medicineId];

        return _reservationFromDatabase({
          ...row,
          'farmacias': pharmacyData,
          'medicamentos': medicineData,
        });
      }).toList();

      if (pharmacyName != null && pharmacyName.trim().isNotEmpty) {
        final normalizedName = pharmacyName.trim().toLowerCase();

        return reservations
            .where(
              (reservation) =>
                  reservation.pharmacyName.trim().toLowerCase() ==
                  normalizedName,
            )
            .toList();
      }

      return reservations;
    } on PostgrestException catch (e) {
      throw Exception(
        'O Supabase não conseguiu carregar as reservas da farmácia: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Não foi possível carregar as reservas da farmácia: $e',
      );
    }
  }

  Future<ReservationModel> createReservation({
    required String userId,
    required String medicineId,
    required String pharmacyId,
    required bool prescriptionUploaded,
    String? prescriptionPath,
  }) async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null) {
      throw Exception(
        'É necessário iniciar sessão para efectuar uma reserva.',
      );
    }

    if (currentUser.id != userId) {
      throw Exception(
        'O utilizador autenticado não corresponde ao utilizador da reserva.',
      );
    }

    if (medicineId.trim().isEmpty ||
        pharmacyId.trim().isEmpty) {
      throw ArgumentError(
        'O medicamento e a farmácia devem ser identificados.',
      );
    }

    if (prescriptionUploaded ||
        (prescriptionPath != null &&
            prescriptionPath.trim().isNotEmpty)) {
      throw UnsupportedError(
        _prescriptionUnavailableMessage,
      );
    }

    try {
      final rpcResult = await _client.rpc(
        'criar_reserva',
        params: {
          'p_medicamento_id': medicineId.trim(),
          'p_farmacia_id': pharmacyId.trim(),
          'p_receita_enviada': false,
          'p_url_foto_receita': null,
        },
      );

      final createdReservation = _mapFromRpcResult(rpcResult);

      final reservationId =
          createdReservation?['id']?.toString();

      if (reservationId == null || reservationId.isEmpty) {
        throw Exception(
          'O Supabase não devolveu o identificador da reserva criada.',
        );
      }

      final response = await _client
          .from('reservas')
          .select(_reservationSelect)
          .eq('id', reservationId)
          .eq('user_id', currentUser.id)
          .single();

      return _reservationFromDatabase(
        Map<String, dynamic>.from(response),
      );
    } catch (e) {
      throw Exception(
        'Não foi possível criar a reserva: $e',
      );
    }
  }

  Map<String, dynamic>? _mapFromRpcResult(dynamic result) {
    if (result is Map) {
      return Map<String, dynamic>.from(result);
    }

    if (result is List &&
        result.isNotEmpty &&
        result.first is Map) {
      return Map<String, dynamic>.from(result.first as Map);
    }

    return null;
  }

  DateTime? _dateTimeFromDatabase(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;

    final text = value.toString().trim();

    if (text.isEmpty) return null;

    return DateTime.tryParse(text);
  }

  ReservationModel _reservationFromDatabase(
    Map<String, dynamic> row,
  ) {
    final medicineValue = row['medicamentos'];
    final pharmacyValue = row['farmacias'];

    final medicine = medicineValue is Map
        ? Map<String, dynamic>.from(medicineValue)
        : <String, dynamic>{};

    final pharmacy = pharmacyValue is Map
        ? Map<String, dynamic>.from(pharmacyValue)
        : <String, dynamic>{};

    final price = row['preco_kwanza'];

    final rawImageUrl =
        medicine['imagem_url']?.toString().trim();

    return ReservationModel(
      id: (row['id'] ?? '').toString(),
      medicineName:
          (medicine['nome_medicamento'] ?? '').toString(),
      medicineImageUrl:
          rawImageUrl == null || rawImageUrl.isEmpty
              ? null
              : rawImageUrl,
      pharmacyId: (row['farmacia_id'] ?? '').toString(),
      pharmacyName: (pharmacy['nome'] ?? '').toString(),
      pickupCode: (row['codigo_reserva'] ?? '').toString(),
      totalPriceKz: price is num ? price.toDouble() : 0.0,
      reservationDate: (row['criado_em'] ?? '').toString(),
      expiryDate: (row['expira_em'] ?? '').toString(),
      status: (row['status'] ?? 'Aguardando confirmação').toString(),
      prescriptionUploaded: row['receita_enviada'] == true,
      isReviewed: row['_is_reviewed'] == true,
      reviewStatusKnown: row['_review_status_known'] is bool
          ? row['_review_status_known'] as bool
          : true,
      reviewRating: row['_review_rating'] is num
          ? (row['_review_rating'] as num).toDouble()
          : null,
      metodoPagamento: row['metodo_pagamento']?.toString(),
      clienteConfirmouPagamentoEm:
          _dateTimeFromDatabase(
        row['cliente_confirmou_pagamento_em'],
      ),
      farmaciaConfirmouPagamentoEm:
          _dateTimeFromDatabase(
        row['farmacia_confirmou_pagamento_em'],
      ),
      qrValidadoEm:
          _dateTimeFromDatabase(row['qr_validado_em']),
      receitaAutorizada:
          row['receita_autorizada'] is bool
              ? row['receita_autorizada'] as bool
              : null,
      receitaVerificadaEm:
          _dateTimeFromDatabase(
        row['receita_verificada_em'],
      ),
    );
  }

  Future<ReservationModel> _reloadReservation(
    String reservationId,
  ) async {
    final response = await _client
        .from('reservas')
        .select(_reservationSelect)
        .eq('id', reservationId)
        .single();

    return _reservationFromDatabase(
      Map<String, dynamic>.from(response),
    );
  }

  // ============================================================
  // CONFIRMAÇÃO DE PAGAMENTO — CLIENTE
  // ============================================================

  Future<ReservationModel> clienteConfirmarPagamento({
    required String reservationId,
  }) async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null) {
      throw Exception(
        'Inicia sessão para confirmar a compra.',
      );
    }

    if (reservationId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador da reserva é obrigatório.',
      );
    }

    try {
      // A RPC devolve a linha actualizada em JSONB. Guardamos
      // essa resposta para não confundir uma falha do SELECT
      // posterior com uma falha da confirmação já executada.
      final rpcResult = await _client.rpc(
        'cliente_confirmar_pagamento',
        params: {
          'p_reserva_id': reservationId.trim(),
        },
      );

      final updatedReservation = _mapFromRpcResult(rpcResult);
      final returnedId = updatedReservation?['id']?.toString();

      if (updatedReservation == null ||
          returnedId != reservationId.trim()) {
        throw Exception(
          'O Supabase não devolveu os dados actualizados da reserva.',
        );
      }

      // Preferimos devolver a reserva completa, incluindo medicamento
      // e farmácia. Se apenas esta leitura falhar, usamos a linha
      // confirmada pela RPC, sem repetir a operação no servidor.
      try {
        return await _reloadReservation(reservationId.trim());
      } catch (_) {
        return _reservationFromDatabase(updatedReservation);
      }
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível confirmar a compra do cliente: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao confirmar a compra do cliente: $e',
      );
    }
  }

  // ============================================================
  // CONFIRMAÇÃO DE PAGAMENTO — FARMÁCIA
  // ============================================================

  Future<ReservationModel> farmaciaConfirmarPagamento({
    required String reservationId,
  }) async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null) {
      throw Exception(
        'Inicia sessão com a conta da farmácia para confirmar a venda.',
      );
    }

    if (reservationId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador da reserva é obrigatório.',
      );
    }

    try {
      // A RPC devolve a linha actualizada em JSONB. Guardamos
      // essa resposta para não confundir uma falha do SELECT
      // posterior com uma falha da confirmação já executada.
      final rpcResult = await _client.rpc(
        'farmacia_confirmar_pagamento',
        params: {
          'p_reserva_id': reservationId.trim(),
        },
      );

      final updatedReservation = _mapFromRpcResult(rpcResult);
      final returnedId = updatedReservation?['id']?.toString();

      if (updatedReservation == null ||
          returnedId != reservationId.trim()) {
        throw Exception(
          'O Supabase não devolveu os dados actualizados da reserva.',
        );
      }

      // Preferimos devolver a reserva completa, incluindo medicamento
      // e farmácia. Se apenas esta leitura falhar, usamos a linha
      // confirmada pela RPC, sem repetir a operação no servidor.
      try {
        return await _reloadReservation(reservationId.trim());
      } catch (_) {
        return _reservationFromDatabase(updatedReservation);
      }
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível confirmar a venda da farmácia: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao confirmar a venda da farmácia: $e',
      );
    }
  }

  // ============================================================
  // CONFIRMAÇÃO DO LEVANTAMENTO
  // ============================================================

  Future<void> confirmarLevantamento(
    String reservationId,
  ) async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null) {
      throw Exception(
        'Inicia sessão com a conta da farmácia para confirmar o levantamento.',
      );
    }

    if (reservationId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador da reserva é obrigatório.',
      );
    }

    try {
      await _client.rpc(
        'confirmar_levantamento',
        params: {
          'p_reserva_id': reservationId.trim(),
        },
      );
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível confirmar o levantamento: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao comunicar com o Supabase: $e',
      );
    }
  }

  // ============================================================
  // VALIDAÇÃO DO CÓDIGO DE LEVANTAMENTO
  // ============================================================

  Future<ReservationModel?> validateReservationByQrCode(
    String code,
  ) async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null) {
      throw Exception(
        'Inicia sessão com a conta da farmácia para validar a reserva.',
      );
    }

    final normalizedCode = code.trim().toUpperCase();

    if (normalizedCode.isEmpty) {
      throw ArgumentError(
        'O código de levantamento é obrigatório.',
      );
    }

    try {
      final result = await _client.rpc(
        'confirmar_levantamento_por_codigo',
        params: {
          'p_codigo_reserva': normalizedCode,
        },
      );

      if (result is! Map) {
        throw Exception(
          'O Supabase devolveu uma resposta inesperada.',
        );
      }

      return _reservationFromDatabase(
        Map<String, dynamic>.from(result),
      );
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível validar o levantamento: ${e.message}',
      );
    } catch (e) {
      if (e is ArgumentError || e is Exception) {
        rethrow;
      }

      throw Exception(
        'Falha ao comunicar com o Supabase: $e',
      );
    }
  }

  // ============================================================
  // PERFIL DO UTILIZADOR
  // ============================================================

  Future<UserModel?> getUserProfile(String userId) async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null || currentUser.id != userId) {
      throw Exception(
        'Só podes consultar o perfil da conta autenticada.',
      );
    }

    try {
      final response = await _client
          .from('profiles')
          .select(
            'id, email, full_name, phone, province, district, '
            'insurance_provider, role, pharmacy_name, avatar_path',
          )
          .eq('id', currentUser.id)
          .maybeSingle();

      if (response == null) return null;

      return UserModel.fromJson(
        Map<String, dynamic>.from(response),
      );
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível carregar o perfil: ${e.message}',
      );
    }
  }

  Future<void> upsertUserProfile(UserModel user) async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null || currentUser.id != user.id) {
      throw Exception(
        'Só podes actualizar o perfil do utilizador autenticado.',
      );
    }

    try {
      final existingProfile = await _client
          .from('profiles')
          .select('id')
          .eq('id', currentUser.id)
          .maybeSingle();

      if (existingProfile == null) {
        throw Exception(
          'O perfil não existe na base de dados. '
          'Verifica o trigger de criação de perfis no Supabase.',
        );
      }

      await _client
          .from('profiles')
          .update(user.toEditableProfileJson())
          .eq('id', currentUser.id);
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível actualizar o perfil: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao actualizar o perfil: $e',
      );
    }
  }

  // ============================================================
  // OPERAÇÕES AINDA NÃO SUPORTADAS
  // ============================================================

  Never _unsupported(String operation) {
    throw UnsupportedError(
      '$operation ainda não está disponível através de uma RPC confirmada.',
    );
  }

  Future<void> updatePharmacySubscription({
    required String pharmacyId,
    required String status,
    DateTime? nextDueDate,
  }) async {
    _unsupported(
      'Actualização directa da subscrição da farmácia',
    );
  }

  // ============================================================
  // PAGAMENTOS DAS FARMÁCIAS
  // ============================================================

  /// Compatibilidade temporária com o provider anterior. O novo fluxo
  /// deve utilizar submitPharmacyPaymentWithProof para carregar bytes
  /// para o bucket privado, sem aceitar URLs arbitrários.
  @Deprecated('Utiliza submitPharmacyPaymentWithProof.')
  Future<void> submitPharmacyPayment(PharmacyPaymentModel payment) async {
    final currentUser = _client.auth.currentUser;
    if (currentUser == null) {
      throw Exception('Inicia sessão para registar o pagamento.');
    }
    if (payment.paymentMethod.trim().isEmpty ||
        payment.proofUrl == null ||
        payment.proofUrl!.trim().isEmpty ||
        payment.periodMonths < 1) {
      throw ArgumentError(
        'O método de pagamento, o comprovativo e o período são obrigatórios.',
      );
    }
    try {
      final result = await _client.rpc(
        'farclik_registar_pagamento_farmacia',
        params: {
          'p_payment_method': payment.paymentMethod.trim(),
          'p_reference_number': payment.referenceNumber?.trim(),
          'p_proof_url': payment.proofUrl!.trim(),
          'p_notes': payment.notes?.trim(),
          'p_period_months': payment.periodMonths,
        },
      );
      final paymentId = result?.toString().trim() ?? '';
      if (paymentId.isEmpty ||
          paymentId.toLowerCase() == 'false' ||
          paymentId.toLowerCase() == 'null') {
        throw Exception('O Supabase não devolveu o identificador do pagamento.');
      }
    } on PostgrestException catch (e) {
      throw Exception('O Supabase não aceitou o registo do pagamento: ${e.message}');
    } catch (e) {
      throw Exception('Não foi possível registar o pagamento: $e');
    }
  }

  static const String _pharmacyProofBucket = 'pharmacy-licenses';
  static const int _maxPharmacyProofSize = 10 * 1024 * 1024;

  String _pharmacyProofExtension(String fileName) {
    final normalized = fileName.trim().toLowerCase();
    final dotIndex = normalized.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex == normalized.length - 1) {
      throw ArgumentError('O comprovativo deve ser PDF, JPG, JPEG ou PNG.');
    }

    final extension = normalized.substring(dotIndex + 1);
    if (!const {'pdf', 'jpg', 'jpeg', 'png'}.contains(extension)) {
      throw ArgumentError('Formato de comprovativo não permitido.');
    }
    return extension;
  }

  String _pharmacyProofContentType(String extension) {
    switch (extension) {
      case 'pdf':
        return 'application/pdf';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      default:
        throw ArgumentError('Formato de comprovativo não suportado.');
    }
  }

  /// Carrega o comprovativo no bucket privado existente e regista o
  /// caminho relativo através da RPC já implementada no Supabase.
  /// Se a RPC falhar depois do upload, o ficheiro não é eliminado:
  /// não existe confirmação de uma policy DELETE para este bucket.
  Future<void> submitPharmacyPaymentWithProof({
    required String paymentMethod,
    required String? referenceNumber,
    required int periodMonths,
    required Uint8List proofBytes,
    required String proofFileName,
    String? notes,
  }) async {
    final currentUser = await _requirePharmacyUser();
    final normalizedMethod = paymentMethod.trim();
    final normalizedReference = referenceNumber?.trim();
    final normalizedNotes = notes?.trim();

    if (normalizedMethod.isEmpty || periodMonths < 1) {
      throw ArgumentError('O método de pagamento e o período são obrigatórios.');
    }
    if (proofBytes.isEmpty) {
      throw ArgumentError('O comprovativo seleccionado está vazio.');
    }
    if (proofBytes.length > _maxPharmacyProofSize) {
      throw ArgumentError('O comprovativo excede o limite de 10 MB.');
    }

    final extension = _pharmacyProofExtension(proofFileName);
    final storagePath =
        '${currentUser.id}/payments/comprovativo_${DateTime.now().microsecondsSinceEpoch}.$extension';

    try {
      await _client.storage.from(_pharmacyProofBucket).uploadBinary(
            storagePath,
            proofBytes,
            fileOptions: FileOptions(
              contentType: _pharmacyProofContentType(extension),
              upsert: false,
            ),
          );

      final result = await _client.rpc(
        'farclik_registar_pagamento_farmacia',
        params: {
          'p_payment_method': normalizedMethod,
          'p_reference_number': normalizedReference?.isEmpty == true
              ? null
              : normalizedReference,
          'p_proof_url': storagePath,
          'p_notes': normalizedNotes?.isEmpty == true ? null : normalizedNotes,
          'p_period_months': periodMonths,
        },
      );

      final paymentId = result?.toString().trim() ?? '';
      if (paymentId.isEmpty ||
          paymentId.toLowerCase() == 'false' ||
          paymentId.toLowerCase() == 'null') {
        throw Exception(
          'O Supabase não devolveu o identificador do pagamento. '
          'O comprovativo foi carregado, mas o registo carece de verificação.',
        );
      }
    } on PostgrestException catch (e) {
      throw Exception(
        'O comprovativo foi carregado, mas o Supabase recusou o registo: ${e.message}',
      );
    } catch (e) {
      throw Exception('Não foi possível registar o pagamento: $e');
    }
  }

  /// Consulta apenas os pagamentos da farmácia associada ao utilizador.
  Future<List<PharmacyPaymentModel>> getOwnedPharmacyPayments() async {
    try {
      final pharmacy = await getOwnedPharmacy();
      if (pharmacy == null || pharmacy.id.trim().isEmpty) {
        throw Exception('Esta conta não tem uma farmácia associada.');
      }

      final response = await _client
          .from('pharmacy_payments')
          .select()
          .eq('pharmacy_id', pharmacy.id.trim())
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(response)
          .map(PharmacyPaymentModel.fromJson)
          .toList();
    } on PostgrestException catch (e) {
      throw Exception('Não foi possível carregar o histórico de pagamentos: ${e.message}');
    } catch (e) {
      throw Exception('Falha ao consultar o histórico de pagamentos: $e');
    }
  }

  /// Gera URL temporário para um comprovativo do bucket privado.
  /// A autorização efectiva continua a ser aplicada pelas policies Storage.
  Future<String> createPharmacyPaymentProofSignedUrl(String proofPath) async {
    final path = proofPath.trim();
    if (path.isEmpty || path.startsWith('/') || path.contains('..')) {
      throw ArgumentError('O caminho do comprovativo é inválido.');
    }

    final currentUser = _client.auth.currentUser;
    if (currentUser == null) {
      throw Exception('Inicia sessão para consultar o comprovativo.');
    }

    try {
      final profile = await _client
          .from('profiles')
          .select('role')
          .eq('id', currentUser.id)
          .maybeSingle();
      if (profile == null || profile['role'] != 'admin') {
        final pharmacy = await getOwnedPharmacy();
        if (pharmacy == null || !path.startsWith('${currentUser.id}/')) {
          throw Exception('Não tens autorização para consultar este comprovativo.');
        }
      }

      return await _client.storage
          .from(_pharmacyProofBucket)
          .createSignedUrl(path, 600);
    } on StorageException catch (e) {
      throw Exception('Não foi possível abrir o comprovativo: ${e.message}');
    } catch (e) {
      throw Exception('Falha ao gerar o acesso temporário ao comprovativo: $e');
    }
  }

  Future<List<PharmacyPaymentModel>> getAllPharmacyPayments() async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null) {
      throw Exception(
        'Inicia sessão para consultar os pagamentos.',
      );
    }

    try {
      final profile = await _client
          .from('profiles')
          .select('role')
          .eq('id', currentUser.id)
          .maybeSingle();

      if (profile == null || profile['role'] != 'admin') {
        throw Exception(
          'Apenas administradores podem consultar todos os pagamentos.',
        );
      }

      final response = await _client
          .from('pharmacy_payments')
          .select()
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(response)
          .map(PharmacyPaymentModel.fromJson)
          .toList();
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível carregar os pagamentos: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao consultar os pagamentos: $e',
      );
    }
  }

  Future<void> approvePharmacyPayment({
    required String paymentId,
    required String pharmacyId,
    int periodMonths = 1,
  }) async {
    if (paymentId.trim().isEmpty ||
        pharmacyId.trim().isEmpty ||
        periodMonths < 1) {
      throw ArgumentError(
        'Os dados de aprovação do pagamento são inválidos.',
      );
    }

    if (_client.auth.currentUser == null) {
      throw Exception(
        'Inicia sessão com a conta de administrador.',
      );
    }

    try {
      final result = await _client.rpc(
        'farclik_aprovar_pagamento_farmacia',
        params: {
          'p_payment_id': paymentId.trim(),
          'p_pharmacy_id': pharmacyId.trim(),
          'p_period_months': periodMonths,
        },
      );

      if (result != true) {
        throw Exception(
          'O Supabase não confirmou a aprovação do pagamento.',
        );
      }
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível aprovar o pagamento: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao aprovar o pagamento: $e',
      );
    }
  }

  Future<void> rejectPharmacyPayment(
    String paymentId,
    String? notes,
  ) async {
    if (paymentId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador do pagamento é obrigatório.',
      );
    }

    if (_client.auth.currentUser == null) {
      throw Exception(
        'Inicia sessão com a conta de administrador.',
      );
    }

    try {
      final normalizedNotes = notes?.trim();

      final result = await _client.rpc(
        'farclik_rejeitar_pagamento_farmacia',
        params: {
          'p_payment_id': paymentId.trim(),
          'p_notes': normalizedNotes == null ||
                  normalizedNotes.isEmpty
              ? null
              : normalizedNotes,
        },
      );

      if (result != true) {
        throw Exception(
          'O Supabase não confirmou a rejeição do pagamento.',
        );
      }
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível rejeitar o pagamento: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao rejeitar o pagamento: $e',
      );
    }
  }

  // ============================================================
  // FARMÁCIAS E FARMÁCIA DO PROPRIETÁRIO AUTENTICADO
  // ============================================================

  Future<List<PharmacyModel>> getPharmacies({
    String? province,
    bool? only24h,
  }) async {
    if (only24h == true) {
      throw UnsupportedError(
        'O filtro de farmácias abertas 24 horas ainda não está '
        'suportado pela estrutura actual da tabela.',
      );
    }

    try {
      var request = _client.from('farmacias').select(
            'id, nome, provincia, municipio, bairro, endereco, '
            'telefone, aberta_agora, avaliacao, foto_url, '
            'latitude, longitude',
          );

      if (province != null && province.trim().isNotEmpty) {
        request = request.eq('provincia', province.trim());
      }

      final response = await request.order('nome');

      return List<Map<String, dynamic>>.from(response)
          .map(PharmacyModel.fromJson)
          .toList();
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível carregar as farmácias: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao consultar as farmácias: $e',
      );
    }
  }

  Future<PharmacyModel?> getOwnedPharmacy() async {
    try {
      final currentUser = await _requirePharmacyUser();

      final response = await _client
          .from('farmacias')
          .select(
            'id, nome, provincia, municipio, bairro, endereco, '
            'telefone, aberta_agora, avaliacao, foto_url, '
            'latitude, longitude, subscription_status, '
            'trial_ends_at, payment_due_date, monthly_fee, '
            'last_payment_at',
          )
          .eq('owner_user_id', currentUser.id)
          .maybeSingle();

      if (response == null) return null;

      return PharmacyModel.fromJson(
        Map<String, dynamic>.from(response),
      );
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível consultar a farmácia associada: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao consultar a farmácia: $e',
      );
    }
  }

  // ============================================================
  // GESTÃO DE MEDICAMENTOS — RPCs SUPABASE
  // ============================================================

  Future<void> addMedicine(
    MedicineModel medicine, {
    XFile? image,
  }) async {
    if (_client.auth.currentUser == null) {
      throw Exception(
        'A sessão expirou. Inicia sessão novamente para guardar o medicamento.',
      );
    }

    if (medicine.name.trim().isEmpty) {
      throw ArgumentError(
        'O nome do medicamento é obrigatório.',
      );
    }

    if (!medicine.priceKz.isFinite ||
        medicine.priceKz < 0 ||
        medicine.stockQuantity < 0) {
      throw ArgumentError(
        'O preço e o stock devem ser valores válidos e não negativos.',
      );
    }

    String? uploadedImageUrl;
    var rpcStarted = false;

    try {
      final pharmacy = await getOwnedPharmacy().timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          throw TimeoutException(
            'A consulta da farmácia excedeu 15 segundos.',
          );
        },
      );

      if (pharmacy == null || pharmacy.id.trim().isEmpty) {
        throw Exception(
          'Esta conta não tem uma farmácia associada. '
          'Confirma se a farmácia foi aprovada e associada à tua conta.',
        );
      }

      if (image != null) {
        uploadedImageUrl = await _uploadMedicineImage(
          image: image,
          pharmacyId: pharmacy.id,
        );
      }

      // A partir deste ponto, a RPC pode concluir no servidor
      // mesmo que a aplicação não receba a resposta.
      rpcStarted = true;

      final result = await _client
          .rpc(
            'farclik_criar_medicamento_com_imagem',
            params: {
              'p_nome_medicamento': medicine.name.trim(),
              'p_preco_kwanza': medicine.priceKz,
              'p_quantidade_stock': medicine.stockQuantity,
              'p_receita_obrigatoria':
                  medicine.requiresPrescription,
              'p_imagem_url': uploadedImageUrl,
            },
          )
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () {
              throw TimeoutException(
                'O Supabase não respondeu à gravação em 20 segundos.',
              );
            },
          );

      final createdId = result?.toString().trim() ?? '';

      if (createdId.isEmpty ||
          createdId.toLowerCase() == 'false' ||
          createdId.toLowerCase() == 'null') {
        throw Exception(
          'O Supabase não devolveu o identificador do medicamento criado.',
        );
      }
    } on TimeoutException {
      if (!rpcStarted) {
        await _removeUploadedMedicineImage(uploadedImageUrl);
      }
      rethrow;
    } on PostgrestException catch (e) {
      if (!rpcStarted) {
        await _removeUploadedMedicineImage(uploadedImageUrl);
      }

      throw Exception(
        'O Supabase recusou a criação do medicamento: ${e.message}',
      );
    } catch (e) {
      if (!rpcStarted) {
        await _removeUploadedMedicineImage(uploadedImageUrl);
      }

      throw Exception(
        'Não foi possível criar o medicamento: $e',
      );
    }
  }

  Future<void> updateMedicine(
    MedicineModel medicine, {
    XFile? image,
  }) async {
    if (medicine.id.trim().isEmpty) {
      throw ArgumentError(
        'O identificador do medicamento é obrigatório.',
      );
    }

    if (medicine.name.trim().isEmpty ||
        !medicine.priceKz.isFinite ||
        medicine.priceKz < 0) {
      throw ArgumentError(
        'O nome e o preço do medicamento devem ser válidos.',
      );
    }

    String? uploadedImageUrl;
    String? oldImageUrl;
    var rpcStarted = false;

    try {
      if (_client.auth.currentUser == null) {
        throw Exception(
          'A sessão expirou. Inicia sessão novamente.',
        );
      }

      final pharmacy = await getOwnedPharmacy();

      if (pharmacy == null || pharmacy.id.trim().isEmpty) {
        throw Exception(
          'Esta conta não tem uma farmácia associada.',
        );
      }

      // Confirma que o medicamento pertence à farmácia autenticada
      // e recupera a imagem actualmente guardada.
      final existingMedicine = await _client
          .from('medicamentos')
          .select('imagem_url')
          .eq('id', medicine.id.trim())
          .eq('farmacia_id', pharmacy.id.trim())
          .maybeSingle();

      if (existingMedicine == null) {
        throw Exception(
          'O medicamento não existe ou não pertence à tua farmácia.',
        );
      }

      oldImageUrl =
          existingMedicine['imagem_url']?.toString().trim();

      if (image != null) {
        uploadedImageUrl = await _uploadMedicineImage(
          image: image,
          pharmacyId: pharmacy.id,
        );
      }

      // A partir daqui, não eliminar a imagem nova em caso de
      // erro de comunicação: a RPC pode ter sido concluída.
      rpcStarted = true;

      final result = await _client.rpc(
        'farclik_editar_medicamento_com_imagem',
        params: {
          'p_medicamento_id': medicine.id.trim(),
          'p_nome_medicamento': medicine.name.trim(),
          'p_preco_kwanza': medicine.priceKz,
          'p_receita_obrigatoria':
              medicine.requiresPrescription,
          'p_atualizar_imagem': image != null,
          'p_imagem_url': uploadedImageUrl,
        },
      );

      if (result != true) {
        // Resultado false explícito: a RPC não confirmou a edição.
        await _removeUploadedMedicineImage(uploadedImageUrl);

        throw Exception(
          'O Supabase não confirmou a edição do medicamento.',
        );
      }

      // Só remove a imagem antiga depois da confirmação da RPC.
      if (image != null &&
          oldImageUrl != null &&
          oldImageUrl.isNotEmpty &&
          oldImageUrl != uploadedImageUrl) {
        await _removeUploadedMedicineImage(oldImageUrl);
      }
    } on PostgrestException catch (e) {
      if (!rpcStarted) {
        await _removeUploadedMedicineImage(uploadedImageUrl);
      }

      throw Exception(
        'Não foi possível editar o medicamento: ${e.message}',
      );
    } catch (e) {
      if (!rpcStarted) {
        await _removeUploadedMedicineImage(uploadedImageUrl);
      }

      rethrow;
    }
  }

  Future<void> updateMedicineStock(
    String medicineId,
    int newStock,
    bool inStock,
  ) async {
    if (medicineId.trim().isEmpty || newStock < 0) {
      throw ArgumentError(
        'O identificador do medicamento e o stock devem ser válidos.',
      );
    }

    if (inStock != (newStock > 0)) {
      throw ArgumentError(
        'O estado de disponibilidade deve corresponder à quantidade em stock.',
      );
    }

    try {
      final result = await _client.rpc(
        'farclik_atualizar_stock',
        params: {
          'p_medicamento_id': medicineId.trim(),
          'p_quantidade_stock': newStock,
        },
      );

      if (result != true) {
        throw Exception(
          'O Supabase não confirmou a actualização do stock.',
        );
      }
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível actualizar o stock: ${e.message}',
      );
    }
  }

  Future<void> updateMedicinePrice(
    String medicineId,
    double newPrice,
  ) async {
    if (medicineId.trim().isEmpty ||
        !newPrice.isFinite ||
        newPrice < 0) {
      throw ArgumentError(
        'O identificador do medicamento e o preço devem ser válidos.',
      );
    }

    try {
      final result = await _client.rpc(
        'farclik_atualizar_preco',
        params: {
          'p_medicamento_id': medicineId.trim(),
          'p_preco_kwanza': newPrice,
        },
      );

      if (result != true) {
        throw Exception(
          'O Supabase não confirmou a actualização do preço.',
        );
      }
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível actualizar o preço: ${e.message}',
      );
    }
  }

  Future<void> deleteMedicine(String medicineId) async {
    if (medicineId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador do medicamento é obrigatório.',
      );
    }

    try {
      final result = await _client.rpc(
        'farclik_remover_medicamento',
        params: {
          'p_medicamento_id': medicineId.trim(),
        },
      );

      if (result != true) {
        throw Exception(
          'O Supabase não confirmou a remoção do medicamento.',
        );
      }
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível remover o medicamento: ${e.message}',
      );
    }
  }

  // ============================================================
  // RESERVAS
  // ============================================================

  Future<void> updateReservationStatus(
    String reservationId,
    String newStatus,
  ) async {
    _unsupported(
      'Actualização do estado da reserva. '
      'A política RLS actual não permite esta operação.',
    );
  }

  // ============================================================
  // RECEITAS MÉDICAS
  // ============================================================

  Future<List<PrescriptionModel>> getPrescriptionsForPharmacy() async {
    _unsupported('Consulta de receitas médicas');
  }

  Future<void> updatePrescriptionStatus(
    String prescriptionId,
    String status,
    String? notes,
  ) async {
    _unsupported(
      'Actualização do estado das receitas médicas',
    );
  }

  // ============================================================
  // AVALIAÇÕES
  // ============================================================

  Future<void> submitReview(ReviewModel review) async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null) {
      throw Exception(
        'Inicia sessão para submeter uma avaliação.',
      );
    }

    if (review.reservationId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador da reserva é obrigatório.',
      );
    }

    if (!review.pharmacyRating.isFinite ||
        review.pharmacyRating < 1 ||
        review.pharmacyRating > 5 ||
        !review.appRating.isFinite ||
        review.appRating < 1 ||
        review.appRating > 5) {
      throw ArgumentError(
        'As avaliações devem estar entre 1 e 5.',
      );
    }

    try {
      await _client.rpc(
        'farclik_submeter_avaliacao',
        params: {
          'p_reservation_id': review.reservationId.trim(),
          'p_pharmacy_rating': review.pharmacyRating,
          'p_pharmacy_comment': review.pharmacyComment,
          'p_app_rating': review.appRating,
          'p_app_comment': review.appComment,
        },
      );
    } on PostgrestException catch (e) {
      throw Exception(
        'O Supabase não aceitou a avaliação: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Não foi possível submeter a avaliação: $e',
      );
    }
  }

  Future<List<ReviewModel>> getReviewsForPharmacy(
    String pharmacyId,
  ) async {
    if (pharmacyId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador da farmácia é obrigatório.',
      );
    }

    try {
      final response = await _client
          .from('avaliacoes')
          .select()
          .eq('pharmacy_id', pharmacyId.trim())
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(response)
          .map(ReviewModel.fromJson)
          .toList();
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível carregar as avaliações da farmácia: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao consultar as avaliações da farmácia: $e',
      );
    }
  }

  Future<List<ReviewModel>> getAllReviews() async {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null) {
      throw Exception(
        'Inicia sessão para consultar as avaliações.',
      );
    }

    try {
      // Esta operação destina-se ao painel administrativo.
      final profile = await _client
          .from('profiles')
          .select('role')
          .eq('id', currentUser.id)
          .maybeSingle();

      if (profile == null || profile['role'] != 'admin') {
        throw Exception(
          'Apenas administradores podem consultar todas as avaliações.',
        );
      }

      final response = await _client
          .from('avaliacoes')
          .select()
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(response)
          .map(ReviewModel.fromJson)
          .toList();
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível carregar as avaliações: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao consultar as avaliações: $e',
      );
    }
  }

  Future<void> moderateReview({
    required String reviewId,
    required String status,
    String? note,
  }) async {
    if (_client.auth.currentUser == null) {
      throw Exception(
        'Inicia sessão com a conta de administrador.',
      );
    }

    if (reviewId.trim().isEmpty) {
      throw ArgumentError(
        'O identificador da avaliação é obrigatório.',
      );
    }

    if (status != 'approved' && status != 'rejected') {
      throw ArgumentError(
        'O estado de moderação deve ser approved ou rejected.',
      );
    }

    try {
      final result = await _client.rpc(
        'farclik_moderar_avaliacao',
        params: {
          'p_review_id': reviewId.trim(),
          'p_status': status,
          'p_note': note?.trim().isEmpty == true
              ? null
              : note?.trim(),
        },
      );

      if (result != true) {
        throw Exception(
          'O Supabase não confirmou a moderação da avaliação.',
        );
      }
    } on PostgrestException catch (e) {
      throw Exception(
        'Não foi possível moderar a avaliação: ${e.message}',
      );
    } catch (e) {
      throw Exception(
        'Falha ao moderar a avaliação: $e',
      );
    }
  }

  // ignore: unused_element
  Future<void> _updatePharmacyAverageRating(
    String pharmacyId,
  ) async {
    // O recálculo é executado internamente pelas funções
    // farclik_submeter_avaliacao e farclik_moderar_avaliacao.
    // Não chamar directamente a função protegida no Flutter.
    throw UnsupportedError(
      'A média da farmácia é recalculada automaticamente pelo Supabase.',
    );
  }

  // ============================================================
  // NOTIFICAÇÕES ADMINISTRATIVAS
  // ============================================================

  Future<List<AdminNotificationModel>> getAdminNotifications() async {
    _unsupported(
      'Consulta de notificações administrativas',
    );
  }

  Future<void> markAdminNotificationRead(
    String notificationId,
  ) async {
    _unsupported(
      'Marcação de notificações administrativas',
    );
  }
}

// ============================================================
// PROVIDER
// ============================================================

final supabaseDatabaseServiceProvider =
    Provider<SupabaseDatabaseService>((ref) {
  return SupabaseDatabaseService();
});
