import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../di/repository_providers.dart';
import '../env/app_config.dart';
import 'fcm_service.dart';

final firebaseMessagingProvider = Provider<FirebaseMessaging>(
  (ref) => FirebaseMessaging.instance,
);

final fcmServiceProvider = Provider<FcmService>((ref) {
  return FcmService(
    ref.watch(firebaseMessagingProvider),
    ref.watch(firebaseFirestoreProvider),
  );
});

/// Registers the device against the signed-in member.
///
/// No-op without Firebase, which is what lets the in-memory build run without
/// touching messaging at all.
final fcmRegistrationProvider = Provider<void>((ref) {
  if (!AppConfig.useFirebase) return;

  ref.listen(
    authStateProviderForFcm,
    (previous, next) {
      final uid = next.value;
      if (uid == null) return;
      ref.read(fcmServiceProvider).start(userId: uid);
    },
    fireImmediately: true,
  );
});

/// Narrowed to the uid so a display-name change does not re-register the token.
final authStateProviderForFcm = Provider<AsyncValue<String?>>((ref) {
  return ref.watch(
    _authUidProvider,
  );
});

final _authUidProvider = StreamProvider<String?>((ref) {
  return ref
      .watch(authRepositoryProvider)
      .authStateChanges()
      .map((user) => user?.uid);
});
