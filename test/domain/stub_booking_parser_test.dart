import 'package:flutter_test/flutter_test.dart';
import 'package:teddys_trainers/core/time/kst.dart';
import 'package:teddys_trainers/data/in_memory/stub_booking_parser.dart';
import 'package:teddys_trainers/features/reservation/domain/booking_parser.dart';

/// The offline stand-in for the Cloud Function. It only has to read the shapes
/// members actually type — and, more importantly, refuse to guess at the rest.
void main() {
  const parser = StubBookingParser();

  Future<BookingParseResult> parse(String text) =>
      parser.parse(gymId: 'box-test', text: text);

  /// Written independently of the parser's own arithmetic so a shared mistake
  /// cannot make the test agree with the bug.
  String keyForUpcoming(int weekday, {bool nextWeek = false}) {
    final today = todayKst();
    var offset = weekday - today.weekday;
    if (offset < 0) offset += 7;
    if (nextWeek) offset += 7;
    return dateKeyOf(today.add(Duration(days: offset)));
  }

  group('해석', () {
    test('내일 아침 6시', () async {
      final result = await parse('내일 아침 6시');

      expect(result.status, BookingParseStatus.ok);
      expect(result.slots, hasLength(1));
      expect(
        result.slots.single.dateKey,
        dateKeyOf(todayKst().add(const Duration(days: 1))),
      );
      expect(result.slots.single.classTimeId, '0600');
    });

    test('저녁 7시는 19시로 읽는다', () async {
      final result = await parse('오늘 저녁 7시');

      expect(result.slots.single.classTimeId, '1900');
      expect(result.slots.single.dateKey, dateKeyOf(todayKst()));
    });

    test('오전 7시는 07시 그대로 읽는다', () async {
      final result = await parse('내일 오전 7시');

      expect(result.slots.single.classTimeId, '0700');
    });

    test('다음 주 월수금 저녁 7시는 세 건이 된다', () async {
      final result = await parse('다음 주 월수금 저녁 7시');

      expect(result.slots, hasLength(3));
      expect(
        result.slots.map((s) => s.dateKey),
        containsAll([
          keyForUpcoming(DateTime.monday, nextWeek: true),
          keyForUpcoming(DateTime.wednesday, nextWeek: true),
          keyForUpcoming(DateTime.friday, nextWeek: true),
        ]),
      );
      expect(
        result.slots.every((s) => s.classTimeId == '1900'),
        isTrue,
      );
    });

    test('이번 주 요일은 다음 주로 밀리지 않는다', () async {
      final result = await parse('이번 주 수요일 저녁 8시');

      expect(result.slots.single.dateKey, keyForUpcoming(DateTime.wednesday));
      expect(result.slots.single.classTimeId, '2000');
    });

    test('여러 시각을 말하면 날짜마다 모두 만든다', () async {
      final result = await parse('내일 아침 6시, 저녁 7시');

      expect(result.slots, hasLength(2));
      expect(
        result.slots.map((s) => s.classTimeId),
        ['0600', '1900'],
      );
    });
  });

  group('거절', () {
    test('시각이 없으면 되묻는다', () async {
      final result = await parse('내일 예약해줘');

      expect(result.status, BookingParseStatus.ambiguous);
      expect(result.slots, isEmpty);
    });

    test('날짜가 없으면 되묻는다', () async {
      final result = await parse('7시에 잡아줘');

      expect(result.status, BookingParseStatus.ambiguous);
    });

    test('예약과 무관한 문장은 되묻는다', () async {
      final result = await parse('파이썬으로 정렬 코드 짜줘');

      expect(result.status, BookingParseStatus.ambiguous);
      expect(result.isUsable, isFalse);
    });

    test('빈 문장은 되묻는다', () async {
      expect((await parse('')).isUsable, isFalse);
    });
  });

  group('낱말 경계', () {
    test('내일 의 일 을 일요일로 읽지 않는다', () async {
      final result = await parse('내일 저녁 7시');

      // Two slots would mean 일요일 was matched on top of 내일.
      expect(result.slots, hasLength(1));
      expect(
        result.slots.single.dateKey,
        dateKeyOf(todayKst().add(const Duration(days: 1))),
      );
    });

    test('일요일을 지목하면 일요일로 읽는다', () async {
      final result = await parse('일요일 아침 9시');

      expect(result.slots.single.dateKey, keyForUpcoming(DateTime.sunday));
    });
  });
}
