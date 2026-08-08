import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/app_snack_bar.dart';
import '../../../core/ui/empty_view.dart';
import '../../membership/presentation/membership_providers.dart';
import '../domain/gym.dart';
import 'gym_providers.dart';

/// Pick a gym to register, then pick which pass to register with.
class GymPickerScreen extends ConsumerWidget {
  const GymPickerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gyms = ref.watch(gymsProvider);
    final registered = ref.watch(myMembershipsProvider).value ?? const [];
    final registeredIds = {for (final m in registered) m.gymId};

    return Scaffold(
      // Back arrow is drawn automatically: this is a child route of home.
      appBar: AppBar(title: const Text('센터 선택')),
      body: gyms.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ErrorView(
          message: '$error',
          onRetry: () => ref.invalidate(gymsProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyView(
              icon: Icons.storefront,
              title: '선택할 수 있는 센터가 없습니다',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final gym = items[index];
              final already = registeredIds.contains(gym.id);
              return _GymTile(
                gym: gym,
                alreadyRegistered: already,
                onTap: already ? null : () => _register(context, ref, gym),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _register(
      BuildContext context, WidgetRef ref, Gym gym) async {
    final option = await showModalBottomSheet<PassOption>(
      context: context,
      showDragHandle: true,
      builder: (context) => _PassPickerSheet(gymName: gym.name),
    );
    if (option == null || !context.mounted) return;

    try {
      await ref
          .read(membershipControllerProvider.notifier)
          .register(gymId: gym.id, option: option);
      if (!context.mounted) return;
      showAppToast(context, '${gym.name} 등록이 완료되었습니다');
      context.pop();
    } catch (error) {
      if (!context.mounted) return;
      showAppError(context, error);
    }
  }
}

class _GymTile extends StatelessWidget {
  const _GymTile({
    required this.gym,
    required this.alreadyRegistered,
    required this.onTap,
  });

  final Gym gym;
  final bool alreadyRegistered;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            gym.name,
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (alreadyRegistered) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '등록됨',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      gym.address,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    if (gym.description.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        gym.description,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.outline),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                alreadyRegistered ? Icons.check_circle : Icons.add_circle_outline,
                color: alreadyRegistered
                    ? theme.colorScheme.outlineVariant
                    : theme.colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PassPickerSheet extends StatelessWidget {
  const _PassPickerSheet({required this.gymName});

  final String gymName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$gymName 수강권 선택', style: theme.textTheme.titleMedium),
            const SizedBox(height: 16),
            for (final option in PassOption.values) ...[
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(option),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(option.title),
                    Text(
                      option.description,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}
