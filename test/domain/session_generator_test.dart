import 'package:flutter_test/flutter_test.dart';
import 'package:teddys_trainers/core/time/kst.dart';
import 'package:teddys_trainers/features/gym/domain/class_time.dart';
import 'package:teddys_trainers/features/gym/domain/gym.dart';
import 'package:teddys_trainers/features/reservation/domain/session_generator.dart';

void main() {
  // 2026-08-10 is a Monday; 2026-08-15 a Saturday, 2026-08-16 a Sunday.
  final monday = DateTime.utc(2026, 8, 10);
  final saturday = DateTime.utc(2026, 8, 15);

  const defaultGym = Gym(
    id: 'box-a',
    name: '기본 박스',
    address: '서울',
  );

  group('generateSessions', () {
    test('기본 시간표는 8개 슬롯을 시간 오름차순으로 만든다', () {
      final sessions = generateSessions(gym: defaultGym, dateKst: monday);

      expect(sessions, hasLength(8));
      expect(
        sessions.map((s) => s.classTimeId).toList(),
        ['0600', '1000', '1100', '1700', '1800', '1900', '2000', '2100'],
      );

      for (var i = 1; i < sessions.length; i++) {
        expect(
          sessions[i].startAt.isAfter(sessions[i - 1].startAt),
          isTrue,
          reason: '세션이 시간순으로 정렬되어야 합니다',
        );
      }
    });

    test('KST 06:00 수업은 전날 21:00 UTC 로 저장된다', () {
      final sessions = generateSessions(gym: defaultGym, dateKst: monday);
      final first = sessions.first;

      expect(first.startAt, DateTime.utc(2026, 8, 9, 21, 0));
      expect(first.startAt.isUtc, isTrue);
      // Reading it back in Seoul time must land on the original wall clock.
      expect(toKstWallClock(first.startAt).hour, 6);
      expect(first.dateKey, '20260810');
    });

    test('weekdays 에 없는 요일은 제외된다', () {
      final gym = Gym(
        id: 'box-b',
        name: '평일 박스',
        address: '서울',
        classTimes: const [
          ClassTime(id: '0700', hour: 7, minute: 0, weekdays: [1, 2, 3, 4, 5]),
          ClassTime(id: '0900', hour: 9, minute: 0),
        ],
      );

      expect(generateSessions(gym: gym, dateKst: monday), hasLength(2));

      final weekend = generateSessions(gym: gym, dateKst: saturday);
      expect(weekend, hasLength(1));
      expect(weekend.single.classTimeId, '0900');
    });

    test('슬롯별 capacity 가 센터 기본 정원보다 우선한다', () {
      final gym = Gym(
        id: 'box-c',
        name: '혼합 정원 박스',
        address: '서울',
        defaultCapacity: 15,
        classTimes: const [
          ClassTime(id: '0700', hour: 7, minute: 0),
          ClassTime(id: '2000', hour: 20, minute: 0, capacity: 8),
        ],
      );

      final sessions = generateSessions(gym: gym, dateKst: monday);

      expect(sessions[0].capacity, 15, reason: '오버라이드가 없으면 센터 기본값');
      expect(sessions[1].capacity, 8, reason: '슬롯 지정값이 우선');
    });

    test('reservedCount 는 전달된 카운트에서 채워지고 없으면 0 이다', () {
      final sessions = generateSessions(
        gym: defaultGym,
        dateKst: monday,
        reservedCounts: {'20260810_0600': 25, '20260810_1000': 3},
      );

      final byId = {for (final s in sessions) s.classTimeId: s};
      expect(byId['0600']!.reservedCount, 25);
      expect(byId['0600']!.isFull, isTrue);
      expect(byId['0600']!.remainingSeats, 0);
      expect(byId['1000']!.reservedCount, 3);
      expect(byId['1000']!.remainingSeats, 22);
      expect(byId['1100']!.reservedCount, 0, reason: '카운트가 없으면 0');
    });

    test('운영하지 않는 날은 빈 목록을 반환한다', () {
      final gym = Gym(
        id: 'box-d',
        name: '주말 휴무 박스',
        address: '서울',
        classTimes: const [
          ClassTime(id: '0700', hour: 7, minute: 0, weekdays: [1, 2, 3, 4, 5]),
        ],
      );

      expect(generateSessions(gym: gym, dateKst: saturday), isEmpty);
    });
  });
}
