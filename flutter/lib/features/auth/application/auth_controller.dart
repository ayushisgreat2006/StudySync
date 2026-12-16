import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../data/auth_models.dart';
import '../data/auth_repository.dart';

enum AuthStatus { loading, signedOut, signedIn }

class AuthState {
  const AuthState({this.status = AuthStatus.loading, this.user, this.error, this.busy = false});

  final AuthStatus status;
  final AppUser? user;
  final String? error;
  final bool busy;

  AuthState copyWith({AuthStatus? status, AppUser? user, String? error, bool? busy, bool clearError = false}) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      error: clearError ? null : (error ?? this.error),
      busy: busy ?? this.busy,
    );
  }
}

final Provider<AuthRepository> authRepositoryProvider = Provider<AuthRepository>((Ref ref) {
  return AuthRepository(ref.watch(apiClientProvider), ref.watch(secureStoreProvider));
});

final StateNotifierProvider<AuthController, AuthState> authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((Ref ref) {
  return AuthController(ref.watch(authRepositoryProvider), ref);
});

class AuthController extends StateNotifier<AuthState> {
  AuthController(this._repo, this._ref) : super(const AuthState()) {
    bootstrap();
  }

  final AuthRepository _repo;
  final Ref _ref;

  Future<void> bootstrap() async {
    final AppUser? user = await _repo.me();
    if (user == null) {
      state = const AuthState(status: AuthStatus.signedOut);
      return;
    }
    state = AuthState(status: AuthStatus.signedIn, user: user);
    await _ref.read(socketServiceProvider).connect();
  }

  Future<bool> login(String email, String password) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final AppUser user = await _repo.login(email: email, password: password);
      state = AuthState(status: AuthStatus.signedIn, user: user);
      await _ref.read(socketServiceProvider).connect();
      return true;
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, error: e.message);
      return false;
    }
  }

  Future<bool> register({
    required String email,
    required String username,
    required String displayName,
    required String password,
    required String timezone,
  }) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final AppUser user = await _repo.register(
        email: email,
        username: username,
        displayName: displayName,
        password: password,
        timezone: timezone,
      );
      state = AuthState(status: AuthStatus.signedIn, user: user);
      await _ref.read(socketServiceProvider).connect();
      return true;
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, error: e.message);
      return false;
    }
  }

  Future<void> updateProfile(Map<String,dynamic> fields) async {
    final user = await _repo.updateProfile(fields);
    if (mounted && state.user?.id == user.id) state = state.copyWith(user: user);
  }

  Future<void> logout() async {
    await _repo.logout();
    await _ref.read(socketServiceProvider).disconnect();
    state = const AuthState(status: AuthStatus.signedOut);
  }

  /// Returns 'real', 'decoy' or null. Wrong passwords never show a hint.
  Future<String?> verifyChatPassword(String password) => _repo.verifyChatPassword(password);

  Future<void> setChatPassword(String password, {String? decoy}) =>
      _repo.setChatPassword(password, decoy: decoy);

  void clearError() => state = state.copyWith(clearError: true);
}
