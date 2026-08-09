import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/in_memory/in_memory_backend.dart';
import '../../data/in_memory/stub_booking_parser.dart';
import '../../features/auth/data/firebase_auth_repository.dart';
import '../../features/auth/domain/auth_repository.dart';
import '../../features/gym/data/firestore_gym_repository.dart';
import '../../features/gym/domain/gym_repository.dart';
import '../../features/membership/data/firestore_membership_repository.dart';
import '../../features/membership/domain/membership_repository.dart';
import '../../features/reservation/data/firestore_reservation_repository.dart';
import '../../features/reservation/data/functions_booking_parser.dart';
import '../../features/reservation/domain/booking_parser.dart';
import '../../features/reservation/domain/reservation_repository.dart';
import '../env/app_config.dart';

/// The single place that decides which backend is live.
///
/// Everything above this file depends only on the domain interfaces, so
/// switching to Firebase is a `--dart-define`, not a refactor. Tests override
/// these providers directly.

final firebaseAuthProvider = Provider<fb.FirebaseAuth>(
  (ref) => fb.FirebaseAuth.instance,
);

final firebaseFirestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instance,
);

/// Pinned to Seoul so the Function runs beside Firestore rather than a
/// continent away — the round trip is already model-bound, no need to add
/// transatlantic latency to it.
final firebaseFunctionsProvider = Provider<FirebaseFunctions>(
  (ref) => FirebaseFunctions.instanceFor(region: 'asia-northeast3'),
);

final inMemoryBackendProvider = Provider<InMemoryBackend>((ref) {
  final backend = InMemoryBackend();
  ref.onDispose(backend.dispose);
  return backend;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (AppConfig.useFirebase) {
    return FirebaseAuthRepository(
      ref.watch(firebaseAuthProvider),
      ref.watch(firebaseFirestoreProvider),
    );
  }
  final repository = InMemoryAuthRepository();
  ref.onDispose(repository.dispose);
  return repository;
});

final gymRepositoryProvider = Provider<GymRepository>((ref) {
  return AppConfig.useFirebase
      ? FirestoreGymRepository(ref.watch(firebaseFirestoreProvider))
      : InMemoryGymRepository(ref.watch(inMemoryBackendProvider));
});

final membershipRepositoryProvider = Provider<MembershipRepository>((ref) {
  return AppConfig.useFirebase
      ? FirestoreMembershipRepository(ref.watch(firebaseFirestoreProvider))
      : InMemoryMembershipRepository(ref.watch(inMemoryBackendProvider));
});

final reservationRepositoryProvider = Provider<ReservationRepository>((ref) {
  return AppConfig.useFirebase
      ? FirestoreReservationRepository(ref.watch(firebaseFirestoreProvider))
      : InMemoryReservationRepository(ref.watch(inMemoryBackendProvider));
});

/// Natural-language booking. Without Firebase this is a small on-device parser,
/// so the flow — and its tests — run with no backend at all.
final bookingParserProvider = Provider<BookingParser>((ref) {
  return AppConfig.useFirebase
      ? FunctionsBookingParser(ref.watch(firebaseFunctionsProvider))
      : const StubBookingParser();
});
