import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/ui/empty_view.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../membership/presentation/membership_providers.dart';
import 'widgets/my_gym_card.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const addGymButtonKey = Key('home-add-gym');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memberships = ref.watch(myMembershipsProvider);
    final user = ref.watch(currentUserProvider);

    return Scaffold(
      appBar: AppBar(
        // Home is the root of the stack — nothing to go back to.
        automaticallyImplyLeading: false,
        title: const Text('내 크로스핏 박스'),
        actions: [
          IconButton(
            tooltip: '로그아웃',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: addGymButtonKey,
        onPressed: () => context.pushNamed(AppRoutes.gymPicker),
        icon: const Icon(Icons.add),
        label: const Text('센터 추가'),
      ),
      body: memberships.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ErrorView(
          message: '$error',
          onRetry: () => ref.invalidate(myMembershipsProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return EmptyView(
              icon: Icons.fitness_center,
              title: '등록된 크로스핏 박스가 없습니다',
              description: '아래 버튼을 눌러 다니는 센터를 등록해 주세요.',
              action: FilledButton.icon(
                onPressed: () => context.pushNamed(AppRoutes.gymPicker),
                icon: const Icon(Icons.add),
                label: const Text('센터 등록하기'),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            itemCount: items.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${user?.displayName ?? '회원'}님, 오늘도 좋은 운동 되세요!',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                );
              }
              final membership = items[index - 1];
              return MyGymCard(
                membership: membership,
                onTap: () => context.pushNamed(
                  AppRoutes.gymDetail,
                  pathParameters: {'gymId': membership.gymId},
                ),
              );
            },
          );
        },
      ),
    );
  }
}
