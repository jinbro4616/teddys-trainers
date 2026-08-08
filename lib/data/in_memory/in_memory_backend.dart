import 'dart:async';

import '../../core/error/app_exception.dart';
import '../../core/time/kst.dart';
import '../../features/auth/domain/app_user.dart';
import '../../features/auth/domain/auth_repository.dart';
import '../../features/gym/domain/class_time.dart';
import '../../features/gym/domain/gym.dart';
import '../../features/gym/domain/gym_repository.dart';
import '../../features/membership/domain/membership.dart';
import '../../features/membership/domain/membership_repository.dart';
import '../../features/reservation/domain/class_session.dart';
import '../../features/reservation/domain/reservation.dart';
import '../../features/reservation/domain/reservation_repository.dart';
import '../../features/reservation/domain/reservation_rules.dart';

/// An in-memory stand-in for Firestore.
///
/// The Firebase project does not exist yet, so this backend lets the whole
/// flow run and be tested today. It enforces the same [ReservationRules] the
/// Firestore implementation does, which is also what makes it a useful test
/// double rather than just a demo.
///
/// State lives for the lifetime of the process — signing out and restarting
/// starts clean. Persistence is Firestore's job.
class InMemoryBackend {
  InMemoryBackend({List<Gym>? gyms}) : _gyms = gyms ?? seedGyms();

  final List<Gym> _gyms;
  final Map<String, Map<String, Membership>> _membershipsByUser = {};
  final Map<String, Reservation> _reservations = {};

  final StreamController<void> _changes = StreamController<void>.broadcast();

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Emits [read] now and again after every mutation.
  Stream<T> _watch<T>(T Function() read) async* {
    yield read();
    yield* _changes.stream.map((_) => read());
  }

  void dispose() => _changes.close();

  // --- Reads used by the repositories ---------------------------------------

  Gym? _gymOf(String gymId) {
    for (final gym in _gyms) {
      if (gym.id == gymId) return gym;
    }
    return null;
  }

  Membership? _membershipOf(String userId, String gymId) =>
      _membershipsByUser[userId]?[gymId];

