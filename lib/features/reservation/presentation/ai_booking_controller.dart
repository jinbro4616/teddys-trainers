import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/repository_providers.dart';
import '../../../core/error/app_exception.dart';
import '../../auth/presentation/auth_providers.dart';
import '../domain/ai_booking_plan.dart';
import '../domain/booking_parser.dart';
import '../domain/class_session.dart';

/// The sheet's whole lifecycle, as a union so the UI must handle every step and
/// a new step surfaces as a compile error rather than a blank screen.
@immutable
sealed class AiBookingState {
  const AiBookingState();
}

final class AiBookingIdle extends AiBookingState {
  const AiBookingIdle();
}

final class AiBookingParsing extends AiBookingState {
  const AiBookingParsing();
}

/// Nothing to confirm — unreadable sentence, no matching slot, off topic, or a
/// transport failure. [message] is already user-facing Korean.
final class AiBookingRejected extends AiBookingState {
  const AiBookingRejected(this.message);

  final String message;
}

final class AiBookingPreview extends AiBookingState {
  const AiBookingPreview({required this.plan, required this.selected});

  final AiBookingPlan plan;
  final Set<String> selected;

  int get selectedCount => selected.length;
}

final class AiBookingRunning extends AiBookingState {
  const AiBookingRunning({required this.done, required this.total});

  final int done;
  final int total;
}

final class AiBookingDone extends AiBookingState {
  const AiBookingDone({required this.booked, required this.failures});

  final List<ClassSession> booked;
  final List<AiBookingFailure> failures;

  bool get isCleanSweep => failures.isEmpty && booked.isNotEmpty;
}

@immutable
class AiBookingFailure {
  const AiBookingFailure({required this.session, required this.message});

  final ClassSession session;
  final String message;
}

/// Drives 말로 예약하기: parse → review → commit.
///
/// The controller never decides whether a booking is legal. It hands each
/// confirmed slot to the repository and records whichever [AppException] comes
/// back, so the reasons shown to the member are the ones the transaction
/// actually produced.
class AiBookingController extends Notifier<AiBookingState> {
  /// Set on dispose so an in-flight parse or commit cannot write state into a
  /// controller whose sheet has already been closed.
  bool _disposed = false;

  @override
  AiBookingState build() {
    ref.onDispose(() => _disposed = true);
    return const AiBookingIdle();
  }

  void _emit(AiBookingState next) {
    if (_disposed) return;
    state = next;
  }

  void reset() => _emit(const AiBookingIdle());

  Future<void> parse({required String gymId, required String text}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    _emit(const AiBookingParsing());
    try {
      final user = ref.read(currentUserProvider);
      if (user == null) throw const UnknownAppException('로그인이 필요합니다.');

      final parsed = await ref
          .read(bookingParserProvider)
          .parse(gymId: gymId, text: trimmed);

      if (!parsed.isUsable) {
        // An `ok` with no slots is the parser contradicting itself; treat it as
        // "found nothing" rather than showing an empty confirmation sheet.
        final status = parsed.status == BookingParseStatus.ok
            ? BookingParseStatus.noMatch
            : parsed.status;
        _emit(AiBookingRejected(status.message));
        return;
      }

      final plan = await _buildPlan(
        gymId: gymId,
        userId: user.uid,
        slots: parsed.slots,
      );

      if (plan.isEmpty) {
        _emit(const AiBookingRejected('해당하는 수업을 찾지 못했습니다.'));
        return;
      }
      _emit(AiBookingPreview(plan: plan, selected: plan.initialSelection));
    } catch (error) {
      _emit(AiBookingRejected(messageOf(error)));
    }
  }

  void toggle(String sessionId) {
    final current = state;
    if (current is! AiBookingPreview) return;

    final next = {...current.selected};
    if (!next.remove(sessionId)) next.add(sessionId);
    _emit(AiBookingPreview(plan: current.plan, selected: next));
  }

  /// Books every ticked slot, one transaction at a time.
  ///
  /// Sequential on purpose: a count pass decremented by two concurrent
  /// transactions is exactly the double-spend the repository is built to avoid,
  /// and there is no gain in racing three writes the member is watching.
  Future<void> submit() async {
    final current = state;
    if (current is! AiBookingPreview) return;

    final user = ref.read(currentUserProvider);
    if (user == null) {
      _emit(const AiBookingRejected('로그인이 필요합니다.'));
      return;
    }

    final targets = current.plan.candidates
        .where((candidate) => current.selected.contains(candidate.session.id))
        .toList();
    if (targets.isEmpty) return;

    final repository = ref.read(reservationRepositoryProvider);
    final booked = <ClassSession>[];
    final failures = <AiBookingFailure>[];

    _emit(AiBookingRunning(done: 0, total: targets.length));
    for (final candidate in targets) {
      try {
        await repository.reserve(userId: user.uid, session: candidate.session);
        booked.add(candidate.session);
      } catch (error) {
        failures.add(
          AiBookingFailure(
            session: candidate.session,
            message: messageOf(error),
          ),
        );
      }
      _emit(
        AiBookingRunning(
          done: booked.length + failures.length,
          total: targets.length,
        ),
      );
    }

    _emit(AiBookingDone(booked: booked, failures: failures));
  }

  /// Gathers everything the preview needs to judge the slots: the timetable,
  /// the member's pass, current seat counts and what they already booked.
  Future<AiBookingPlan> _buildPlan({
    required String gymId,
    required String userId,
    required List<ParsedSlot> slots,
  }) async {
    final gym = await ref.read(gymRepositoryProvider).watchGym(gymId).first;
    if (gym == null) {
      throw const UnknownAppException('센터 정보를 찾을 수 없습니다.');
    }

    final membership = await ref
        .read(membershipRepositoryProvider)
        .watchMembership(userId: userId, gymId: gymId)
        .first;

    final repository = ref.read(reservationRepositoryProvider);
    final counts = <String, int>{};
    final reservedByMe = <String>{};

    // Session ids embed the date, so counts for every requested day can share
    // one map without colliding.
    await Future.wait([
      for (final dateKey in {for (final slot in slots) slot.dateKey}) ...[
        repository
            .watchReservedCounts(gymId: gymId, dateKey: dateKey)
            .first
            .then(counts.addAll),
        repository
            .watchMyReservations(
              userId: userId,
              gymId: gymId,
              dateKey: dateKey,
            )
            .first
            .then((mine) => reservedByMe.addAll(mine.keys)),
      ],
    ]);

    return buildAiBookingPlan(
      gym: gym,
      slots: slots,
      reservedCounts: counts,
      myReservedSessionIds: reservedByMe,
      membership: membership,
    );
  }
}

final aiBookingControllerProvider =
    NotifierProvider<AiBookingController, AiBookingState>(
        AiBookingController.new);
