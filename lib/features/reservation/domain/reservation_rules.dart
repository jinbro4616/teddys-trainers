import '../../../core/error/app_exception.dart';
import '../../../core/time/kst.dart';
import '../../membership/domain/membership.dart';
import 'class_session.dart';
import 'reservation.dart';

/// The booking rules, kept pure so both the in-memory and the Firestore
/// repository run *exactly* the same checks inside their atomic section, and so
/// the rules can be unit tested without a backend.
class ReservationRules {
  const ReservationRules._();

  /// Throws an [AppException] when the booking must be refused.
  ///
  /// Returns whether this booking consumes one class off a count pass — the
  /// caller writes that back onto the reservation so cancellation can refund
  /// exactly what was spent.
  ///
  /// [session] must carry the booking count as read inside the transaction;
  /// checking capacity against a stale count is what allows overbooking.
  static bool checkCanReserve({
    required Membership membership,
    required ClassSession session,
    required Reservation? existing,
    DateTime? now,
  }) {
    final at = now ?? nowUtc();

    if (existing != null && existing.isActive) {
      throw const AlreadyReservedException();
    }
    if (!membership.active) {
      throw const MembershipNotFoundException();
    }
    if (session.isPast(at)) {
      throw const SessionClosedException();
    }

    switch (membership) {
      case PeriodMembership(:final isExpired):
        if (isExpired) throw const MembershipExpiredException();
      case CountMembership(:final isExpired, :final remainingCount):
        if (isExpired) throw const MembershipExpiredException();
        if (remainingCount <= 0) throw const NoRemainingCountException();
    }

    // Checked last so a member with no classes left is told that, rather than
    // being told the class is full.
    if (session.isFull) {
      throw const SessionFullException();
    }

    return membership is CountMembership;
  }

  /// Throws when there is nothing to cancel.
  ///
  /// Returns false when the booking was already cancelled, so the caller can
  /// no-op instead of refunding a class twice.
  static bool checkCanCancel(Reservation? existing) {
    if (existing == null) throw const ReservationNotFoundException();
    return existing.isActive;
  }
}
