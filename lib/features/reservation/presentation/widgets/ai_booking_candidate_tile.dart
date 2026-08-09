import 'package:flutter/material.dart';

import '../../../../core/time/kst.dart';
import '../../domain/ai_booking_plan.dart';
import '../../domain/class_session.dart';

/// One row of the confirmation list.
///
/// Slots that cannot be booked stay visible and greyed rather than being hidden
/// — the member asked for them, so they deserve an explanation instead of a
/// silently shorter list.
class AiBookingCandidateTile extends StatelessWidget {
  const AiBookingCandidateTile({
    super.key,
    required this.candidate,
    required this.selected,
    required this.onToggle,
  });

  final AiBookingCandidate candidate;
  final bool selected;

  /// Null when the slot is already ruled out, which also drops the ripple.
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blockReason = candidate.blockReason;
    final enabled = candidate.isSelectable;

    final subtitle = blockReason ??
        [
          if (candidate.session.label != null) candidate.session.label!,
          '잔여 ${candidate.session.remainingSeats} / ${candidate.session.capacity}',
        ].join(' · ');

    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              Checkbox(
                value: selected,
                onChanged: enabled ? (_) => onToggle?.call() : null,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_dateLabel(candidate.session)} · '
                      '${candidate.session.displayTimeKo}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: enabled
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: blockReason != null
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// `'8월 10일 (월)'` — the weekday matters more than the year here, since every
/// candidate sits inside the next two weeks.
String _dateLabel(ClassSession session) {
  const weekdayNames = ['월', '화', '수', '목', '금', '토', '일'];
  final kst = toKstWallClock(session.startAt);
  return '${kst.month}월 ${kst.day}일 (${weekdayNames[kst.weekday - 1]})';
}
