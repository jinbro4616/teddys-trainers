import 'package:flutter/foundation.dart';

/// One recurring class slot a gym offers, e.g. "06:00 WOD, weekdays only".
///
/// [id] is a stable clock string such as `'0600'` and is **never** a list index:
/// session and reservation document ids are derived from it, so changing a
/// gym's schedule must not rewrite the identity of slots booked in the past.
/// To retire a slot, set [weekdays] to empty rather than deleting the entry.
@immutable
class ClassTime {
  const ClassTime({
    required this.id,
    required this.hour,
    required this.minute,
    this.durationMinutes = 60,
    this.capacity,
    this.weekdays = allWeekdays,
    this.label,
  });

  /// `DateTime.monday` .. `DateTime.sunday`.
  static const List<int> allWeekdays = [1, 2, 3, 4, 5, 6, 7];

  final String id;
  final int hour;
  final int minute;
  final int durationMinutes;

  /// Falls back to the gym's `defaultCapacity` when null.
  final int? capacity;

  final List<int> weekdays;
  final String? label;

  bool opensOn(int weekday) => weekdays.contains(weekday);

  /// `'06:00'`
  String get displayTime =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// `'오전 6:00'` / `'오후 6:00'`
  String get displayTimeKo {
    final isAm = hour < 12;
    final base = hour % 12 == 0 ? 12 : hour % 12;
    final mm = minute.toString().padLeft(2, '0');
    return '${isAm ? '오전' : '오후'} $base:$mm';
  }

  ClassTime copyWith({int? capacity, List<int>? weekdays, String? label}) {
    return ClassTime(
      id: id,
      hour: hour,
      minute: minute,
      durationMinutes: durationMinutes,
      capacity: capacity ?? this.capacity,
      weekdays: weekdays ?? this.weekdays,
      label: label ?? this.label,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ClassTime &&
      other.id == id &&
      other.hour == hour &&
      other.minute == minute &&
      other.durationMinutes == durationMinutes &&
      other.capacity == capacity &&
      other.label == label &&
      listEquals(other.weekdays, weekdays);

  @override
  int get hashCode =>
      Object.hash(id, hour, minute, durationMinutes, capacity, label,
          Object.hashAll(weekdays));
}

/// The schedule a gym gets when it does not define its own:
/// 06:00, 10:00, 11:00 and 17:00–21:00.
const List<ClassTime> kDefaultClassTimes = [
  ClassTime(id: '0600', hour: 6, minute: 0, label: 'WOD'),
  ClassTime(id: '1000', hour: 10, minute: 0, label: 'WOD'),
  ClassTime(id: '1100', hour: 11, minute: 0, label: 'WOD'),
  ClassTime(id: '1700', hour: 17, minute: 0, label: 'WOD'),
  ClassTime(id: '1800', hour: 18, minute: 0, label: 'WOD'),
  ClassTime(id: '1900', hour: 19, minute: 0, label: 'WOD'),
  ClassTime(id: '2000', hour: 20, minute: 0, label: 'WOD'),
  ClassTime(id: '2100', hour: 21, minute: 0, label: 'WOD'),
];
