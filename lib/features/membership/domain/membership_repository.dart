import 'membership.dart';

abstract interface class MembershipRepository {
  /// The member's passes, one per registered gym.
  Stream<List<Membership>> watchMyMemberships(String userId);

  Stream<Membership?> watchMembership({
    required String userId,
    required String gymId,
  });

  /// Registers a gym by creating its pass. Throws
  /// [GymAlreadyRegisteredException] when one already exists.
  Future<void> register(Membership membership);
}
