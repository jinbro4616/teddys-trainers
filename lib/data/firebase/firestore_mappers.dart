import 'package:cloud_firestore/cloud_firestore.dart';

import '../../features/gym/domain/class_time.dart';
import '../../features/gym/domain/gym.dart';
import '../../features/membership/domain/membership.dart';
import '../../features/reservation/domain/reservation.dart';

/// Hand-written mappers between domain objects and Firestore maps.
///
/// Kept manual rather than generated: there are five shapes here and the
/// build_runner round trip costs more than it saves at this size.

DateTime _dateFrom(Object? value) {
  if (value is Timestamp) return value.toDate().toUtc();
  if (value is DateTime) return value.toUtc();
  if (value is String) return DateTime.parse(value).toUtc();
  throw FormatException('날짜 형식을 해석할 수 없습니다: $value');
}

DateTime? _dateFromNullable(Object? value) =>
    value == null ? null : _dateFrom(value);

int _intFrom(Object? value, int fallback) =>
    value is num ? value.toInt() : fallback;

// --- ClassTime ---------------------------------------------------------------

ClassTime classTimeFromMap(Map<String, dynamic> map) {
  final weekdays = (map['weekdays'] as List?)
          ?.map((e) => (e as num).toInt())
          .toList(growable: false) ??
      ClassTime.allWeekdays;
  return ClassTime(
    id: map['id'] as String,
    hour: _intFrom(map['hour'], 0),
    minute: _intFrom(map['minute'], 0),
    durationMinutes: _intFrom(map['durationMinutes'], 60),
    capacity: map['capacity'] == null ? null : _intFrom(map['capacity'], 0),
    weekdays: weekdays,
    label: map['label'] as String?,
  );
}

Map<String, dynamic> classTimeToMap(ClassTime classTime) => {
      'id': classTime.id,
      'hour': classTime.hour,
      'minute': classTime.minute,
      'durationMinutes': classTime.durationMinutes,
      'capacity': classTime.capacity,
      'weekdays': classTime.weekdays,
      'label': classTime.label,
    };

// --- Gym ---------------------------------------------------------------------

Gym gymFromMap(String id, Map<String, dynamic> map) {
  final rawTimes = map['classTimes'] as List?;
  final classTimes = rawTimes == null || rawTimes.isEmpty
      ? kDefaultClassTimes
      : rawTimes
          .map((e) => classTimeFromMap(Map<String, dynamic>.from(e as Map)))
          .toList(growable: false);
  return Gym(
    id: id,
    name: map['name'] as String? ?? '',
    address: map['address'] as String? ?? '',
    description: map['description'] as String? ?? '',
    imageUrl: map['imageUrl'] as String?,
    timeZone: map['timeZone'] as String? ?? 'Asia/Seoul',
    defaultCapacity: _intFrom(map['defaultCapacity'], 25),
    classTimes: classTimes,
  );
}

Map<String, dynamic> gymToMap(Gym gym) => {
      'name': gym.name,
      'address': gym.address,
      'description': gym.description,
      'imageUrl': gym.imageUrl,
      'timeZone': gym.timeZone,
      'defaultCapacity': gym.defaultCapacity,
      'classTimes': gym.classTimes.map(classTimeToMap).toList(),
    };

// --- Membership --------------------------------------------------------------

Membership membershipFromMap(
  String userId,
  String gymId,
  Map<String, dynamic> map,
) {
  final type = map['type'] as String?;
  final startAt = _dateFrom(map['startAt']);
  final active = map['active'] as bool? ?? true;

  if (type == 'count') {
    return CountMembership(
      userId: userId,
      gymId: gymId,
      startAt: startAt,
      totalCount: _intFrom(map['totalCount'], 0),
      usedCount: _intFrom(map['usedCount'], 0),
      expiresAt: _dateFromNullable(map['expiresAt']),
      active: active,
    );
  }
  return PeriodMembership(
    userId: userId,
    gymId: gymId,
    startAt: startAt,
    endAt: _dateFrom(map['endAt']),
    active: active,
  );
}

Map<String, dynamic> membershipToMap(Membership membership) {
  final base = <String, dynamic>{
    'gymId': membership.gymId,
    'startAt': Timestamp.fromDate(membership.startAt),
    'active': membership.active,
  };
  return switch (membership) {
    PeriodMembership(:final endAt) => {
        ...base,
        'type': 'period',
        'endAt': Timestamp.fromDate(endAt),
      },
    CountMembership(:final totalCount, :final usedCount, :final expiresAt) => {
        ...base,
        'type': 'count',
        'totalCount': totalCount,
        'usedCount': usedCount,
        'expiresAt': expiresAt == null ? null : Timestamp.fromDate(expiresAt),
      },
  };
}

// --- Reservation -------------------------------------------------------------

Reservation reservationFromMap(Map<String, dynamic> map) => Reservation(
      userId: map['userId'] as String,
      gymId: map['gymId'] as String,
      dateKey: map['dateKey'] as String,
      classTimeId: map['classTimeId'] as String,
      startAt: _dateFrom(map['startAt']),
      status: map['status'] == 'cancelled'
          ? ReservationStatus.cancelled
          : ReservationStatus.reserved,
      membershipType: map['membershipType'] == 'count'
          ? MembershipType.count
          : MembershipType.period,
      countConsumed: map['countConsumed'] as bool? ?? false,
      createdAt: _dateFrom(map['createdAt']),
      cancelledAt: _dateFromNullable(map['cancelledAt']),
    );

Map<String, dynamic> reservationToMap(Reservation reservation) => {
      'userId': reservation.userId,
      'gymId': reservation.gymId,
      'sessionId': reservation.sessionId,
      'dateKey': reservation.dateKey,
      'classTimeId': reservation.classTimeId,
      'startAt': Timestamp.fromDate(reservation.startAt),
      'status': reservation.status.name,
      'membershipType': reservation.membershipType.name,
      'countConsumed': reservation.countConsumed,
      'createdAt': Timestamp.fromDate(reservation.createdAt),
      'cancelledAt': reservation.cancelledAt == null
          ? null
          : Timestamp.fromDate(reservation.cancelledAt!),
    };
