import 'package:flutter_test/flutter_test.dart';
import 'package:teddys_trainers/core/time/kst.dart';
import 'package:teddys_trainers/features/gym/domain/class_time.dart';
import 'package:teddys_trainers/features/gym/domain/gym.dart';
import 'package:teddys_trainers/features/membership/domain/membership.dart';
import 'package:teddys_trainers/features/reservation/domain/ai_booking_plan.dart';
import 'package:teddys_trainers/features/reservation/domain/booking_parser.dart';
import 'package:teddys_trainers/features/reservation/domain/class_session.dart';

/// The confirmation sheet shows exactly what this builder returns, so every
/// judgement a member makes before spending a class comes from here.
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
      // Weekdays only, so a weekend request has to be dropped.
      ClassTime(id: '2000', hour: 20, minute: 0, weekdays: [1, 2, 3, 4, 5]),
    ],
  );

  /// The next Monday — always in the future, so "past class" never trips and
  /// the weekday-filtered 20:00 slot is open.
  DateTime nextMonday() {
    final today = todayKst();
    final offset = (DateTime.monday - today.weekday) % 7;
    return today.add(Duration(days: offset == 0 ? 7 : offset));
  }

  final monday = nextMonday();
  final saturday = monday.add(const Duration(days: 5));
  final mondayKey = dateKeyOf(monday);
  final saturdayKey = dateKeyOf(saturday);

  CountMembership countPass({int total = 10, int used = 0}) => CountMembership(
        userId: userId,
        gymId: gymId,
        startAt: nowUtc(),
        totalCount: total,
        usedCount: used,
      );

  AiBookingPlan planFor(
    List<ParsedSlot> slots, {
    Membership? membership,
    Map<String, int> reservedCounts = const {},
    Set<String> mine = const {},
  }) {
    return buildAiBookingPlan(
      gym: gym,
      slots: slots,
      myReservedSessionIds: mine,
      membership: membership ?? countPass(),
      reservedCounts: reservedCounts,
    );
  }

  group('후보 만들기', () {
    test('시간표에 없는 슬롯은 제외되고 안내에 반영된다', () {
      final plan = planFor([
        ParsedSlot(dateKey: mondayKey, classTimeId: '0600'),
        ParsedSlot(dateKey: mondayKey, classTimeId: '0300'),
      ]);

      expect(plan.candidates, hasLength(1));
      expect(plan.candidates.single.session.classTimeId, '0600');
      expect(plan.notice, contains('1건'));
    });

    test('그 요일에 열리지 않는 슬롯도 제외된다', () {
      final plan = planFor([
        ParsedSlot(dateKey: saturdayKey, classTimeId: '2000'),
      ]);

      expect(plan.candidates, isEmpty);
      expect(plan.isEmpty, isTrue);
    });

    test('같은 슬롯을 두 번 요청해도 후보는 하나다', () {
      final plan = planFor([
        ParsedSlot(dateKey: mondayKey, classTimeId: '0600'),
        ParsedSlot(dateKey: mondayKey, classTimeId: '0600'),
      ]);

      expect(plan.candidates, hasLength(1));
    });

    test('후보는 시간순으로 정렬된다', () {
      final plan = planFor([
        ParsedSlot(dateKey: mondayKey, classTimeId: '1900'),
        ParsedSlot(dateKey: mondayKey, classTimeId: '0600'),
      ]);

      expect(
        plan.candidates.map((c) => c.session.classTimeId),
        ['0600', '1900'],
      );
    });

    test('잘못된 날짜 키는 조용히 버려진다', () {
      final plan = planFor([
        // 2월 31일은 존재하지 않는다 — DateTime.utc 은 3월로 넘겨버린다.
        const ParsedSlot(dateKey: '20260231', classTimeId: '0600'),
        ParsedSlot(dateKey: mondayKey, classTimeId: '0600'),
      ]);

      expect(plan.candidates, hasLength(1));
      expect(plan.candidates.single.session.dateKey, mondayKey);
    });
  });

  group('예약 불가 사유', () {
    test('이미 예약한 슬롯은 선택할 수 없다', () {
      final sessionId = ClassSession.buildId(mondayKey, '0600');
      final plan = planFor(
        [ParsedSlot(dateKey: mondayKey, classTimeId: '0600')],
        mine: {sessionId},
      );

      expect(plan.candidates.single.isSelectable, isFalse);
      expect(plan.candidates.single.blockReason, '이미 예약한 수업입니다.');
      expect(plan.initialSelection, isEmpty);
    });

    test('정원이 찬 슬롯은 선택할 수 없다', () {
      final sessionId = ClassSession.buildId(mondayKey, '0600');
      final plan = planFor(
        [ParsedSlot(dateKey: mondayKey, classTimeId: '0600')],
        reservedCounts: {sessionId: 2},
      );

      expect(plan.candidates.single.blockReason, '정원이 모두 찼습니다.');
    });

    test('이미 지난 수업은 선택할 수 없다', () {
      final yesterday = todayKst().subtract(const Duration(days: 1));
      final plan = planFor([
        ParsedSlot(dateKey: dateKeyOf(yesterday), classTimeId: '0600'),
      ]);

      expect(plan.candidates.single.blockReason, '이미 지난 수업은 예약할 수 없습니다.');
    });

    test('수강권이 없으면 모든 후보가 막힌다', () {
      final plan = buildAiBookingPlan(
        gym: gym,
        slots: [ParsedSlot(dateKey: mondayKey, classTimeId: '0600')],
        myReservedSessionIds: const {},
        membership: null,
      );

      expect(plan.candidates.single.isSelectable, isFalse);
      expect(plan.initialSelection, isEmpty);
    });

    test('남은 횟수가 0 이면 정원이 아니라 횟수를 사유로 알린다', () {
      final plan = planFor(
        [ParsedSlot(dateKey: mondayKey, classTimeId: '0600')],
        membership: countPass(total: 3, used: 3),
      );

      expect(plan.candidates.single.blockReason, '남은 수강 횟수가 없습니다.');
    });
  });

  group('초기 선택', () {
    test('예약 가능한 후보는 모두 선택된 채로 시작한다', () {
      final plan = planFor([
        ParsedSlot(dateKey: mondayKey, classTimeId: '0600'),
        ParsedSlot(dateKey: mondayKey, classTimeId: '1900'),
      ]);

      expect(plan.initialSelection, hasLength(2));
      expect(plan.notice, isNull);
    });

    test('남은 횟수보다 후보가 많으면 앞에서부터만 선택된다', () {
      final tuesday = monday.add(const Duration(days: 1));
      final plan = planFor(
        [
          ParsedSlot(dateKey: mondayKey, classTimeId: '0600'),
          ParsedSlot(dateKey: mondayKey, classTimeId: '1900'),
          ParsedSlot(dateKey: dateKeyOf(tuesday), classTimeId: '0600'),
        ],
        membership: countPass(total: 10, used: 8),
      );

      expect(plan.candidates, hasLength(3));
      expect(plan.initialSelection, hasLength(2), reason: '2회 남았으므로 2건만');
      expect(
        plan.initialSelection,
        contains(ClassSession.buildId(mondayKey, '0600')),
      );
      expect(plan.notice, contains('2회'));
    });

    test('기간권은 건수 제한 없이 모두 선택된다', () {
      final tuesday = monday.add(const Duration(days: 1));
      final plan = planFor(
        [
          ParsedSlot(dateKey: mondayKey, classTimeId: '0600'),
          ParsedSlot(dateKey: mondayKey, classTimeId: '1900'),
          ParsedSlot(dateKey: dateKeyOf(tuesday), classTimeId: '0600'),
        ],
        membership: PeriodMembership(
          userId: userId,
          gymId: gymId,
          startAt: nowUtc(),
          endAt: nowUtc().add(const Duration(days: 30)),
        ),
      );

      expect(plan.initialSelection, hasLength(3));
      expect(plan.notice, isNull);
    });
  });
}
