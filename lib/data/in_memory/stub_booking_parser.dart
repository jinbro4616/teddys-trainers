import '../../core/time/kst.dart';
import '../../features/reservation/domain/booking_parser.dart';

/// Stands in for the Cloud Function so "말로 예약하기" runs with no Firebase
/// project, no billing account, and no API key — which is also what keeps the
/// widget tests able to exercise the whole flow.
///
/// It understands a deliberately small slice of Korean: a relative day or a
/// weekday, plus an hour. That is enough for the shapes members actually type
/// ("내일 아침 6시", "다음 주 월수금 저녁 7시") and nothing more. Anything it
/// cannot read comes back as [BookingParseStatus.ambiguous] rather than a
/// guess — a wrong booking is far worse than asking again.
class StubBookingParser implements BookingParser {
  const StubBookingParser();

  /// Whitespace is stripped first, so every pattern below is contiguous.
  static final RegExp _hourPattern =
      RegExp(r'(오전|오후|아침|저녁|밤)?(\d{1,2})시');

  static const Map<String, int> _weekdays = {
    '월': DateTime.monday,
    '화': DateTime.tuesday,
    '수': DateTime.wednesday,
    '목': DateTime.thursday,
    '금': DateTime.friday,
    '토': DateTime.saturday,
    '일': DateTime.sunday,
  };

  /// Guards against an absurd cross product ("월화수목금토일 6시 7시 8시…").
  static const int _maxSlots = 20;

  @override
  Future<BookingParseResult> parse({
    required String gymId,
    required String text,
  }) async {
    var work = text.replaceAll(RegExp(r'\s+'), '');
    final today = todayKst();
    final dates = <DateTime>{};

    // Consumes a keyword so a later pass cannot see it again. Without this,
    // the 일 in 내일 would also read as 일요일.
    bool take(String token) {
      if (!work.contains(token)) return false;
      work = work.replaceAll(token, '·');
      return true;
    }

    final sawNextWeek = take('다음주');
    final sawNextWeekShort = take('담주');
    final nextWeek = sawNextWeek || sawNextWeekShort;
    take('이번주');

    if (take('오늘')) dates.add(today);
    if (take('내일')) dates.add(today.add(const Duration(days: 1)));
    if (take('모레')) dates.add(today.add(const Duration(days: 2)));

    // Every weekday name ends in 요일, so '수요일' would otherwise read as
    // Wednesday *and* Sunday. Dropping the suffix leaves '일요일' → '일'.
    work = work.replaceAll('요일', '·');

    for (final entry in _weekdays.entries) {
      if (!work.contains(entry.key)) continue;
      dates.add(_upcoming(today, entry.value, nextWeek: nextWeek));
    }

    final hours = <int>{};
    for (final match in _hourPattern.allMatches(work)) {
      final hour = _hourOf(match.group(1), match.group(2)!);
      if (hour != null) hours.add(hour);
    }

    if (dates.isEmpty || hours.isEmpty) {
      return const BookingParseResult.rejected(BookingParseStatus.ambiguous);
    }

    final orderedDates = dates.toList()..sort();
    final orderedHours = hours.toList()..sort();

    final slots = <ParsedSlot>[];
    for (final date in orderedDates) {
      for (final hour in orderedHours) {
        if (slots.length >= _maxSlots) break;
        slots.add(
          ParsedSlot(
            dateKey: dateKeyOf(date),
            classTimeId: '${hour.toString().padLeft(2, '0')}00',
          ),
        );
      }
    }

    return BookingParseResult.ok(slots);
  }

  /// The next date on or after [today] falling on [weekday], pushed a week out
  /// when the member said 다음 주.
  static DateTime _upcoming(
    DateTime today,
    int weekday, {
    required bool nextWeek,
  }) {
    final offset = (weekday - today.weekday) % 7 + (nextWeek ? 7 : 0);
    return today.add(Duration(days: offset));
  }

  static int? _hourOf(String? marker, String digits) {
    var hour = int.tryParse(digits);
    if (hour == null || hour > 24) return null;
    if (hour == 24) hour = 0;

    final isAfternoon = marker == '오후' || marker == '저녁' || marker == '밤';
    if (isAfternoon && hour < 12) hour += 12;
    return hour > 23 ? null : hour;
  }
}
