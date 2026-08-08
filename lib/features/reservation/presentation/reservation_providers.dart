import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/repository_providers.dart';
import '../../../core/time/kst.dart';
import '../../auth/presentation/auth_providers.dart';
import '../domain/class_session.dart';
import '../domain/reservation.dart';

/// A gym-day. Records give value equality for free, which is what family
/// providers need to avoid duplicating subscriptions.
typedef GymDay = ({String gymId, String dateKey});

/// The date shown on the booking screen, as a Seoul wall-clock midnight.
class SelectedDate extends Notifier<DateTime> {
  @override
  DateTime build() => todayKst();

  void select(DateTime dateKst) => state = kstDateOnly(dateKst);

  void reset() => state = todayKst();
}

final selectedDateProvider =
    NotifierProvider<SelectedDate, DateTime>(SelectedDate.new);

/// Booking counts for a gym-day, keyed by session id.
final reservedCountsProvider =
    StreamProvider.family<Map<String, int>, GymDay>((ref, day) {
  return ref.watch(reservationRepositoryProvider).watchReservedCounts(
        gymId: day.gymId,
        dateKey: day.dateKey,
      );
});

/// The member's own active bookings for a gym-day, keyed by session id.
final myReservationsProvider =
    StreamProvider.family<Map<String, Reservation>, GymDay>((ref, day) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(const {});
  return ref.watch(reservationRepositoryProvider).watchMyReservations(
        userId: user.uid,
        gymId: day.gymId,
        dateKey: day.dateKey,
      );
});

class ReservationController extends AsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  /// Books [session]. Rethrows so the screen can decide between a success
  /// toast and an error toast.
  Future<void> reserve(ClassSession session) async {
    await _run(() async {
      final user = ref.read(currentUserProvider);
      if (user == null) throw StateError('로그인이 필요합니다.');
      await ref
          .read(reservationRepositoryProvider)
          .reserve(userId: user.uid, session: session);
    });
  }

  Future<void> cancel(ClassSession session) async {
    await _run(() async {
      final user = ref.read(currentUserProvider);
      if (user == null) throw StateError('로그인이 필요합니다.');
      await ref.read(reservationRepositoryProvider).cancel(
            userId: user.uid,
            gymId: session.gymId,
            dateKey: session.dateKey,
            classTimeId: session.classTimeId,
          );
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(action);
    final error = state.error;
    if (error != null) throw error;
  }
}

final reservationControllerProvider =
    AsyncNotifierProvider<ReservationController, void>(
        ReservationController.new);
