
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseStorageService {
  SupabaseStorageService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  static const String prescriptionsBucket = 'receitas-medicas';
  static const String avatarsBucket = 'avatars';
  static const String pharmacyLogosBucket = 'pharmacies';

  /// O envio de receitas médicas está temporariamente indisponível.
  ///
  /// Nesta fase, o cliente deve apresentar a receita presencialmente
  /// na farmácia, quando esta for exigida.
  ///
  /// O método é mantido para compatibilidade com chamadas existentes.
  Future<String> uploadPrescription({
    required String userId,
    required Uint8List fileBytes,
    required String fileName,
    String contentType = 'image/jpeg',
  }) async {
    throw StateError(
      'O envio de receitas médicas está indisponível. '
      'Apresente a receita directamente na farmácia, quando exigida.',
    );
  }

  /// Envia uma nova fotografia de perfil sem substituir ficheiros anteriores.
  ///
  /// Cada envio recebe um caminho único para evitar reutilização de cache.
  /// O caminho devolvido deve ser persistido no perfil do utilizador.
  Future<String> uploadAvatar({
    required String userId,
    required Uint8List fileBytes,
    required String fileName,
  }) async {
    _validateAuthenticatedUser(userId);

    if (fileBytes.isEmpty) {
      throw ArgumentError('O ficheiro do avatar está vazio.');
    }

    final extension = _getValidatedExtension(fileName);
    final contentType = _getAvatarContentType(extension);

    final uniqueName =
        'avatar_${DateTime.now().microsecondsSinceEpoch}.$extension';

    final path = '$userId/avatars/$uniqueName';

    await _client.storage.from(avatarsBucket).uploadBinary(
          path,
          fileBytes,
          fileOptions: FileOptions(
            cacheControl: '3600',
            contentType: contentType,
            upsert: false,
          ),
        );

    return path;
  }

  /// Devolve um URL temporário para um objecto de um bucket privado.
  ///
  /// O URL expira após o tempo indicado.
  Future<String> createSignedUrl({
    required String bucket,
    required String path,
    int expiresInSeconds = 300,
  }) async {
    if (path.trim().isEmpty) {
      throw ArgumentError('O caminho do ficheiro é obrigatório.');
    }

    return _client.storage.from(bucket).createSignedUrl(
          path,
          expiresInSeconds,
        );
  }

  /// Mantido para compatibilidade com chamadas existentes.
  ///
  /// Só funciona com objectos de buckets públicos.
  String getPublicUrl(String bucket, String path) {
    return _client.storage.from(bucket).getPublicUrl(path);
  }

  void _validateAuthenticatedUser(String userId) {
    final currentUser = _client.auth.currentUser;

    if (currentUser == null) {
      throw Exception(
        'Inicia sessão antes de enviar ficheiros.',
      );
    }

    if (currentUser.id != userId) {
      throw Exception(
        'O utilizador autenticado não corresponde ao proprietário do ficheiro.',
      );
    }
  }

  String _getValidatedExtension(String fileName) {
    final normalized = fileName.trim();
    final index = normalized.lastIndexOf('.');

    if (index < 0 || index == normalized.length - 1) {
      throw ArgumentError(
        'A fotografia deve estar em formato JPEG, PNG ou WebP.',
      );
    }

    final extension = normalized.substring(index + 1).toLowerCase();

    const allowedExtensions = {
      'jpg',
      'jpeg',
      'png',
      'webp',
    };

    if (!allowedExtensions.contains(extension)) {
      throw ArgumentError(
        'Formato de fotografia não permitido. '
        'Utilize JPEG, PNG ou WebP.',
      );
    }

    return extension;
  }

  String _getAvatarContentType(String extension) {
    switch (extension) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        throw ArgumentError('Formato de fotografia não suportado.');
    }
  }
}
