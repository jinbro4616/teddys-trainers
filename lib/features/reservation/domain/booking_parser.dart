import 'package:flutter/foundation.dart';

/// Turns a member's sentence ("다음 주 월수금 저녁 7시") into candidate slots.
///
/// A parser only *interprets*. It never decides whether a booking is allowed —
/// that stays with `ReservationRules` inside the repository's atomic section,
/// which is the only place that can see the real seat count.
abstract interface class BookingParser {
  Future<BookingParseResult> parse({
    required String gymId,
    required String text,
  });
}

/// Why a parse produced no usable slots.
///
/// A closed set on purpose: the parser has no free-text channel back to the
/// user, so a compromised or coaxed implementation cannot smuggle arbitrary
/// prose into the app. The Korean copy lives here, next to the cases.
enum BookingParseStatus {
  ok(''),
  noMatch('해당하는 수업을 찾지 못했습니다.'),
  ambiguous('언제 예약할지 조금 더 구체적으로 알려주세요.'),
  outOfScope('수업 예약에 대해서만 도와드릴 수 있어요.');

  const BookingParseStatus(this.message);

  final String message;
}

/// One slot the parser believes was requested, before any validation.
@immutable
class ParsedSlot {
  const ParsedSlot({required this.dateKey, required this.classTimeId});

  /// `yyyyMMdd` in Seoul time.
  final String dateKey;

  /// A `ClassTime` id such as `'1900'` — a clock string, never a list index.
  final String classTimeId;

  @override
  bool operator ==(Object other) =>
      other is ParsedSlot &&
      other.dateKey == dateKey &&
      other.classTimeId == classTimeId;

  @override
  int get hashCode => Object.hash(dateKey, classTimeId);

  @override
  String toString() => 'ParsedSlot($dateKey, $classTimeId)';
}

@immutable
class BookingParseResult {
  const BookingParseResult({
    required this.status,
    this.slots = const [],
  });

  const BookingParseResult.ok(List<ParsedSlot> slots)
      : this(status: BookingParseStatus.ok, slots: slots);

  const BookingParseResult.rejected(BookingParseStatus status)
      : this(status: status);

  final BookingParseStatus status;
  final List<ParsedSlot> slots;

  bool get isUsable => status == BookingParseStatus.ok && slots.isNotEmpty;
}
