import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/time/kst.dart';
import '../../../data/firebase/firestore_mappers.dart';
import '../../gym/domain/gym.dart';
import '../../membership/domain/membership.dart';
import '../domain/class_session.dart';
import '../domain/reservation.dart';
import '../domain/reservation_repository.dart';
import '../domain/reservation_rules.dart';

/// Firestore-backed booking.
///
/// Both mutations run inside `runTransaction`, which is a hard requirement
/// rather than a preference:
///
/// * `WriteBatch` is atomic but cannot read or test a condition, so it cannot
///   enforce the 25-seat cap.
/// * `FieldValue.increment(1)` is atomic but has no ceiling — five members
///   booking the last seat at once would take the count to 29.
///
/// A transaction gives optimistic concurrency: the session counter document is
/// read inside it, and a concurrent commit forces an automatic retry.
class FirestoreReservationRepository implements ReservationRepository {
  FirestoreReservationRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _reservations =>
      _firestore.collection('reservations');

  DocumentReference<Map<String, dynamic>> _gymRef(String gymId) =>
      _firestore.collection('gyms').doc(gymId);

  DocumentReference<Map<String, dynamic>> _sessionRef(
          String gymId, String sessionId) =>
      _gymRef(gymId).collection('sessions').doc(sessionId);

  DocumentReference<Map<String, dynamic>> _membershipRef(
          String userId, String gymId) =>
      _firestore
          .collection('users')
          .doc(userId)
          .collection('memberships')
          .doc(gymId);

  @override
  Stream<Map<String, int>> watchReservedCounts({
    required String gymId,
    required String dateKey,
  }) {
    return _gymRef(gymId)
        .collection('sessions')
        .where('dateKey', isEqualTo: dateKey)
        .snapshots()
        .map((snapshot) {
      final counts = <String, int>{};
      for (final doc in snapshot.docs) {
        final value = doc.data()['reservedCount'];
        counts[doc.id] = value is num ? value.toInt() : 0;
      }
      return counts;
    });
  }

  @override
  Stream<Map<String, Reservation>> watchMyReservations({
    required String userId,
    required String gymId,
    required String dateKey,
  }) {
    return _reservations
        .where('userId', isEqualTo: userId)
        .where('gymId', isEqualTo: gymId)
        .where('dateKey', isEqualTo: dateKey)
        .where('status', isEqualTo: ReservationStatus.reserved.name)
        .snapshots()
        .map((snapshot) {
      final mine = <String, Reservation>{};
      for (final doc in snapshot.docs) {
        final reservation = reservationFromMap(doc.data());
        mine[reservation.sessionId] = reservation;
      }
      return mine;
    });
  }

