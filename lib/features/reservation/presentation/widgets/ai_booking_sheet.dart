import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/ui/app_snack_bar.dart';
import '../../../membership/domain/membership.dart';
import '../../../membership/presentation/membership_providers.dart';
import '../ai_booking_controller.dart';
import 'ai_booking_candidate_tile.dart';

/// Opens 말로 예약하기 for [gymId].
///
/// When every slot books cleanly the sheet closes itself and the confirmation
/// lands as the same toast the manual flow uses — the member does not need a
/// results screen to tell them nothing went wrong. Partial failures keep the
/// sheet open, because a SnackBar cannot carry a per-slot reason.
Future<void> showAiBookingSheet(
  BuildContext context, {
  required String gymId,
}) async {
  final bookedCount = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AiBookingSheet(gymId: gymId),
  );

  if (bookedCount == null || !context.mounted) return;
  showAppToast(context, '$bookedCount건 예약이 완료되었습니다');
}

class _AiBookingSheet extends ConsumerStatefulWidget {
  const _AiBookingSheet({required this.gymId});

  final String gymId;

  @override
  ConsumerState<_AiBookingSheet> createState() => _AiBookingSheetState();
}

class _AiBookingSheetState extends ConsumerState<_AiBookingSheet> {
  static const List<String> _examples = [
    '내일 아침 6시',
    '다음 주 월수금 저녁 7시',
    '이번 주 금요일 저녁 8시',
  ];

  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Pop with the count so the toast is shown by the screen underneath, whose
    // context outlives this sheet.
    ref.listen<AiBookingState>(aiBookingControllerProvider, (_, next) {
      if (next is AiBookingDone && next.isCleanSweep) {
        Navigator.of(context).pop(next.booked.length);
      }
    });

    final state = ref.watch(aiBookingControllerProvider);
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _titleFor(state),
                      style: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              switch (state) {
                AiBookingIdle() => _buildInput(enabled: true),
                AiBookingParsing() => _buildInput(enabled: false),
                AiBookingRejected(:final message) => _buildRejected(message),
                AiBookingPreview() => _buildPreview(state),
                AiBookingRunning(:final done, :final total) =>
                  _buildRunning(done, total),
                AiBookingDone() => _buildResult(state),
              },
            ],
          ),
        ),
      ),
    );
  }

  String _titleFor(AiBookingState state) => switch (state) {
        AiBookingPreview() => '이렇게 예약할까요?',
        AiBookingRunning() => '예약하는 중',
        AiBookingDone(:final booked) => '${booked.length}건 예약했습니다',
        _ => '말로 예약하기',
      };

  Widget _buildInput({required bool enabled}) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _input,
          enabled: enabled,
          autofocus: true,
          maxLines: 2,
          maxLength: 200,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _parse(),
          decoration: const InputDecoration(
            hintText: '예: 다음 주 월수금 저녁 7시에 잡아줘',
            border: OutlineInputBorder(),
          ),
        ),
        // The hardest part of a free-text box is knowing what to type into it.
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final example in _examples)
              ActionChip(
                label: Text(example),
                onPressed: enabled ? () => _fill(example) : null,
              ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: enabled ? _parse : null,
            child: enabled
                ? const Text('확인하기')
                : const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '예약은 확인 화면에서 한 번 더 검토한 뒤 진행됩니다.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildRejected(String message) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.info_outline, color: theme.colorScheme.error, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(message, style: theme.textTheme.bodyMedium),
            ),
          ],
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () =>
                ref.read(aiBookingControllerProvider.notifier).reset(),
            child: const Text('다시 입력'),
          ),
        ),
      ],
    );
  }

  Widget _buildPreview(AiBookingPreview preview) {
    final theme = Theme.of(context);
    final notice = preview.plan.notice;
    final membership = ref.watch(membershipProvider(widget.gymId)).value;
    final selectedCount = preview.selectedCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (notice != null) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer.withValues(alpha: .5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(notice, style: theme.textTheme.bodySmall),
          ),
          const SizedBox(height: 12),
        ],
        for (final candidate in preview.plan.candidates)
          AiBookingCandidateTile(
            candidate: candidate,
            selected: preview.selected.contains(candidate.session.id),
            onToggle: candidate.isSelectable
                ? () => ref
                    .read(aiBookingControllerProvider.notifier)
                    .toggle(candidate.session.id)
                : null,
          ),
        const Divider(height: 24),
        // Booking spends something the member cannot get back by tapping
        // undo, so show the balance before, not after.
        if (membership is CountMembership)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Icon(Icons.confirmation_number_outlined,
                    size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text(
                  '횟수권  ${membership.remainingCount}회 → '
                  '${membership.remainingCount - selectedCount}회',
                  style: theme.textTheme.labelLarge
                      ?.copyWith(color: theme.colorScheme.primary),
                ),
              ],
            ),
          ),
        Row(
          children: [
            TextButton(
              onPressed: () =>
                  ref.read(aiBookingControllerProvider.notifier).reset(),
              child: const Text('다시 입력'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: selectedCount == 0
                    ? null
                    : () =>
                        ref.read(aiBookingControllerProvider.notifier).submit(),
                child: Text(
                  selectedCount == 0 ? '예약할 수업 없음' : '$selectedCount건 예약하기',
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRunning(int done, int total) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(value: total == 0 ? null : done / total),
        const SizedBox(height: 12),
        Text(
          '$done / $total',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildResult(AiBookingDone result) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final session in result.booked)
          _ResultRow(
            icon: Icons.check_circle_outline,
            color: theme.colorScheme.primary,
            title: session.displayTimeKo,
          ),
        for (final failure in result.failures)
          _ResultRow(
            icon: Icons.cancel_outlined,
            color: theme.colorScheme.error,
            title: failure.session.displayTimeKo,
            description: failure.message,
          ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('확인'),
          ),
        ),
      ],
    );
  }

  void _fill(String example) {
    _input.value = TextEditingValue(
      text: example,
      selection: TextSelection.collapsed(offset: example.length),
    );
  }

  void _parse() {
    ref.read(aiBookingControllerProvider.notifier).parse(
          gymId: widget.gymId,
          text: _input.text,
        );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.icon,
    required this.color,
    required this.title,
    this.description,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyMedium),
                if (description != null)
                  Text(
                    description!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
