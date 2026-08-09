import 'package:flutter/foundation.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/time/kst.dart';
import '../../gym/domain/gym.dart';
import '../../membership/domain/membership.dart';
import 'booking_parser.dart';
import 'class_session.dart';

/// One slot the member is about to confirm, with the reason it cannot be booked
/// when that is already knowable.
@immutable
class AiBookingCandidate {
  const AiBookingCandidate({required this.session, this.blockReason});

  final ClassSession session;

  /// Korean copy from [AppException] when the slot is already ruled out.
  ///
  /// Seat count is included here, but it is **advisory**: it comes from a live
  /// stream that is already stale by the time the transaction runs. The final
  /// word always belongs to `ReservationRules`.
  final String? blockReason;

  bool get isSelectable => blockReason == null;
}

/// What the confirmation sheet renders: the candidates, what starts ticked, and
/// a single line explaining anything that was adjusted.
@immutable
class AiBookingPlan {
  const AiBookingPlan({
    required this.candidates,
    required this.initialSelection,
    this.notice,
  });

  final List<AiBookingCandidate> candidates;

  /// Session ids ticked when the sheet opens.
  final Set<String> initialSelection;

  final String? notice;

  bool get isEmpty => candidates.isEmpty;
}

/// Turns raw parser output into a reviewable plan.
///
/// Pure: no repository, no clock beyond [now], no Firestore. This is the piece
/// worth testing hardest — everything the member sees before committing comes
/// from here.
///
/// Slots that do not exist in the gym's timetable are dropped rather than shown
/// as errors; the count surfaces in [AiBookingPlan.notice].
AiBookingPlan buildAiBookingPlan({
  required Gym gym,
  required List<ParsedSlot> slots,
  required Set<String> myReservedSessionIds,
  required Membership? membership,
  Map<String, int> reservedCounts = const {},
  DateTime? now,
}) {
  final at = now ?? nowUtc();
  final byClassTimeId = {for (final t in gym.classTimes) t.id: t};

  var dropped = 0;
  final seen = <String>{};
  final candidates = <AiBookingCandidate>[];

  for (final slot in slots) {
    final date = _dateFromKey(slot.dateKey);
    final classTime = byClassTimeId[slot.classTimeId];
    if (date == null || classTime == null || !classTime.opensOn(date.weekday)) {
      dropped++;
      continue;
    }

    final sessionId = ClassSession.buildId(slot.dateKey, slot.classTimeId);
    // The same slot asked for twice ("월요일이랑 담주 월요일 7시") is one booking.
    if (!seen.add(sessionId)) continue;

    final session = ClassSession(
      gymId: gym.id,
      dateKey: slot.dateKey,
      classTimeId: classTime.id,
      startAt: kstToUtc(
        date.year,
        date.month,
        date.day,
        classTime.hour,
        classTime.minute,
      ),
      capacity: gym.capacityOf(classTime),
      reservedCount: reservedCounts[sessionId] ?? 0,
      label: classTime.label,
    );

    candidates.add(
      AiBookingCandidate(
        session: session,
        blockReason: _blockReason(
          session: session,
          membership: membership,
          alreadyReserved: myReservedSessionIds.contains(sessionId),
          at: at,
        ),
      ),
    );
  }

  candidates.sort((a, b) => a.session.startAt.compareTo(b.session.startAt));

  final selectable = candidates.where((c) => c.isSelectable).toList();
  var selection = selectable.map((c) => c.session.id).toSet();

  final notices = <String>[];
  if (dropped > 0) {
    notices.add('요청하신 시간 중 $dropped건은 시간표에 없어 제외했습니다.');
  }
  // A count pass cannot cover more bookings than it has classes left, so tick
  // only what it can pay for rather than letting the last ones fail at commit.
  if (membership is CountMembership &&
      selectable.length > membership.remainingCount) {
    final affordable = membership.remainingCount;
    selection = selectable.take(affordable).map((c) => c.session.id).toSet();
    notices.add('남은 횟수가 $affordable회라 앞의 $affordable건만 선택했습니다.');
  }

  return AiBookingPlan(
    candidates: candidates,
    initialSelection: selection,
    notice: notices.isEmpty ? null : notices.join(' '),
  );
}

/// Mirrors the order of checks in `ReservationRules.checkCanReserve` so the
/// preview and the commit never disagree about *why* something is refused.
String? _blockReason({
  required ClassSession session,
  required Membership? membership,
  required bool alreadyReserved,
  required DateTime at,
}) {
  if (alreadyReserved) return const AlreadyReservedException().message;
  if (membership == null || !membership.active) {
    return const MembershipNotFoundException().message;
  }
  if (session.isPast(at)) return const SessionClosedException().message;

  switch (membership) {
    case PeriodMembership(:final isExpired):
      if (isExpired) return const MembershipExpiredException().message;
    case CountMembership(:final isExpired, :final remainingCount):
      if (isExpired) return const MembershipExpiredException().message;
      if (remainingCount <= 0) return const NoRemainingCountException().message;
  }

  if (session.isFull) return const SessionFullException().message;
  return null;
}

/// `yyyyMMdd` → a Seoul wall-clock midnight, or null when the key is malformed.
///
/// Rejects rolled-over dates such as `20260231`, which `DateTime.utc` would
/// silently accept as March 3rd.
DateTime? _dateFromKey(String dateKey) {
  if (dateKey.length != 8) return null;
  final year = int.tryParse(dateKey.substring(0, 4));
  final month = int.tryParse(dateKey.substring(4, 6));
  final day = int.tryParse(dateKey.substring(6, 8));
  if (year == null || month == null || day == null) return null;

  final date = DateTime.utc(year, month, day);
  if (date.month != month || date.day != day) return null;
  return date;
}
