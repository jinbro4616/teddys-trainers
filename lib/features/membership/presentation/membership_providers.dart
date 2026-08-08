import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/repository_providers.dart';
import '../../../core/time/kst.dart';
import '../../auth/presentation/auth_providers.dart';
import '../domain/membership.dart';

/// The member's registered gyms, one pass each.
final myMembershipsProvider = StreamProvider<List<Membership>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(const []);
  return ref.watch(membershipRepositoryProvider).watchMyMemberships(user.uid);
});

final membershipProvider =
    StreamProvider.family<Membership?, String>((ref, gymId) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(null);
  return ref
      .watch(membershipRepositoryProvider)
      .watchMembership(userId: user.uid, gymId: gymId);
});

/// The two pass shapes a member can pick when registering a gym.
enum PassOption {
  period30('30일 기간권', '등록일부터 30일간 무제한'),
  count10('10회 횟수권', '수업 10회 · 예약할 때마다 1회 차감');

  const PassOption(this.title, this.description);

  final String title;
  final String description;
}

class MembershipController extends AsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  /// Registers [gymId] by creating its pass. The gym id doubles as the
  /// document id, so registering twice is refused by the repository.
  Future<void> register({
    required String gymId,
    required PassOption option,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final user = ref.read(currentUserProvider);
      if (user == null) throw StateError('로그인이 필요합니다.');

      final now = nowUtc();
      final membership = switch (option) {
        PassOption.period30 => PeriodMembership(
            userId: user.uid,
            gymId: gymId,
            startAt: now,
            endAt: now.add(const Duration(days: 30)),
          ),
        PassOption.count10 => CountMembership(
            userId: user.uid,
            gymId: gymId,
            startAt: now,
            totalCount: 10,
          ),
      };

      await ref.read(membershipRepositoryProvider).register(membership);
    });

    final error = state.error;
    if (error != null) throw error;
  }
}

final membershipControllerProvider =
    AsyncNotifierProvider<MembershipController, void>(MembershipController.new);
