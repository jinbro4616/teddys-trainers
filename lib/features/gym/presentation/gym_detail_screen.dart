import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/ui/app_snack_bar.dart';
import '../../../core/ui/empty_view.dart';
import '../../membership/presentation/membership_providers.dart';
import 'gym_providers.dart';
import 'widgets/membership_summary_card.dart';

class GymDetailScreen extends ConsumerWidget {
  const GymDetailScreen({super.key, required this.gymId});

  static const reserveButtonKey = Key('gym-detail-reserve');

  final String gymId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final gym = ref.watch(gymProvider(gymId));
    final membership = ref.watch(membershipProvider(gymId));

    return Scaffold(
      appBar: AppBar(title: Text(gym.value?.name ?? '센터')),
      body: gym.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ErrorView(message: '$error'),
        data: (data) {
          if (data == null) {
            return const EmptyView(
              icon: Icons.storefront,
              title: '센터 정보를 찾을 수 없습니다',
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(data.address, style: theme.textTheme.bodyMedium),
              if (data.description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  data.description,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
              const SizedBox(height: 20),
              switch (membership) {
                AsyncData(value: final value) when value != null =>
                  MembershipSummaryCard(membership: value),
                AsyncData() => const _NoMembershipCard(),
                AsyncError(:final error) => ErrorView(message: '$error'),
                _ => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    ),
                  ),
              },
              const SizedBox(height: 24),
              Text('메뉴', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              _ActionGrid(gymId: gymId),
            ],
          );
        },
      ),
    );
  }
}

class _NoMembershipCard extends StatelessWidget {
  const _NoMembershipCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerHighest,
      child: const Padding(
        padding: EdgeInsets.all(20),
        child: Text('이 센터에 등록된 수강권이 없습니다.'),
      ),
    );
  }
}

/// The four entry points. Only booking is built out; the rest announce that
/// they are not ready rather than pretending to work.
class _ActionGrid extends StatelessWidget {
  const _ActionGrid({required this.gymId});

  final String gymId;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.5,
      children: [
        _ActionTile(
          key: GymDetailScreen.reserveButtonKey,
          icon: Icons.event_available,
          label: '수업 예약',
          primary: true,
          onTap: () => context.pushNamed(
            AppRoutes.reserve,
            pathParameters: {'gymId': gymId},
          ),
        ),
        _ActionTile(
          icon: Icons.card_membership,
          label: '수강권 구매',
          onTap: () => _comingSoon(context, '수강권 구매'),
        ),
        _ActionTile(
          icon: Icons.shopping_bag_outlined,
          label: '굿즈 구매',
          onTap: () => _comingSoon(context, '굿즈 구매'),
        ),
        _ActionTile(
          icon: Icons.headset_mic_outlined,
          label: '문의하기',
          onTap: () => _comingSoon(context, '문의하기'),
        ),
      ],
    );
  }

  void _comingSoon(BuildContext context, String name) {
    showAppToast(context, '$name 기능은 준비 중입니다');
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = primary
        ? theme.colorScheme.primary
        : theme.colorScheme.surfaceContainerHighest;
    final foreground = primary
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurfaceVariant;

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 28, color: foreground),
            const SizedBox(height: 8),
            Text(
              label,
              style: theme.textTheme.titleSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (!primary)
              Text(
                '준비 중',
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
          ],
        ),
      ),
    );
  }
}
