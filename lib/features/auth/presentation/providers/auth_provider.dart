
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/supabase_auth_service.dart';
import '../../../../core/services/supabase_database_service.dart';
import '../../../../core/services/supabase_storage_service.dart';
import '../../domain/user_model.dart';

final supabaseAuthServiceProvider =
    Provider<SupabaseAuthService>((ref) {
  return SupabaseAuthService();
});

final supabaseStorageServiceProvider =
    Provider<SupabaseStorageService>((ref) {
  return SupabaseStorageService();
});

class AuthState {
  final UserModel? user;
  final bool isLoading;
  final String? error;
  final bool isPasswordRecovery;
  final bool isInitialized;

  const AuthState({
    this.user,
    this.isLoading = false,
    this.error,
    this.isPasswordRecovery = false,
    this.isInitialized = true,
  });

  AuthState copyWith({
    UserModel? user,
    bool? isLoading,
    String? error,
    bool clearUser = false,
    bool clearError = false,
    bool? isPasswordRecovery,
    bool? isInitialized,
  }) {
    return AuthState(
      user: clearUser ? null : (user ?? this.user),
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      isPasswordRecovery:
          isPasswordRecovery ?? this.isPasswordRecovery,
      isInitialized: isInitialized ?? this.isInitialized,
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  final SupabaseAuthService _authService;
  final SupabaseDatabaseService _dbService;
  final SupabaseStorageService _storageService;

  StreamSubscription<dynamic>? _authSubscription;

  // Impede que eventos de autenticação antigos substituam
  // o estado produzido por eventos mais recentes.
  int _authEventVersion = 0;

  // Invalida leituras iniciadas antes de uma alteração do perfil.
  int _profileMutationVersion = 0;

  // Impede que eventos da mesma sessão interfiram numa
  // actualização de perfil ou fotografia em curso.
  bool _profileMutationInProgress = false;

  AuthNotifier(
    this._authService,
    this._dbService,
    this._storageService,
  ) : super(
          const AuthState(
            isLoading: true,
            isInitialized: false,
          ),
        ) {
    _authSubscription = _authService.authStateChanges.listen(
      _handleAuthEvent,
      onError: (Object error) {
        state = AuthState(
          user: state.user,
          isLoading: false,
          error: 'Ocorreu um erro no estado da autenticação.',
          isPasswordRecovery: state.isPasswordRecovery,
          isInitialized: true,
        );
      },
    );

    _initAuth();
  }

  static const Set<String> _validRoles = {
    'customer',
    'pharmacy',
    'admin',
  };

  String _friendlyAuthError(Object error) {
    final message = error.toString().toLowerCase();

    if (message.contains('invalid login credentials') ||
        message.contains('invalid_credentials') ||
        message.contains('invalid email or password') ||
        message.contains('user not found')) {
      return 'O e-mail ou a palavra-passe estão incorrectos. '
          'Verifique os seus dados e tente novamente.';
    }

    if (message.contains('email not confirmed')) {
      return 'Confirme o seu endereço de e-mail antes de iniciar sessão.';
    }

    if (message.contains('socketexception') ||
        message.contains('failed host lookup') ||
        message.contains('network') ||
        message.contains('connection') ||
        message.contains('timeout') ||
        message.contains('timed out')) {
      return 'Não foi possível estabelecer ligação. '
          'Verifique a sua Internet e tente novamente.';
    }

    if (message.contains('too many requests') ||
        message.contains('rate limit')) {
      return 'Foram realizadas demasiadas tentativas. '
          'Aguarde alguns instantes e tente novamente.';
    }

    if (error is StateError ||
        message.contains('profiles') ||
        message.contains('perfil') ||
        message.contains('role')) {
      return 'As credenciais foram aceites, mas não foi possível '
          'validar o perfil desta conta. Contacte o suporte FARCLIK.';
    }

    return 'Não foi possível iniciar sessão. '
        'Verifique os seus dados e tente novamente.';
  }

  Future<UserModel> _loadUserProfile(String id) async {
    final profile = await _dbService.getUserProfile(id);

    if (profile == null) {
      throw StateError(
        'O perfil desta conta não existe em public.profiles.',
      );
    }

    if (profile.id != id) {
      throw StateError(
        'O perfil devolvido não corresponde à conta autenticada.',
      );
    }

    final role = profile.role.trim().toLowerCase();

    if (!_validRoles.contains(role)) {
      throw StateError(
        'O perfil não tem uma função válida autorizada.',
      );
    }

    if (role != profile.role) {
      return UserModel(
        id: profile.id,
        email: profile.email,
        fullName: profile.fullName,
        phone: profile.phone,
        province: profile.province,
        district: profile.district,
        insuranceProvider: profile.insuranceProvider,
        role: role,
        pharmacyName: profile.pharmacyName,
        avatarPath: profile.avatarPath,
      );
    }

    return profile;
  }

  Future<bool> updateUserProfile({
    required String fullName,
    required String phone,
    required String province,
    required String district,
    String? insuranceProvider,
  }) async {
    final currentUser = _authService.currentUser;
    final existingUser = state.user;

    if (currentUser == null ||
        existingUser == null ||
        currentUser.id != existingUser.id) {
      state = state.copyWith(
        isLoading: false,
        error: 'A sessão não é válida. Inicie sessão novamente.',
      );
      return false;
    }

    if (state.isLoading || _profileMutationInProgress) {
      return false;
    }

    final mutationVersion = ++_profileMutationVersion;
    _profileMutationInProgress = true;

    state = state.copyWith(
      isLoading: true,
      clearError: true,
    );

    try {
      final updatedUser = UserModel(
        id: existingUser.id,
        email: existingUser.email,
        fullName: fullName.trim(),
        phone: phone.trim(),
        province: province.trim(),
        district: district.trim(),
        insuranceProvider:
            insuranceProvider?.trim().isEmpty == true
                ? null
                : insuranceProvider?.trim(),
        role: existingUser.role,
        pharmacyName: existingUser.pharmacyName,
        avatarPath: existingUser.avatarPath,
      );

      await _dbService.upsertUserProfile(updatedUser);

      if (_authService.currentUser?.id != existingUser.id ||
          mutationVersion != _profileMutationVersion) {
        return false;
      }

      final refreshedProfile =
          await _loadUserProfile(existingUser.id);

      if (_authService.currentUser?.id != existingUser.id ||
          mutationVersion != _profileMutationVersion) {
        return false;
      }

      state = AuthState(
        user: refreshedProfile,
        isPasswordRecovery: state.isPasswordRecovery,
      );

      return true;
    } catch (e) {
      if (_authService.currentUser?.id == existingUser.id &&
          mutationVersion == _profileMutationVersion) {
        state = AuthState(
          user: existingUser,
          isLoading: false,
          error: 'Não foi possível actualizar o perfil. '
              'Verifique os dados e tente novamente. Detalhes: $e',
          isPasswordRecovery: state.isPasswordRecovery,
        );
      }

      return false;
    } finally {
      if (mutationVersion == _profileMutationVersion) {
        _profileMutationInProgress = false;
      }
    }
  }

  Future<bool> updateUserAvatar({
    required Uint8List fileBytes,
    required String fileName,
  }) async {
    final currentUser = _authService.currentUser;
    final existingUser = state.user;

    if (currentUser == null ||
        existingUser == null ||
        currentUser.id != existingUser.id) {
      state = state.copyWith(
        isLoading: false,
        error: 'A sessão não é válida. Inicie sessão novamente.',
      );
      return false;
    }

    if (state.isLoading || _profileMutationInProgress) {
      return false;
    }

    if (existingUser.role != 'customer') {
      state = state.copyWith(
        error: 'Esta operação está disponível apenas para clientes.',
      );
      return false;
    }

    if (fileBytes.isEmpty) {
      state = state.copyWith(
        error: 'A fotografia seleccionada está vazia.',
      );
      return false;
    }

    final normalizedFileName = fileName.trim();
    final extensionIndex = normalizedFileName.lastIndexOf('.');

    if (extensionIndex < 0 ||
        extensionIndex == normalizedFileName.length - 1) {
      state = state.copyWith(
        error: 'A fotografia deve estar em formato JPEG, PNG ou WebP.',
      );
      return false;
    }

    final extension = normalizedFileName
        .substring(extensionIndex + 1)
        .toLowerCase();

    const allowedExtensions = {
      'jpg',
      'jpeg',
      'png',
      'webp',
    };

    if (!allowedExtensions.contains(extension)) {
      state = state.copyWith(
        error: 'Formato de fotografia não permitido. '
            'Utilize JPEG, PNG ou WebP.',
      );
      return false;
    }

    final mutationVersion = ++_profileMutationVersion;
    _profileMutationInProgress = true;

    state = state.copyWith(
      isLoading: true,
      clearError: true,
    );

    try {
      final avatarPath = await _storageService.uploadAvatar(
        userId: existingUser.id,
        fileBytes: fileBytes,
        fileName: normalizedFileName,
      );

      if (_authService.currentUser?.id != existingUser.id ||
          mutationVersion != _profileMutationVersion) {
        return false;
      }

      final updatedUser = UserModel(
        id: existingUser.id,
        email: existingUser.email,
        fullName: existingUser.fullName,
        phone: existingUser.phone,
        province: existingUser.province,
        district: existingUser.district,
        insuranceProvider: existingUser.insuranceProvider,
        role: existingUser.role,
        pharmacyName: existingUser.pharmacyName,
        avatarPath: avatarPath,
      );

      await _dbService.upsertUserProfile(updatedUser);

      if (_authService.currentUser?.id != existingUser.id ||
          mutationVersion != _profileMutationVersion) {
        return false;
      }

      // Confirma no Supabase que o caminho da fotografia
      // foi efectivamente persistido.
      final refreshedProfile =
          await _loadUserProfile(existingUser.id);

      if (_authService.currentUser?.id != existingUser.id ||
          mutationVersion != _profileMutationVersion) {
        return false;
      }

      if (refreshedProfile.avatarPath != avatarPath) {
        throw StateError(
          'O caminho da fotografia não foi confirmado na base de dados.',
        );
      }

      state = AuthState(
        user: refreshedProfile,
        isPasswordRecovery: state.isPasswordRecovery,
      );

      return true;
    } catch (e) {
      if (_authService.currentUser?.id == existingUser.id &&
          mutationVersion == _profileMutationVersion) {
        state = AuthState(
          user: existingUser,
          isLoading: false,
          error: 'Não foi possível actualizar a fotografia de perfil. '
              'Verifique a ligação e tente novamente. Detalhes: $e',
          isPasswordRecovery: state.isPasswordRecovery,
        );
      }

      return false;
    } finally {
      if (mutationVersion == _profileMutationVersion) {
        _profileMutationInProgress = false;
      }
    }
  }

  Future<void> _initAuth() async {
    final eventVersion = _authEventVersion;
    final mutationVersion = _profileMutationVersion;

    try {
      final currentUser = _authService.currentUser;

      if (currentUser == null) {
        if (eventVersion != _authEventVersion) return;

        if (!state.isPasswordRecovery) {
          state = const AuthState(
            isInitialized: true,
          );
        } else {
          state = state.copyWith(
            isLoading: false,
            isInitialized: true,
          );
        }
        return;
      }

      final profile = await _loadUserProfile(currentUser.id);

      if (eventVersion != _authEventVersion ||
          mutationVersion != _profileMutationVersion ||
          _authService.currentUser?.id != currentUser.id) {
        return;
      }

      state = AuthState(
        user: profile,
        isPasswordRecovery: state.isPasswordRecovery,
        isInitialized: true,
      );
    } catch (e) {
      if (eventVersion != _authEventVersion ||
          mutationVersion != _profileMutationVersion) {
        return;
      }

      final recovery = state.isPasswordRecovery;

      if (!recovery &&
          _authService.currentUser != null) {
        try {
          await _authService.signOut();
        } catch (_) {
          // O acesso permanece bloqueado.
        }
      }

      if (eventVersion != _authEventVersion) return;

      state = AuthState(
        isLoading: false,
        error: recovery
            ? null
            : 'Não foi possível validar o perfil desta conta. '
                'Contacte o suporte FARCLIK.',
        isPasswordRecovery: recovery,
        isInitialized: true,
      );
    }
  }

  Future<void> _handleAuthEvent(dynamic data) async {
    final eventVersion = ++_authEventVersion;
    final AuthChangeEvent event = data.event;

    final bool isRecovery =
        event == AuthChangeEvent.passwordRecovery;

    if (isRecovery) {
      state = state.copyWith(
        isPasswordRecovery: true,
        clearError: true,
      );
    }

    final user = data.session?.user;

    if (user == null) {
      if (event == AuthChangeEvent.signedOut) {
        // Invalida qualquer operação de perfil em curso.
        _profileMutationVersion++;
        _profileMutationInProgress = false;
        state = const AuthState();
      } else if (isRecovery) {
        state = state.copyWith(
          isLoading: false,
          isInitialized: true,
        );
      } else if (event == AuthChangeEvent.initialSession) {
        state = AuthState(
          isPasswordRecovery: state.isPasswordRecovery,
          isInitialized: true,
        );
      }
      return;
    }

    // Um evento da mesma sessão não deve substituir o resultado
    // de uma actualização de perfil ou fotografia em curso.
    if (_profileMutationInProgress &&
        state.user?.id == user.id) {
      return;
    }

    // Uma mudança efectiva de utilizador invalida operações antigas.
    if (state.user?.id != null &&
        state.user!.id != user.id) {
      _profileMutationVersion++;
      _profileMutationInProgress = false;
    }

    final mutationVersion = _profileMutationVersion;

    try {
      final profile = await _loadUserProfile(user.id);

      if (eventVersion != _authEventVersion ||
          mutationVersion != _profileMutationVersion ||
          _authService.currentUser?.id != user.id) {
        return;
      }

      state = AuthState(
        user: profile,
        isPasswordRecovery:
            isRecovery || state.isPasswordRecovery,
        isInitialized: true,
      );
    } catch (e) {
      if (eventVersion != _authEventVersion ||
          mutationVersion != _profileMutationVersion ||
          _authService.currentUser?.id != user.id) {
        return;
      }

      final recovery =
          isRecovery || state.isPasswordRecovery;

      if (!recovery && _authService.currentUser != null) {
        try {
          await _authService.signOut();
        } catch (_) {
          // Não conceder acesso sem perfil válido.
        }
      }

      if (eventVersion != _authEventVersion) return;

      state = AuthState(
        isLoading: false,
        error: recovery
            ? null
            : 'Não foi possível validar o perfil desta conta. '
                'Contacte o suporte FARCLIK.',
        isPasswordRecovery: recovery,
        isInitialized: true,
      );
    }
  }

  Future<bool> login(
    String email,
    String password,
  ) async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearUser: true,
    );

    User? authenticatedUser;

    try {
      final response =
          await _authService.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      authenticatedUser = response.user;

      if (authenticatedUser == null) {
        state = const AuthState(
          error: 'Não foi possível confirmar a conta autenticada.',
        );
        return false;
      }
    } catch (e) {
      state = AuthState(
        error: _friendlyAuthError(e),
      );
      return false;
    }

    try {
      final profile =
          await _loadUserProfile(authenticatedUser.id);

      if (_authService.currentUser?.id != authenticatedUser.id) {
        return false;
      }

      state = AuthState(user: profile);
      return true;
    } catch (e) {
      try {
        if (_authService.currentUser?.id == authenticatedUser.id) {
          await _authService.signOut();
        }
      } catch (_) {
        // O acesso continua bloqueado no estado local.
      }

      state = const AuthState(
        error: 'As credenciais foram aceites, mas não foi possível '
            'validar o perfil desta conta. Contacte o suporte FARCLIK.',
      );

      return false;
    }
  }

