import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/repository_providers.dart';
import '../domain/gym.dart';

/// Every gym a member can register with.
final gymsProvider = StreamProvider<List<Gym>>((ref) {
  return ref.watch(gymRepositoryProvider).watchGyms();
});

final gymProvider = StreamProvider.family<Gym?, String>((ref, gymId) {
  return ref.watch(gymRepositoryProvider).watchGym(gymId);
});
