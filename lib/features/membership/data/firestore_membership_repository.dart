import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/error/app_exception.dart';
import '../../../data/firebase/firestore_mappers.dart';
import '../domain/membership.dart';
import '../domain/membership_repository.dart';

class FirestoreMembershipRepository implements MembershipRepository {
  FirestoreMembershipRepository(this._firestore);

  final FirebaseFirestore _firestore;

  /// Document id is the gym id, so registering the same gym twice overwrites
  /// rather than duplicating — and [register] refuses outright.
  CollectionReference<Map<String, dynamic>> _collection(String userId) =>
      _firestore.collection('users').doc(userId).collection('memberships');

  @override
  Stream<List<Membership>> watchMyMemberships(String userId) =>
      _collection(userId).snapshots().map(
            (snapshot) => snapshot.docs
                .map((doc) => membershipFromMap(userId, doc.id, doc.data()))
                .toList(growable: false),
          );

  @override
  Stream<Membership?> watchMembership({
    required String userId,
    required String gymId,
  }) =>
      _collection(userId).doc(gymId).snapshots().map((doc) {
        final data = doc.data();
        return data == null ? null : membershipFromMap(userId, gymId, data);
      });

  @override
  Future<void> register(Membership membership) async {
    final ref = _collection(membership.userId).doc(membership.gymId);
    final existing = await ref.get();
    if (existing.exists) throw const GymAlreadyRegisteredException();
    await ref.set(membershipToMap(membership));
  }
}
