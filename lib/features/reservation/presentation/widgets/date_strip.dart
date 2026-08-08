import 'package:flutter/material.dart';

import '../../../../core/time/kst.dart';

const List<String> _weekdayLabels = ['월', '화', '수', '목', '금', '토', '일'];

/// Horizontal date picker across the next two weeks.
class DateStrip extends StatelessWidget {
  const DateStrip({
    super.key,
    required this.selected,
    required this.onSelected,
    this.days = 14,
  });

  /// Seoul wall-clock midnight.
  final DateTime selected;
  final ValueChanged<DateTime> onSelected;
  final int days;

  @override
  Widget build(BuildContext context) {
    final today = todayKst();

    return SizedBox(
      height: 76,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: days,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final date = DateTime.utc(today.year, today.month, today.day + index);
          return _DateChip(
            date: date,
            isSelected: dateKeyOf(date) == dateKeyOf(selected),
            isToday: index == 0,
            onTap: () => onSelected(date),
          );
        },
      ),
    );
  }
}

class _DateChip extends StatelessWidget {
  const _DateChip({
    required this.date,
    required this.isSelected,
    required this.isToday,
    required this.onTap,
  });

  final DateTime date;
  final bool isSelected;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weekday = _weekdayLabels[date.weekday - 1];

    // Saturday blue, Sunday red — the convention Korean calendars use.
    final weekendColor = switch (date.weekday) {
      DateTime.saturday => Colors.blue.shade600,
      DateTime.sunday => theme.colorScheme.error,
      _ => theme.colorScheme.onSurfaceVariant,
    };

    final background =
        isSelected ? theme.colorScheme.primary : Colors.transparent;
    final foreground =
        isSelected ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 56,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected
                ? Colors.transparent
                : theme.colorScheme.outlineVariant,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              weekday,
              style: theme.textTheme.labelSmall?.copyWith(
                color: isSelected ? foreground : weekendColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${date.day}',
              style: theme.textTheme.titleMedium?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (isToday)
              Text(
                '오늘',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 9,
                  color: isSelected ? foreground : theme.colorScheme.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
