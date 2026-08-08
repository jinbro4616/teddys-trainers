import 'package:flutter/foundation.dart';

enum AuthProviderType {
  google('Google'),
  apple('Apple'),
  kakao('카카오');

  const AuthProviderType(this.displayName);

  final String displayName;
}

@immutable
class AppUser {
  const AppUser({
    required this.uid,
    required this.displayName,
    required this.provider,
    this.email,
    this.photoUrl,
  });

  final String uid;
  final String displayName;
  final AuthProviderType provider;
  final String? email;
  final String? photoUrl;

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.uid == uid &&
      other.displayName == displayName &&
      other.provider == provider &&
      other.email == email &&
      other.photoUrl == photoUrl;

  @override
  int get hashCode => Object.hash(uid, displayName, provider, email, photoUrl);
}
