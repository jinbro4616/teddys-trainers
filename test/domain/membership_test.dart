import 'package:flutter_test/flutter_test.dart';
import 'package:teddys_trainers/core/time/kst.dart';
import 'package:teddys_trainers/features/membership/domain/membership.dart';

void main() {
  final now = nowUtc();

  PeriodMembership periodEndingIn(int days) => PeriodMembership(
        userId: 'u1',
        gymId: 'g1',
        startAt: now,
        endAt: now.add(Duration(days: days)),
      );

  group('PeriodMembership', () {
    test('오늘 만료면 당일을 포함해 1일 남음으로 읽는다', () {
      final membership = periodEndingIn(0);

      expect(membership.remainingDays, 1);
      expect(membership.isExpired, isFalse);
      expect(membership.isUsable, isTrue);
      expect(membership.summaryLabel, '1일 남음');
    });

    test('어제 만료면 0일 남음이고 사용할 수 없다', () {
      final membership = periodEndingIn(-1);

      expect(membership.remainingDays, 0);
      expect(membership.isExpired, isTrue);
      expect(membership.isUsable, isFalse);
      expect(membership.summaryLabel, '만료됨');
    });

    test('30일 기간권은 30일 남음으로 표시된다', () {
      expect(periodEndingIn(29).remainingDays, 30);
      expect(periodEndingIn(29).summaryLabel, '30일 남음');
    });

    test('active 가 false 면 기간이 남아도 사용할 수 없다', () {
      expect(periodEndingIn(10).copyWith(active: false).isUsable, isFalse);
    });
  });

  group('CountMembership', () {
    CountMembership counted({required int total, required int used}) =>
        CountMembership(
          userId: 'u1',
          gymId: 'g1',
          startAt: now,
          totalCount: total,
          usedCount: used,
        );

    test('남은 횟수는 총 횟수에서 사용 횟수를 뺀 값이다', () {
      final membership = counted(total: 10, used: 3);

      expect(membership.remainingCount, 7);
      expect(membership.summaryLabel, '7회 남음');
      expect(membership.isUsable, isTrue);
    });

    test('남은 횟수가 0 이면 사용할 수 없다', () {
      final membership = counted(total: 10, used: 10);

      expect(membership.remainingCount, 0);
      expect(membership.isUsable, isFalse);
      expect(membership.summaryLabel, '0회 남음');
    });

    test('사용 횟수가 총 횟수를 넘어도 음수로 내려가지 않는다', () {
      expect(counted(total: 5, used: 8).remainingCount, 0);
    });

    test('만료일이 지나면 횟수가 남아도 사용할 수 없다', () {
      final membership = CountMembership(
        userId: 'u1',
        gymId: 'g1',
        startAt: now,
        totalCount: 10,
        expiresAt: now.subtract(const Duration(days: 2)),
      );

      expect(membership.remainingCount, 10);
      expect(membership.isExpired, isTrue);
      expect(membership.isUsable, isFalse);
    });
  });

  group('sealed 스위치', () {
    test('두 종류 모두 요약 문구를 갖는다', () {
      final passes = <Membership>[
        periodEndingIn(9),
        CountMembership(
          userId: 'u1',
          gymId: 'g1',
          startAt: now,
          totalCount: 10,
          usedCount: 1,
        ),
      ];

      final labels = passes
          .map(
            (m) => switch (m) {
              PeriodMembership() => 'period:${m.summaryLabel}',
              CountMembership() => 'count:${m.summaryLabel}',
            },
          )
          .toList();

      expect(labels, ['period:10일 남음', 'count:9회 남음']);
    });
  });
}
