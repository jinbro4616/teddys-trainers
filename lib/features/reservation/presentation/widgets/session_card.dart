import 'package:flutter/material.dart';

import '../../domain/class_session.dart';

enum SessionCardState { available, reserved, full, past }

/// One bookable time slot.
class SessionCard extends StatelessWidget {
  const SessionCard({
    super.key,
    required this.session,
    required this.state,
    required this.onTap,
  });

  final ClassSession session;
  final SessionCardState state;

  /// Null when the slot cannot be acted on, which also removes the ripple so
  /// a full or past slot does not look tappable.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disabled =
        state == SessionCardState.full || state == SessionCardState.past;

    final (Color background, Color border, String badge, Color badgeColor) =
        switch (state) {
      SessionCardState.reserved => (
          theme.colorScheme.primaryContainer,
          theme.colorScheme.primary,
          '예약됨',
          theme.colorScheme.primary,
        ),
      SessionCardState.full => (
          theme.colorScheme.surfaceContainerHighest,
          theme.colorScheme.outlineVariant,
          '마감',
          theme.colorScheme.error,
        ),
      SessionCardState.past => (
          theme.colorScheme.surfaceContainerHighest,
          theme.colorScheme.outlineVariant,
          '지난 수업',
          theme.colorScheme.outline,
        ),
      SessionCardState.available => (
          theme.colorScheme.surfaceContainerLow,
          theme.colorScheme.outlineVariant,
          '예약 가능',
          theme.colorScheme.secondary,
        ),
    };

    final contentColor = disabled
        ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6)
        : theme.colorScheme.onSurface;

    return Opacity(
      opacity: disabled ? 0.72 : 1,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.displayTimeKo,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: contentColor,
                      ),
                    ),
                    if (session.label != null)
                      Text(
                        session.label!,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.outline),
                      ),
                  ],
                ),
                const Spacer(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badge,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: badgeColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '잔여 ${session.remainingSeats} / ${session.capacity}',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