  Future<bool> register({
    required String fullName,
    required String email,
    required String password,
    required String phone,
    required String province,
    required String district,
    String role = 'customer',
    String? pharmacyName,
  }) async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
    );

    if (role != 'customer') {
      state = const AuthState(
        error: 'O registo público de farmácias ainda não está '
            'disponível. A activação de uma farmácia exige aprovação.',
      );
      return false;
    }

    try {
      final response = await _authService.signUp(
        email: email.trim(),
        password: password,
        userMetadata: {
          'full_name': fullName.trim(),
          'phone': phone.trim(),
          'province': province,
          'district': district,
        },
      );

      if (response.user == null) {
        state = const AuthState(
          error: 'O Supabase não devolveu um utilizador. '
              'Verifique a configuração do registo e a confirmação '
              'do e-mail.',
        );
        return false;
      }

      if (response.session != null) {
        final user = response.user!;

        try {
          final profile = await _loadUserProfile(user.id);

          if (_authService.currentUser?.id != user.id) {
            return false;
          }

          state = AuthState(user: profile);
        } catch (_) {
          try {
            if (_authService.currentUser?.id == user.id) {
              await _authService.signOut();
            }
          } catch (_) {
            // Não atribuir um papel fictício.
          }

          state = const AuthState(
            error: 'A conta foi criada, mas o perfil ainda não '
                'está disponível. Confirme a criação do perfil '
                'no Supabase antes de iniciar sessão.',
          );

          return false;
        }
      } else {
        state = const AuthState();
      }

      return true;
    } catch (e) {
      state = const AuthState(
        error: 'Não foi possível concluir o registo. '
            'Verifique os dados e tente novamente.',
      );
      return false;
    }
  }

  Future<bool> resetPassword(String email) async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
    );

    try {
      await _authService.resetPasswordForEmail(email.trim());

      state = state.copyWith(
        isLoading: false,
        clearError: true,
      );

      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: 'Não foi possível pedir a recuperação. '
            'Tente novamente.',
      );
      return false;
    }
  }

  Future<void> leavePasswordRecovery() async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
    );

    try {
      await _authService.signOut();
      state = const AuthState();
    } catch (e) {
      state = AuthState(
        user: state.user,
        isLoading: false,
        error: 'Não foi possível voltar ao início de sessão. '
            'Tente novamente.',
        isPasswordRecovery: state.isPasswordRecovery,
      );
      rethrow;
    }
  }

  Future<void> logout() async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
    );

    try {
      await _authService.signOut();
      state = const AuthState();
    } catch (e) {
      state = AuthState(
        user: state.user,
        isLoading: false,
        error: 'Não foi possível terminar a sessão. '
            'Tente novamente.',
        isPasswordRecovery: state.isPasswordRecovery,
      );
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
}

final authProvider =
    StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final authService = ref.watch(supabaseAuthServiceProvider);
  final dbService = ref.watch(supabaseDatabaseServiceProvider);
  final storageService = ref.watch(supabaseStorageServiceProvider);

  return AuthNotifier(
    authService,
    dbService,
    storageService,
  );
});
