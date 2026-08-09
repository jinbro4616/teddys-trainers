import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teddys_trainers/core/di/repository_providers.dart';
import 'package:teddys_trainers/core/time/kst.dart';
import 'package:teddys_trainers/data/in_memory/in_memory_backend.dart';
import 'package:teddys_trainers/features/auth/domain/app_user.dart';
import 'package:teddys_trainers/features/auth/presentation/auth_providers.dart';
import 'package:teddys_trainers/features/gym/domain/class_time.dart';
import 'package:teddys_trainers/features/gym/domain/gym.dart';
import 'package:teddys_trainers/features/membership/domain/membership.dart';
import 'package:teddys_trainers/features/reservation/domain/booking_parser.dart';
import 'package:teddys_trainers/features/reservation/domain/class_session.dart';
import 'package:teddys_trainers/features/reservation/domain/session_generator.dart';
import 'package:teddys_trainers/features/reservation/presentation/ai_booking_controller.dart';

/// Drives the controller against the real in-memory backend with a parser whose
/// output the test dictates. That isolates the part worth testing — what the
/// app does with slots — from how a sentence was read.
void main() {
  const gymId = 'box-test';
  const userId = 'user-1';

  final gym = Gym(
    id: gymId,
    name: '테스트 박스',
    address: '서울',
    defaultCapacity: 2,
    classTimes: const [
      ClassTime(id: '0600', hour: 6, minute: 0),
      ClassTime(id: '1900', hour: 19, minute: 0),
    ],
  );

  const user = AppUser(
    uid: userId,
    displayName: '회원',
    provider: AuthProviderType.google,
  );

  final futureDate = kstDateOnly(
    nowKstWallClock().add(const Duration(days: 7)),
  );
  final dateKey = dateKeyOf(futureDate);

  late InMemoryBackend backend;
  late InMemoryMembershipRepository memberships;
  late InMemoryReservationRepository reservations;

  setUp(() {
    backend = InMemoryBackend(gyms: [gym]);
    memberships = InMemoryMembershipRepository(backend);
    reservations = InMemoryReservationRepository(backend);
  });

  tearDown(() => backend.dispose());

  /// Keeps a listener attached so the auto-disposing controller survives
  /// between the calls a test makes.
  AiBookingController controllerWith(BookingParseResult parsed) {
    final container = ProviderContainer.test(
      overrides: [
        inMemoryBackendProvider.overrideWithValue(backend),
        currentUserProvider.overrideWithValue(user),
        bookingParserProvider.overrideWithValue(_FakeParser(parsed)),
      ],
    );
    container.listen(aiBookingControllerProvider, (_, _) {});
    return container.read(aiBookingControllerProvider.notifier);
  }

  BookingParseResult parsedOk(List<String> classTimeIds) {
    return BookingParseResult.ok([
      for (final id in classTimeIds)
        ParsedSlot(dateKey: dateKey, classTimeId: id),
    ]);
  }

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

  Future<int> countFor(String classTimeId) async {
    final counts = await reservations
        .watchReservedCounts(gymId: gymId, dateKey: dateKey)
        .first;
    return counts[ClassSession.buildId(dateKey, classTimeId)] ?? 0;
  }

  group('해석 단계', () {
    test('슬롯을 찾으면 확인 상태로 넘어간다', () async {
      await giveCountPass();
      final controller = controllerWith(parsedOk(['0600', '1900']));

      await controller.parse(gymId: gymId, text: '아무 문장');

      final state = controller.state;
      expect(state, isA<AiBookingPreview>());
      expect((state as AiBookingPreview).plan.candidates, hasLength(2));
      expect(state.selectedCount, 2);
    });

    test('파서가 되물으면 그 문구를 그대로 보여준다', () async {
      await giveCountPass();
      final controller = controllerWith(
        const BookingParseResult.rejected(BookingParseStatus.outOfScope),
      );

      await controller.parse(gymId: gymId, text: '코드 짜줘');

      expect(controller.state, isA<AiBookingRejected>());
      expect(
        (controller.state as AiBookingRejected).message,
        BookingParseStatus.outOfScope.message,
      );
    });

    test('빈 문장은 아무 일도 하지 않는다', () async {
      await giveCountPass();
      final controller = controllerWith(parsedOk(['0600']));

      await controller.parse(gymId: gymId, text: '   ');

      expect(controller.state, isA<AiBookingIdle>());
    });

    test('시간표에 없는 슬롯만 나오면 찾지 못했다고 알린다', () async {
      await giveCountPass();
      final controller = controllerWith(
        BookingParseResult.ok([
          ParsedSlot(dateKey: dateKey, classTimeId: '0300'),
        ]),
      );

      await controller.parse(gymId: gymId, text: '아무 문장');

      expect(controller.state, isA<AiBookingRejected>());
    });
  });

  group('선택', () {
    test('체크를 해제하면 예약 대상에서 빠진다', () async {
      await giveCountPass();
      final controller = controllerWith(parsedOk(['0600', '1900']));
      await controller.parse(gymId: gymId, text: '아무 문장');

      controller.toggle(ClassSession.buildId(dateKey, '0600'));

      expect((controller.state as AiBookingPreview).selectedCount, 1);
    });
  });

  group('실행', () {
    test('선택한 슬롯이 모두 예약되고 횟수가 그만큼 차감된다', () async {
      await giveCountPass(total: 10);
      final controller = controllerWith(parsedOk(['0600', '1900']));
      await controller.parse(gymId: gymId, text: '아무 문장');

      await controller.submit();

      final state = controller.state as AiBookingDone;
      expect(state.booked, hasLength(2));
      expect(state.failures, isEmpty);
      expect(state.isCleanSweep, isTrue);
      expect(await countFor('0600'), 1);
      expect(await countFor('1900'), 1);

      final pass = await memberships
          .watchMembership(userId: userId, gymId: gymId)
          .first as CountMembership;
      expect(pass.remainingCount, 8);
    });

    test('일부가 마감돼도 나머지는 예약되고 사유가 남는다', () async {
      // Fill 06:00 with two other members so it is genuinely full.
      final full = generateSessions(gym: gym, dateKst: futureDate)
          .firstWhere((session) => session.classTimeId == '0600');
      for (final other in ['user-a', 'user-b']) {
        await memberships.register(
          CountMembership(
            userId: other,
            gymId: gymId,
            startAt: nowUtc(),
            totalCount: 10,
          ),
        );
        await reservations.reserve(userId: other, session: full);
      }

      await giveCountPass(total: 10);
      final controller = controllerWith(parsedOk(['0600', '1900']));
      await controller.parse(gymId: gymId, text: '아무 문장');

      // The preview already knows 06:00 is full, so only 19:00 is ticked.
      final preview = controller.state as AiBookingPreview;
      expect(preview.selectedCount, 1);

      await controller.submit();

      final state = controller.state as AiBookingDone;
      expect(state.booked, hasLength(1));
      expect(state.booked.single.classTimeId, '1900');
      expect(await countFor('0600'), 2, reason: '마감된 슬롯은 그대로여야 합니다');
    });

    test('막힌 슬롯을 억지로 선택해도 트랜잭션이 거부하고 사유를 남긴다', () async {
      await giveCountPass(total: 10);
      final controller = controllerWith(parsedOk(['0600']));
      await controller.parse(gymId: gymId, text: '아무 문장');

      // Book it behind the preview's back, then submit the stale plan.
      await reservations.reserve(
        userId: userId,
        session: (controller.state as AiBookingPreview)
            .plan
            .candidates
            .single
            .session,
      );

      await controller.submit();

      final state = controller.state as AiBookingDone;
      expect(state.booked, isEmpty);
      expect(state.failures, hasLength(1));
      expect(state.failures.single.message, '이미 예약한 수업입니다.');
      expect(await countFor('0600'), 1, reason: '좌석이 두 번 소모되면 안 됩니다');
    });

    test('아무것도 선택하지 않으면 실행되지 않는다', () async {
      await giveCountPass();
      final controller = controllerWith(parsedOk(['0600']));
      await controller.parse(gymId: gymId, text: '아무 문장');
      controller.toggle(ClassSession.buildId(dateKey, '0600'));

      await controller.submit();

      expect(controller.state, isA<AiBookingPreview>());
      expect(await countFor('0600'), 0);
    });
  });
}

class _FakeParser implements BookingParser {
  const _FakeParser(this.result);

  final BookingParseResult result;

  @override
  Future<BookingParseResult> parse({
    required String gymId,
    required String text,
  }) async =>
      result;
}
