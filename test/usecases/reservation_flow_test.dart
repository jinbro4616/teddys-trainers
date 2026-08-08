import 'package:flutter_test/flutter_test.dart';
import 'package:teddys_trainers/core/error/app_exception.dart';
import 'package:teddys_trainers/core/time/kst.dart';
import 'package:teddys_trainers/data/in_memory/in_memory_backend.dart';
import 'package:teddys_trainers/features/gym/domain/class_time.dart';
import 'package:teddys_trainers/features/gym/domain/gym.dart';
import 'package:teddys_trainers/features/membership/domain/membership.dart';
import 'package:teddys_trainers/features/reservation/domain/class_session.dart';
import 'package:teddys_trainers/features/reservation/domain/session_generator.dart';

/// Exercises booking end to end against the in-memory backend, which runs the
/// same [ReservationRules] the Firestore repository does. That covers the
/// rules and the read-modify-write flow around them in one place.
void main() {
  const gymId = 'box-test';
  const userId = 'user-1';

  // Two seats so "full" is reachable without inventing 25 members.
  final gym = Gym(
    id: gymId,
    name: '테스트 박스',
    address: '서울',
    defaultCapacity: 2,
    classTimes: const [
      ClassTime(id: '0600', hour: 6, minute: 0),
      ClassTime(id: '1800', hour: 18, minute: 0),
    ],
  );

  late InMemoryBackend backend;
  late InMemoryMembershipRepository memberships;
  late InMemoryReservationRepository reservations;

  /// A week out, so "past class" checks never trip on it.
  final futureDate = kstDateOnly(
    nowKstWallClock().add(const Duration(days: 7)),
  );
  final futureDateKey = dateKeyOf(futureDate);

  ClassSession sessionAt(String classTimeId) {
    return generateSessions(gym: gym, dateKst: futureDate)
        .firstWhere((s) => s.classTimeId == classTimeId);
  }

  Future<Membership?> currentMembership() =>
      memberships.watchMembership(userId: userId, gymId: gymId).first;

  Future<int> countFor(String classTimeId) async {
    final counts = await reservations
        .watchReservedCounts(gymId: gymId, dateKey: futureDateKey)
        .first;
    return counts[ClassSession.buildId(futureDateKey, classTimeId)] ?? 0;
  }

  setUp(() {
    backend = InMemoryBackend(gyms: [gym]);
    memberships = InMemoryMembershipRepository(backend);
    reservations = InMemoryReservationRepository(backend);
  });

  tearDown(() => backend.dispose());

  Future<void> giveCountPass({int total = 10, int used = 0}) {
    return memberships.register(
      CountMembership(
        userId: userId,
        gymId: gymId,
        startAt: nowUtc(),
        totalCount: total,
        usedCount: used,
      ),
    );
  }

  Future<void> givePeriodPass({int days = 30}) {
    return memberships.register(
      PeriodMembership(
        userId: userId,
        gymId: gymId,
        startAt: nowUtc(),
        endAt: nowUtc().add(Duration(days: days)),
      ),
    );
  }

  group('예약', () {
    test('횟수권으로 예약하면 수강 횟수가 1 차감된다', () async {
      await giveCountPass(total: 10);

      await reservations.reserve(userId: userId, session: sessionAt('0600'));

      final pass = await currentMembership() as CountMembership;
      expect(pass.remainingCount, 9);
      expect(pass.usedCount, 1);
      expect(await countFor('0600'), 1);
    });

    test('기간권으로 예약하면 차감이 일어나지 않는다', () async {
      await givePeriodPass();

      await reservations.reserve(userId: userId, session: sessionAt('0600'));

      final pass = await currentMembership();
      expect(pass, isA<PeriodMembership>());
      expect(await countFor('0600'), 1, reason: '좌석은 그대로 하나 줄어야 합니다');
    });

    test('남은 횟수가 0 이면 예약이 거부되고 좌석도 소모되지 않는다', () async {
      await giveCountPass(total: 3, used: 3);

      await expectLater(
        reservations.reserve(userId: userId, session: sessionAt('0600')),
        throwsA(isA<NoRemainingCountException>()),
      );
      expect(await countFor('0600'), 0);
    });

    test('만료된 기간권으로는 예약할 수 없다', () async {
      await memberships.register(
        PeriodMembership(
          userId: userId,
          gymId: gymId,
          startAt: nowUtc().subtract(const Duration(days: 40)),
          endAt: nowUtc().subtract(const Duration(days: 2)),
        ),
      );

      await expectLater(
        reservations.reserve(userId: userId, session: sessionAt('0600')),
        throwsA(isA<MembershipExpiredException>()),
      );
    });

    test('수강권이 없으면 예약할 수 없다', () async {
      await expectLater(
        reservations.reserve(userId: userId, session: sessionAt('0600')),
        throwsA(isA<MembershipNotFoundException>()),
      );
    });

    test('이미 지난 수업은 예약할 수 없다', () async {
      await giveCountPass();
      final past = kstDateOnly(
        nowKstWallClock().subtract(const Duration(days: 1)),
      );
      final pastSession =
          generateSessions(gym: gym, dateKst: past).first;

      await expectLater(
        reservations.reserve(userId: userId, session: pastSession),
        throwsA(isA<SessionClosedException>()),
      );
    });

    test('같은 슬롯을 두 번 예약하면 거부되고 횟수는 한 번만 차감된다', () async {
      await giveCountPass(total: 10);
      final session = sessionAt('0600');

      await reservations.reserve(userId: userId, session: session);
      await expectLater(
        reservations.reserve(userId: userId, session: session),
        throwsA(isA<AlreadyReservedException>()),
      );

      final pass = await currentMembership() as CountMembership;
      expect(pass.usedCount, 1);
      expect(await countFor('0600'), 1);
    });

    test('정원이 차면 더 이상 예약되지 않는다', () async {
      final session = sessionAt('0600');

      // Fill both seats with other members.
      for (final other in ['user-a', 'user-b']) {
        await memberships.register(
          CountMembership(
            userId: other,
            gymId: gymId,
            startAt: nowUtc(),
            totalCount: 10,
          ),
        );
        await reservations.reserve(userId: other, session: session);
      }
      expect(await countFor('0600'), 2);

      await giveCountPass(total: 10);
      await expectLater(
        reservations.reserve(userId: userId, session: session),
        throwsA(isA<SessionFullException>()),
      );

      // The refused booking must not have spent a class or a seat.
      final pass = await currentMembership() as CountMembership;
      expect(pass.remainingCount, 10);
      expect(await countFor('0600'), 2);
    });

    test('한 슬롯이 마감돼도 다른 슬롯은 예약할 수 있다', () async {
      await giveCountPass(total: 10);

      await reservations.reserve(userId: userId, session: sessionAt('0600'));
      await reservations.reserve(userId: userId, session: sessionAt('1800'));

      expect(await countFor('0600'), 1);
      expect(await countFor('1800'), 1);
      expect((await currentMembership() as CountMembership).usedCount, 2);
    });
  });

  group('예약 취소', () {
    Future<void> cancel(String classTimeId) => reservations.cancel(
          userId: userId,
          gymId: gymId,
          dateKey: futureDateKey,
          classTimeId: classTimeId,
        );

    test('취소하면 좌석과 수강 횟수가 모두 복구된다', () async {
      await giveCountPass(total: 10);
      await reservations.reserve(userId: userId, session: sessionAt('0600'));

      await cancel('0600');

      final pass = await currentMembership() as CountMembership;
      expect(pass.remainingCount, 10);
      expect(pass.usedCount, 0);
      expect(await countFor('0600'), 0);
    });

    test('이미 취소된 예약을 다시 취소해도 횟수가 중복 복구되지 않는다', () async {
      await giveCountPass(total: 10);
      await reservations.reserve(userId: userId, session: sessionAt('0600'));

      await cancel('0600');
      await cancel('0600');

      final pass = await currentMembership() as CountMembership;
      expect(pass.usedCount, 0, reason: '두 번째 취소는 no-op 이어야 합니다');
      expect(pass.remainingCount, 10);
    });

    test('기간권 예약을 취소하면 좌석만 반환된다', () async {
      await givePeriodPass();
      await reservations.reserve(userId: userId, session: sessionAt('0600'));

      await cancel('0600');

      expect(await countFor('0600'), 0);
      expect(await currentMembership(), isA<PeriodMembership>());
    });

    test('없는 예약을 취소하면 예외가 발생한다', () async {
      await giveCountPass();

      await expectLater(cancel('0600'), throwsA(isA<ReservationNotFoundException>()));
    });

    test('취소한 슬롯은 다시 예약할 수 있다', () async {
      await giveCountPass(total: 10);
      await reservations.reserve(userId: userId, session: sessionAt('0600'));
      await cancel('0600');

      await reservations.reserve(userId: userId, session: sessionAt('0600'));

      final pass = await currentMembership() as CountMembership;
      expect(pass.usedCount, 1);
      expect(await countFor('0600'), 1);
    });

    test('정원이 찼다가 한 명이 취소하면 자리가 다시 열린다', () async {
      final session = sessionAt('0600');
      for (final other in ['user-a', 'user-b']) {
        await memberships.register(
          CountMembership(
            userId: other,
            gymId: gymId,
            startAt: nowUtc(),
            totalCount: 10,
          ),
        );
        await reservations.reserve(userId: other, session: session);
      }

      await reservations.cancel(
        userId: 'user-a',
        gymId: gymId,
        dateKey: futureDateKey,
        classTimeId: '0600',
      );

      await giveCountPass(total: 10);
      await reservations.reserve(userId: userId, session: session);

      expect(await countFor('0600'), 2);
    });
  });

  group('센터 등록', () {
    test('같은 센터를 두 번 등록할 수 없다', () async {
      await giveCountPass();

      await expectLater(
        giveCountPass(),
        throwsA(isA<GymAlreadyRegisteredException>()),
      );
    });
  });
}
