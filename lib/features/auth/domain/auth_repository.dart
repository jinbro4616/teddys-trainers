import 'app_user.dart';

abstract interface class AuthRepository {
  /// Emits the signed-in member, or null when signed out. Emits at least once
  /// on subscribe so the router can decide where to send the user.
  Stream<AppUser?> authStateChanges();

  AppUser? get currentUser;

  Future<AppUser> signInWithGoogle();

  Future<AppUser> signInWithApple();

  /// Not implemented yet.
  ///
  /// Firebase Auth has no Kakao provider, so this needs a Cloud Functions
  /// custom-token exchange: the app sends the Kakao access token, the function
  /// verifies it against Kakao and mints a Firebase token. That server work is
  /// deferred, so this throws [ProviderNotSupportedException] and the login
  /// screen surfaces the message. Filling in this one method is the whole job
  /// when Kakao is picked back up.
  Future<AppUser> signInWithKakao();

  Future<void> signOut();
}