  @override
  Future<void> reserve({
    required String userId,
    required ClassSession session,
  }) async {
    final gymRef = _gymRef(session.gymId);
    final sessionRef = _sessionRef(session.gymId, session.id);
    final membershipRef = _membershipRef(userId, session.gymId);
    final reservationRef = _reservations.doc(
      Reservation.buildId(
        userId: userId,
        gymId: session.gymId,
        dateKey: session.dateKey,
        classTimeId: session.classTimeId,
      ),
    );

    await _firestore.runTransaction((tx) async {
      // Firestore requires every read to precede every write in a transaction.
      final gymSnap = await tx.get(gymRef);
      final sessionSnap = await tx.get(sessionRef);
      final membershipSnap = await tx.get(membershipRef);
      final reservationSnap = await tx.get(reservationRef);

      final gymData = gymSnap.data();
      if (gymData == null) throw const MembershipNotFoundException();
      final gym = gymFromMap(gymSnap.id, gymData);

      final membershipData = membershipSnap.data();
      if (membershipData == null) throw const MembershipNotFoundException();
      final membership =
          membershipFromMap(userId, session.gymId, membershipData);

      final sessionData = sessionSnap.data();
      final reservedCount = sessionData == null
          ? 0
          : (sessionData['reservedCount'] as num?)?.toInt() ?? 0;
      // Capacity is snapshotted on first booking so that later edits to the
      // gym's schedule cannot retroactively overbook a session.
      final capacity = sessionData == null
          ? _capacityOf(gym, session.classTimeId)
          : (sessionData['capacity'] as num?)?.toInt() ??
              _capacityOf(gym, session.classTimeId);

      final current = ClassSession(
        gymId: session.gymId,
        dateKey: session.dateKey,
        classTimeId: session.classTimeId,
        startAt: session.startAt,
        capacity: capacity,
        reservedCount: reservedCount,
      );

      final reservationData = reservationSnap.data();
      final existing =
          reservationData == null ? null : reservationFromMap(reservationData);

      final consumesCount = ReservationRules.checkCanReserve(
        membership: membership,
        session: current,
        existing: existing,
      );

      tx.set(
        sessionRef,
        {
          'gymId': session.gymId,
          'dateKey': session.dateKey,
          'classTimeId': session.classTimeId,
          'startAt': Timestamp.fromDate(session.startAt),
          'capacity': capacity,
          // Written as the value read plus one, never FieldValue.increment:
          // increment would drop this field out of conflict detection and the
          // capacity check above would stop meaning anything.
          'reservedCount': reservedCount + 1,
        },
        SetOptions(merge: true),
      );

      tx.set(
        reservationRef,
        reservationToMap(
          Reservation(
            userId: userId,
            gymId: session.gymId,
            dateKey: session.dateKey,
            classTimeId: session.classTimeId,
            startAt: session.startAt,
            status: ReservationStatus.reserved,
            membershipType: membership.type,
            countConsumed: consumesCount,
            createdAt: nowUtc(),
          ),
        ),
      );

      if (consumesCount && membership is CountMembership) {
        tx.update(membershipRef, {'usedCount': membership.usedCount + 1});
      }
    });
  }

  @override
  Future<void> cancel({
    required String userId,
    required String gymId,
    required String dateKey,
    required String classTimeId,
  }) async {
    final sessionId = ClassSession.buildId(dateKey, classTimeId);
    final sessionRef = _sessionRef(gymId, sessionId);
    final membershipRef = _membershipRef(userId, gymId);
    final reservationRef = _reservations.doc(
      Reservation.buildId(
        userId: userId,
        gymId: gymId,
        dateKey: dateKey,
        classTimeId: classTimeId,
      ),
    );

    await _firestore.runTransaction((tx) async {
      final reservationSnap = await tx.get(reservationRef);
      final sessionSnap = await tx.get(sessionRef);
      final membershipSnap = await tx.get(membershipRef);

      final reservationData = reservationSnap.data();
      final existing =
          reservationData == null ? null : reservationFromMap(reservationData);

      // Returns false when it was already cancelled — bail out instead of
      // refunding the class a second time.
      if (!ReservationRules.checkCanCancel(existing)) return;

      tx.update(reservationRef, {
        'status': ReservationStatus.cancelled.name,
        'cancelledAt': Timestamp.fromDate(nowUtc()),
      });

      final reservedCount =
          (sessionSnap.data()?['reservedCount'] as num?)?.toInt() ?? 0;
      final next = reservedCount - 1;
      tx.set(
        sessionRef,
        {'reservedCount': next < 0 ? 0 : next},
        SetOptions(merge: true),
      );

      // Refund based on what this booking actually spent, not on the pass the
      // member holds now.
      if (existing!.countConsumed) {
        final membershipData = membershipSnap.data();
        if (membershipData != null) {
          final membership = membershipFromMap(userId, gymId, membershipData);
          if (membership is CountMembership) {
            final restored = membership.usedCount - 1;
            tx.update(membershipRef, {'usedCount': restored < 0 ? 0 : restored});
          }
        }
      }
    });
  }

  int _capacityOf(Gym gym, String classTimeId) {
    for (final classTime in gym.classTimes) {
      if (classTime.id == classTimeId) return gym.capacityOf(classTime);
    }
    return gym.defaultCapacity;
  }
}
