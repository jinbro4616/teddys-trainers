import 'package:flutter/foundation.dart';

import 'class_time.dart';

/// A CrossFit box.
@immutable
class Gym {
  const Gym({
    required this.id,
    required this.name,
    required this.address,
    this.description = '',
    this.imageUrl,
    this.timeZone = 'Asia/Seoul',
    this.defaultCapacity = 25,
    this.classTimes = kDefaultClassTimes,
  });

  final String id;
  final String name;
  final String address;
  final String description;
  final String? imageUrl;

  /// Fixed to Seoul for now; see `core/time/kst.dart`.
  final String timeZone;

  /// Used by any [ClassTime] that does not override it.
  final int defaultCapacity;

  final List<ClassTime> classTimes;

  int capacityOf(ClassTime classTime) => classTime.capacity ?? defaultCapacity;

  @override
  bool operator ==(Object other) =>
      other is Gym &&
      other.id == id &&
      other.name == name &&
      other.address == address &&
      other.description == description &&
      other.imageUrl == imageUrl &&
      other.timeZone == timeZone &&
      other.defaultCapacity == defaultCapacity &&
      listEquals(other.classTimes, classTimes);

  @override
  int get hashCode => Object.hash(id, name, address, description, imageUrl,
      timeZone, defaultCapacity, Object.hashAll(classTimes));
}
