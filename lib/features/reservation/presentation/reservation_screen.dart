import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/kst.dart';
import '../../../core/ui/app_snack_bar.dart';
import '../../../core/ui/empty_view.dart';
import '../../gym/presentation/gym_providers.dart';
import '../../membership/presentation/membership_providers.dart';
import '../domain/class_session.dart';
import '../domain/session_generator.dart';
import 'reservation_providers.dart';
import 'widgets/ai_booking_sheet.dart';
import 'widgets/date_strip.dart';
import 'widgets/session_card.dart';

class ReservationScreen extends ConsumerWidget {
  const ReservationScreen({super.key, required this.gymId});

  final String gymId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedDate = ref.watch(selectedDateProvider);
    final day = (gymId: gymId, dateKey: dateKeyOf(selectedDate));

    final gym = ref.watch(gymProvider(gymId));
    final counts = ref.watch(reservedCountsProvider(day));
    final mine = ref.watch(myReservationsProvider(day));
    final membership = ref.watch(membershipProvider(gymId)).value;

    return Scaffold(
      // Back arrow drawn automatically — this is nested under the gym detail.
      appBar: AppBar(
        title: const Text('수업 예약'),
        actions: [
          IconButton(
            tooltip: '날짜 선택',
            icon: const Icon(Icons.calendar_month),
            onPressed: () => _pickDate(context, ref, selectedDate),
          ),
        ],
      ),
      // Booking several slots by hand means scrubbing the date strip once per
      // class; this is the shortcut for members whose week is a fixed pattern.
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAiBookingSheet(context, gymId: gymId),
        icon: const Icon(Icons.auto_awesome),
        label: const Text('말로 예약'),
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),
          DateStrip(
            selected: selectedDate,
            onSelected: (date) =>
                ref.read(selectedDateProvider.notifier).select(date),
          ),
          const SizedBox(height: 4),
          if (membership != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.confirmation_number_outlined,
                      size: 16, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    membership.summaryLabel,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                  ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: switch ((gym, counts)) {
              (AsyncError(:final error), _) => ErrorView(message: '$error'),
              (_, AsyncError(:final error)) => ErrorView(message: '$error'),
              (AsyncData(value: final gymValue), AsyncData(value: final countMap))
                  when gymValue != null =>
                _SessionList(
                  sessions: generateSessions(
                    gym: gymValue,
                    dateKst: selectedDate,
                    reservedCounts: countMap,
                  ),
                  reservedSessionIds:
                      (mine.value ?? const {}).keys.toSet(),
                  onReserve: (session) => _reserve(context, ref, session),
                  onCancel: (session) => _cancel(context, ref, session),
                ),
              (AsyncData(value: null), _) => const EmptyView(
                  icon: Icons.storefront,
                  title: '센터 정보를 찾을 수 없습니다',
                ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate(
    BuildContext context,
    WidgetRef ref,
    DateTime selected,
  ) async {
    final today = todayKst();
    // showDatePicker works in local time, so hand it plain calendar values and
    // convert the answer back to a Seoul wall clock.
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(selected.year, selected.month, selected.day),
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: DateTime(today.year, today.month, today.day + 60),
      locale: const Locale('ko', 'KR'),
    );
    if (picked == null) return;
    ref
        .read(selectedDateProvider.notifier)
        .select(DateTime.utc(picked.year, picked.month, picked.day));
  }

  Future<void> _reserve(
    BuildContext context,
    WidgetRef ref,
    ClassSession session,
  ) async {
    try {
      await ref.read(reservationControllerProvider.notifier).reserve(session);
      if (!context.mounted) return;
      showAppToast(context, '${session.displayTimeKo} 수업 예약이 완료되었습니다');
    } catch (error) {
      if (!context.mounted) return;
      showAppError(context, error);
    }
  }

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    ClassSession session,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('예약 취소'),
        content: Text('${session.displayTimeKo} 수업 예약을 취소할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('닫기'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('예약 취소'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(reservationControllerProvider.notifier).cancel(session);
      if (!context.mounted) return;
      showAppToast(context, '예약이 취소되었습니다');
    } catch (error) {
      if (!context.mounted) return;
      showAppError(context, error);
    }
  }
}

class _SessionList extends StatelessWidget {
  const _SessionList({
    required this.sessions,
    required this.reservedSessionIds,
    required this.onReserve,
    required this.onCancel,
  });

  final List<ClassSession> sessions;
  final Set<String> reservedSessionIds;
  final ValueChanged<ClassSession> onReserve;
  final ValueChanged<ClassSession> onCancel;

  @override
  Widget build(BuildContext context) {
    if (sessions.isEmpty) {
      return const EmptyView(
        icon: Icons.event_busy,
        title: '이 날은 운영하는 수업이 없습니다',
        description: '다른 날짜를 선택해 주세요.',
      );
    }

    return ListView.separated(
      // Bottom inset clears the extended FAB so the last card stays tappable.
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: sessions.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final session = sessions[index];
        final isMine = reservedSessionIds.contains(session.id);

        final state = switch (session) {
          _ when isMine => SessionCardState.reserved,
          _ when session.isPast() => SessionCardState.past,
          _ when session.isFull => SessionCardState.full,
          _ => SessionCardState.available,
        };

        return SessionCard(
          session: session,
          state: state,
          onTap: switch (state) {
            SessionCardState.reserved => () => onCancel(session),
            SessionCardState.available => () => onReserve(session),
            // Full and past slots are inert.
            _ => null,
          },
        );
      },
    );
  }
}
