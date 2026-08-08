import 'class_session.dart';
import 'reservation.dart';

abstract interface class ReservationRepository {
  /// Booking counts for one gym-day, keyed by [ClassSession.id].
  /// Slots nobody has booked are simply absent.
  Stream<Map<String, int>> watchReservedCounts({
    required String gymId,
    required String dateKey,
  });

  /// The member's own bookings for one gym-day, keyed by [ClassSession.id].
  Stream<Map<String, Reservation>> watchMyReservations({
    required String userId,
    required String gymId,
    required String dateKey,
  });

  /// Books [session], atomically bumping the session counter and consuming a
  /// class when the member holds a count pass.
  ///
  /// Throws [SessionFullException], [NoRemainingCountException],
  /// [AlreadyReservedException], [SessionClosedException] or
  /// [MembershipExpiredException].
  Future<void> reserve({
    required String userId,
    required ClassSession session,
  });

  /// Cancels a booking, releasing the seat and refunding the class if one was
  /// consumed. A no-op when the booking is already cancelled.
  Future<void> cancel({
    required String userId,
    required String gymId,
    required String dateKey,
    required String classTimeId,
  });
}
