import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../core/error/app_exception.dart';
import '../domain/app_user.dart';
import '../domain/auth_repository.dart';

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._auth, this._firestore);

  final fb.FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  bool _googleInitialized = false;

  @override
  AppUser? get currentUser => _toAppUser(_auth.currentUser);

  @override
  Stream<AppUser?> authStateChanges() =>
      _auth.authStateChanges().map(_toAppUser);

  AppUser? _toAppUser(fb.User? user) {
    if (user == null) return null;
    return AppUser(
      uid: user.uid,
      displayName: user.displayName?.trim().isNotEmpty == true
          ? user.displayName!
          : '회원',
      provider: _providerOf(user),
      email: user.email,
      photoUrl: user.photoURL,
    );
  }

  AuthProviderType _providerOf(fb.User user) {
    for (final info in user.providerData) {
      switch (info.providerId) {
        case 'google.com':
          return AuthProviderType.google;
        case 'apple.com':
          return AuthProviderType.apple;
      }
    }
    return AuthProviderType.google;
  }

  // --- Google ---------------------------------------------------------------

  @override
  Future<AppUser> signInWithGoogle() async {
    try {
      // google_sign_in 7.x requires initialize() exactly once before use, and
      // replaced the old signIn() with authenticate().
      if (!_googleInitialized) {
        await GoogleSignIn.instance.initialize();
        _googleInitialized = true;
      }

      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const AuthFailedException('구글 인증 토큰을 받지 못했습니다.');
      }

      final credential = fb.GoogleAuthProvider.credential(idToken: idToken);
      final result = await _auth.signInWithCredential(credential);
      return _finishSignIn(result, AuthProviderType.google);
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthCancelledException();
      }
      throw AuthFailedException('구글 로그인에 실패했습니다. (${error.code.name})');
    } on fb.FirebaseAuthException catch (error) {
      throw AuthFailedException('구글 로그인에 실패했습니다. (${error.code})');
    }
  }

  // --- Apple ----------------------------------------------------------------

  @override
  Future<AppUser> signInWithApple() async {
    if (!kIsWeb && !Platform.isIOS && !Platform.isMacOS) {
      throw const ProviderNotSupportedException('Apple');
    }
    try {
      // Apple requires the nonce to be sent hashed and verified raw.
      final rawNonce = _randomNonce();
      final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();

      final appleCredential = await SignInWithApple.getAppleIDCredential(
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );

      final identityToken = appleCredential.identityToken;
      if (identityToken == null) {
        throw const AuthFailedException('Apple 인증 토큰을 받지 못했습니다.');
      }

      final credential = fb.OAuthProvider('apple.com').credential(
        idToken: identityToken,
        rawNonce: rawNonce,
      );
      final result = await _auth.signInWithCredential(credential);

      // Apple hands over the name only on the very first sign-in.
      final givenName = appleCredential.givenName;
      final familyName = appleCredential.familyName;
      if (result.user?.displayName == null &&
          (givenName != null || familyName != null)) {
        await result.user?.updateDisplayName(
          [familyName, givenName].whereType<String>().join(),
        );
        await result.user?.reload();
      }

      return _finishSignIn(result, AuthProviderType.apple);
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code == AuthorizationErrorCode.canceled) {
        throw const AuthCancelledException();
      }
      throw AuthFailedException('Apple 로그인에 실패했습니다. (${error.code.name})');
    } on fb.FirebaseAuthException catch (error) {
      throw AuthFailedException('Apple 로그인에 실패했습니다. (${error.code})');
    }
  }

  // --- Kakao ----------------------------------------------------------------

  @override
  Future<AppUser> signInWithKakao() async {
    // Deferred: needs a Cloud Functions custom-token exchange because Firebase
    // Auth has no Kakao provider. See AuthRepository.signInWithKakao.
    throw const ProviderNotSupportedException('카카오');
  }

  // --- Shared ---------------------------------------------------------------

  @override
  Future<void> signOut() async {
    if (_googleInitialized) {
      await GoogleSignIn.instance.signOut();
    }
    await _auth.signOut();
  }

  /// Upserts the member document so the rest of the app can rely on it, then
  /// returns the domain user.
  Future<AppUser> _finishSignIn(
    fb.UserCredential result,
    AuthProviderType provider,
  ) async {
    final user = result.user;
    if (user == null) throw const AuthFailedException();

    await _firestore.collection('users').doc(user.uid).set({
      'displayName': user.displayName ?? '회원',
      'email': user.email,
      'photoUrl': user.photoURL,
      'provider': provider.name,
      if (result.additionalUserInfo?.isNewUser ?? false)
        'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return _toAppUser(user)!;
  }

  String _randomNonce([int length = 32]) {
    const charset =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => charset[random.nextInt(charset.length)],
    ).join();
  }
}
