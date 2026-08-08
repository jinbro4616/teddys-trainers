import 'package:flutter/foundation.dart';

import '../../../core/time/kst.dart';

/// A concrete bookable class on a specific date.
///
/// Sessions are **derived**, not stored: a gym's `classTimes` crossed with the
/// selected date produces them. Firestore only holds a counter document per
/// session, created lazily on the first booking.
@immutable
class ClassSession {
  const ClassSession({
    required this.gymId,
    required this.dateKey,
    required this.classTimeId,
    required this.startAt,
    required this.capacity,
    this.reservedCount = 0,
    this.label,
  });

  /// `'{yyyyMMdd}_{classTimeId}'` — deterministic, so the counter document can
  /// be read inside a transaction without running a query.
  static String buildId(String dateKey, String classTimeId) =>
      '${dateKey}_$classTimeId';

  final String gymId;

  /// `yyyyMMdd` in Seoul time.
  final String dateKey;
  final String classTimeId;

  /// Absolute instant the class starts, in UTC.
  final DateTime startAt;

  /// Snapshotted when the counter document is created, so a later change to the
  /// gym's capacity cannot retroactively overbook a session.
  final int capacity;

  final int reservedCount;
  final String? label;

  String get id => buildId(dateKey, classTimeId);

  int get remainingSeats {
    final left = capacity - reservedCount;
    return left < 0 ? 0 : left;
  }

  bool get isFull => reservedCount >= capacity;

  bool isPast([DateTime? now]) => startAt.isBefore(now ?? nowUtc());

  /// `'오전 6:00'`
  String get displayTimeKo {
    final kst = toKstWallClock(startAt);
    final isAm = kst.hour < 12;
    final base = kst.hour % 12 == 0 ? 12 : kst.hour % 12;
    final mm = kst.minute.toString().padLeft(2, '0');
    return '${isAm ? '오전' : '오후'} $base:$mm';
  }

  ClassSession copyWith({int? reservedCount}) => ClassSession(
        gymId: gymId,
        dateKey: dateKey,
        classTimeId: classTimeId,
        startAt: startAt,
        capacity: capacity,
        reservedCount: reservedCount ?? this.reservedCount,
        label: label,
      );

  @override
  bool operator ==(Object other) =>
      other is ClassSession &&
      other.gymId == gymId &&
      other.dateKey == dateKey &&
      other.classTimeId == classTimeId &&
      other.startAt == startAt &&
      other.capacity == capacity &&
      other.reservedCount == reservedCount &&
      other.label == label;

  @override
  int get hashCode => Object.hash(
      gymId, dateKey, classTimeId, startAt, capacity, reservedCount, label);
}