  /// Booking counts derived from live reservations, so a count can never drift
  /// away from the bookings that produced it.
  Map<String, int> _countsFor(String gymId, String dateKey) {
    final counts = <String, int>{};
    for (final reservation in _reservations.values) {
      if (reservation.gymId != gymId ||
          reservation.dateKey != dateKey ||
          !reservation.isActive) {
        continue;
      }
      counts.update(reservation.sessionId, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  int _capacityFor(Gym gym, String classTimeId) {
    for (final classTime in gym.classTimes) {
      if (classTime.id == classTimeId) return gym.capacityOf(classTime);
    }
    return gym.defaultCapacity;
  }

  // --- Mutations ------------------------------------------------------------

  void _putMembership(Membership membership) {
    _membershipsByUser
        .putIfAbsent(membership.userId, () => {})[membership.gymId] = membership;
  }

  /// Books a session. Mirrors the Firestore transaction: every input is
  /// re-read here rather than trusted from the caller, so a stale seat count
  /// on screen cannot be used to overbook.
  void reserve({required String userId, required ClassSession requested}) {
    final gym = _gymOf(requested.gymId);
    if (gym == null) throw const MembershipNotFoundException();

    final membership = _membershipOf(userId, requested.gymId);
    if (membership == null) throw const MembershipNotFoundException();

    final counts = _countsFor(requested.gymId, requested.dateKey);
    final session = ClassSession(
      gymId: requested.gymId,
      dateKey: requested.dateKey,
      classTimeId: requested.classTimeId,
      startAt: requested.startAt,
      capacity: _capacityFor(gym, requested.classTimeId),
      reservedCount: counts[requested.id] ?? 0,
    );

    final reservationId = Reservation.buildId(
      userId: userId,
      gymId: requested.gymId,
      dateKey: requested.dateKey,
      classTimeId: requested.classTimeId,
    );
    final existing = _reservations[reservationId];

    final consumesCount = ReservationRules.checkCanReserve(
      membership: membership,
      session: session,
      existing: existing,
    );

    _reservations[reservationId] = Reservation(
      userId: userId,
      gymId: requested.gymId,
      dateKey: requested.dateKey,
      classTimeId: requested.classTimeId,
      startAt: requested.startAt,
      status: ReservationStatus.reserved,
      membershipType: membership.type,
      countConsumed: consumesCount,
      createdAt: nowUtc(),
    );

    if (consumesCount && membership is CountMembership) {
      _putMembership(membership.copyWith(usedCount: membership.usedCount + 1));
    }

    _notify();
  }

  void cancel({
    required String userId,
    required String gymId,
    required String dateKey,
    required String classTimeId,
  }) {
    final reservationId = Reservation.buildId(
      userId: userId,
      gymId: gymId,
      dateKey: dateKey,
      classTimeId: classTimeId,
    );
    final existing = _reservations[reservationId];

    // Already cancelled: stop here rather than refunding the class twice.
    if (!ReservationRules.checkCanCancel(existing)) return;

    _reservations[reservationId] = existing!.cancel(nowUtc());

    if (existing.countConsumed) {
      final membership = _membershipOf(userId, gymId);
      if (membership is CountMembership) {
        final restored = membership.usedCount - 1;
        _putMembership(
          membership.copyWith(usedCount: restored < 0 ? 0 : restored),
        );
      }
    }

    _notify();
  }

  /// Two boxes with deliberately different schedules, so per-gym class times
  /// are visibly doing something rather than looking hard-coded.
  static List<Gym> seedGyms() => [
        const Gym(
          id: 'box-gangnam',
          name: '크로스핏 강남 박스',
          address: '서울 강남구 테헤란로 123',
          description: '기본 시간표(8개 슬롯) · 정원 25명',
        ),
        Gym(
          id: 'box-seongsu',
          name: '크로스핏 성수 박스',
          address: '서울 성동구 아차산로 45',
          description: '센터 커스텀 시간표 · 정원 15명 · 일요일 휴무',
          defaultCapacity: 15,
          classTimes: const [
            ClassTime(
              id: '0700',
              hour: 7,
              minute: 0,
              label: '모닝 WOD',
              weekdays: [1, 2, 3, 4, 5],
            ),
            ClassTime(id: '0900', hour: 9, minute: 0, label: '오픈짐'),
            ClassTime(id: '1800', hour: 18, minute: 0, label: 'WOD'),
            ClassTime(
              id: '2000',
              hour: 20,
              minute: 0,
              label: '체력 강화',
              capacity: 8,
              weekdays: [1, 3, 5],
            ),
          ],
        ),
      ];
}

// --- Repository implementations ---------------------------------------------

class InMemoryAuthRepository implements AuthRepository {
  InMemoryAuthRepository();

  final StreamController<AppUser?> _controller =
      StreamController<AppUser?>.broadcast();

  AppUser? _current;

  @override
  AppUser? get currentUser => _current;

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield _current;
    yield* _controller.stream;
  }

  AppUser _signIn(AuthProviderType provider) {
    final user = AppUser(
      uid: 'dev-${provider.name}-user',
      displayName: '테스트 회원',
      provider: provider,
      email: 'member@example.com',
    );
    _current = user;
    _controller.add(user);
    return user;
  }

  @override
  Future<AppUser> signInWithGoogle() async => _signIn(AuthProviderType.google);

  @override
  Future<AppUser> signInWithApple() async => _signIn(AuthProviderType.apple);

  @override
  Future<AppUser> signInWithKakao() async =>
      throw const ProviderNotSupportedException('카카오');

  @override
  Future<void> signOut() async {
    _current = null;
    _controller.add(null);
  }

  void dispose() => _controller.close();
}

class InMemoryGymRepository implements GymRepository {
  InMemoryGymRepository(this._backend);

  final InMemoryBackend _backend;

  @override
  Stream<List<Gym>> watchGyms() =>
      _backend._watch(() => List.unmodifiable(_backend._gyms));

  @override
  Stream<Gym?> watchGym(String gymId) =>
      _backend._watch(() => _backend._gymOf(gymId));

  @override
  Future<Gym?> findGym(String gymId) async => _backend._gymOf(gymId);
}

class InMemoryMembershipRepository implements MembershipRepository {
  InMemoryMembershipRepository(this._backend);

  final InMemoryBackend _backend;

  @override
  Stream<List<Membership>> watchMyMemberships(String userId) =>
      _backend._watch(
        () => (_backend._membershipsByUser[userId]?.values.toList() ?? [])
          ..sort((a, b) => a.gymId.compareTo(b.gymId)),
      );

  @override
  Stream<Membership?> watchMembership({
    required String userId,
    required String gymId,
  }) =>
      _backend._watch(() => _backend._membershipOf(userId, gymId));

  @override
  Future<void> register(Membership membership) async {
    if (_backend._membershipOf(membership.userId, membership.gymId) != null) {
      throw const GymAlreadyRegisteredException();
    }
    _backend._putMembership(membership);
    _backend._notify();
  }
}

class InMemoryReservationRepository implements ReservationRepository {
  InMemoryReservationRepository(this._backend);

  final InMemoryBackend _backend;

  @override
  Stream<Map<String, int>> watchReservedCounts({
    required String gymId,
    required String dateKey,
  }) =>
      _backend._watch(() => _backend._countsFor(gymId, dateKey));

  @override
  Stream<Map<String, Reservation>> watchMyReservations({
    required String userId,
    required String gymId,
    required String dateKey,
  }) =>
      _backend._watch(() {
        final mine = <String, Reservation>{};
        for (final reservation in _backend._reservations.values) {
          if (reservation.userId == userId &&
              reservation.gymId == gymId &&
              reservation.dateKey == dateKey &&
              reservation.isActive) {
            mine[reservation.sessionId] = reservation;
          }
        }
        return mine;
      });

  @override
  Future<void> reserve({
    required String userId,
    required ClassSession session,
  }) async =>
      _backend.reserve(userId: userId, requested: session);

  @override
  Future<void> cancel({
    required String userId,
    required String gymId,
    required String dateKey,
    required String classTimeId,
  }) async =>
      _backend.cancel(
        userId: userId,
        gymId: gymId,
        dateKey: dateKey,
        classTimeId: classTimeId,
      );
}
