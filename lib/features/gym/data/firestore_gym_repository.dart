import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../data/firebase/firestore_mappers.dart';
import '../domain/gym.dart';
import '../domain/gym_repository.dart';

class FirestoreGymRepository implements GymRepository {
  FirestoreGymRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _gyms =>
      _firestore.collection('gyms');

  @override
  Stream<List<Gym>> watchGyms() => _gyms.orderBy('name').snapshots().map(
        (snapshot) => snapshot.docs
            .map((doc) => gymFromMap(doc.id, doc.data()))
            .toList(growable: false),
      );

  @override
  Stream<Gym?> watchGym(String gymId) => _gyms.doc(gymId).snapshots().map(
        (doc) {
          final data = doc.data();
          return data == null ? null : gymFromMap(doc.id, data);
        },
      );

  @override
  Future<Gym?> findGym(String gymId) async {
    final doc = await _gyms.doc(gymId).get();
    final data = doc.data();
    return data == null ? null : gymFromMap(doc.id, data);
  }
}
