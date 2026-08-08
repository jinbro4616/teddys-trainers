import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/repository_providers.dart';
import '../domain/app_user.dart';

/// The signed-in member, or null. The router gates on this.
final authStateProvider = StreamProvider<AppUser?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

/// Convenience for screens that are only reachable when signed in.
final currentUserProvider = Provider<AppUser?>((ref) {
  return ref.watch(authStateProvider).value;
});

/// Drives the login buttons. Errors surface through [AsyncValue] so the screen
/// can show them without try/catch at the call site.
class AuthController extends AsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  Future<void> signInWithGoogle() => _run(
        () => ref.read(authRepositoryProvider).signInWithGoogle(),
      );

  Future<void> signInWithApple() => _run(
        () => ref.read(authRepositoryProvider).signInWithApple(),
      );

  Future<void> signInWithKakao() => _run(
        () => ref.read(authRepositoryProvider).signInWithKakao(),
      );

  Future<void> signOut() => _run(
        () => ref.read(authRepositoryProvider).signOut(),
      );

  Future<void> _run(Future<void> Function() action) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(action);
  }
}

final authControllerProvider =
    AsyncNotifierProvider<AuthController, void>(AuthController.new);
