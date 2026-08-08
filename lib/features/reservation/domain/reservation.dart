import 'package:flutter/foundation.dart';

import '../../membership/domain/membership.dart';

enum ReservationStatus { reserved, cancelled }

/// A member's booking of one session.
@immutable
class Reservation {
  const Reservation({
    required this.userId,
    required this.gymId,
    required this.dateKey,
    required this.classTimeId,
    required this.startAt,
    required this.status,
    required this.membershipType,
    required this.countConsumed,
    required this.createdAt,
    this.cancelledAt,
  });

  /// `'{uid}_{gymId}_{yyyyMMdd}_{classTimeId}'`.
  ///
  /// Deterministic on purpose: double-booking the same slot becomes impossible
  /// at the storage level, and a retried request is idempotent rather than
  /// creating a second booking.
  static String buildId({
    required String userId,
    required String gymId,
    required String dateKey,
    required String classTimeId,
  }) =>
      '${userId}_${gymId}_${dateKey}_$classTimeId';

  final String userId;
  final String gymId;
  final String dateKey;
  final String classTimeId;
  final DateTime startAt;
  final ReservationStatus status;

  /// The pass kind at the time of booking.
  final MembershipType membershipType;

  /// Whether this booking actually consumed one class off a count pass.
  ///
  /// Cancellation refunds based on this snapshot rather than the member's
  /// *current* pass kind — otherwise switching passes between booking and
  /// cancelling would refund a class that was never spent.
  final bool countConsumed;

  final DateTime createdAt;
  final DateTime? cancelledAt;

  String get id => buildId(
        userId: userId,
        gymId: gymId,
        dateKey: dateKey,
        classTimeId: classTimeId,
      );

  String get sessionId => '${dateKey}_$classTimeId';

  bool get isActive => status == ReservationStatus.reserved;

  Reservation cancel(DateTime at) => Reservation(
        userId: userId,
        gymId: gymId,
        dateKey: dateKey,
        classTimeId: classTimeId,
        startAt: startAt,
        status: ReservationStatus.cancelled,
        membershipType: membershipType,
        countConsumed: countConsumed,
        createdAt: createdAt,
        cancelledAt: at,
      );

  @override
  bool operator ==(Object other) =>
      other is Reservation &&
      other.userId == userId &&
      other.gymId == gymId &&
      other.dateKey == dateKey &&
      other.classTimeId == classTimeId &&
      other.startAt == startAt &&
      other.status == status &&
      other.membershipType == membershipType &&
      other.countConsumed == countConsumed &&
      other.createdAt == createdAt &&
      other.cancelledAt == cancelledAt;

  @override
  int get hashCode => Object.hash(userId, gymId, dateKey, classTimeId, startAt,
      status, membershipType, countConsumed, createdAt, cancelledAt);
}
