import 'gym.dart';

abstract interface class GymRepository {
  /// All gyms a member can register with.
  Stream<List<Gym>> watchGyms();

  Stream<Gym?> watchGym(String gymId);

  Future<Gym?> findGym(String gymId);
}
