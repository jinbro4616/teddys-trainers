import 'package:flutter/material.dart';

import '../../../membership/domain/membership.dart';

/// Shows what is left on the pass.
///
/// Switching on the sealed [Membership] means a future pass type cannot be
/// added without the compiler pointing here.
class MembershipSummaryCard extends StatelessWidget {
  const MembershipSummaryCard({super.key, required this.membership});

  final Membership membership;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final (String caption, String value, double progress) =
        switch (membership) {
      PeriodMembership(:final remainingDays, :final isExpired) => (
          '기간권',
          isExpired ? '만료됨' : '$remainingDays일 남음',
          isExpired ? 0.0 : (remainingDays / 30).clamp(0.0, 1.0),
        ),
      CountMembership(
        :final remainingCount,
        :final totalCount,
        :final isExpired
      ) =>
        (
          '횟수권',
          isExpired ? '만료됨' : '$remainingCount회 남음',
          totalCount == 0
              ? 0.0
              : (remainingCount / totalCount).clamp(0.0, 1.0),
        ),
    };

    final usable = membership.isUsable;
    final accent = usable ? theme.colorScheme.primary : theme.colorScheme.error;

    return Card(
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(caption, style: theme.textTheme.labelLarge),
                const Spacer(),
                if (!usable)
                  Text(
                    '사용 불가',
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation(accent),
              ),
            ),
            if (membership case CountMembership(
              :final usedCount,
              :final totalCount
            )) ...[
              const SizedBox(height: 8),
              Text(
                '총 $totalCount회 중 $usedCount회 사용',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
