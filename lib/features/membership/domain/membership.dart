import 'package:flutter/foundation.dart';

import '../../../core/time/kst.dart';

enum MembershipType { period, count }

/// A member's pass at one gym.
///
/// Modelled as a sealed union so the UI must handle both kinds — adding a third
/// pass type later surfaces as a compile error at every switch instead of a
/// silently missing branch.
///
/// The document id is the gym id, which makes "registered at this gym" and
/// "holds a pass here" the same record and rules out duplicate registration.
@immutable
sealed class Membership {
  const Membership({
    required this.userId,
    required this.gymId,
    required this.startAt,
    this.active = true,
  });

  final String userId;
  final String gymId;
  final DateTime startAt;
  final bool active;

  String get id => gymId;

  MembershipType get type;

  /// Whether a booking may be made against this pass right now.
  bool get isUsable;

  /// Short line for the detail screen, e.g. `'23일 남음'` or `'7회 남음'`.
  String get summaryLabel;
}

/// A pass valid until a date, regardless of how many classes are taken.
final class PeriodMembership extends Membership {
  const PeriodMembership({
    required super.userId,
    required super.gymId,
    required super.startAt,
    required this.endAt,
    super.active,
  });

  final DateTime endAt;

  @override
  MembershipType get type => MembershipType.period;

  /// Days left counting today, so a pass expiring today reads as "1일 남음".
  /// Never negative.
  int get remainingDays {
    final days = daysBetweenKst(nowKstWallClock(), toKstWallClock(endAt)) + 1;
    return days < 0 ? 0 : days;
  }

  bool get isExpired => remainingDays <= 0;

  @override
  bool get isUsable => active && !isExpired;

  @override
  String get summaryLabel => isExpired ? '만료됨' : '$remainingDays일 남음';

  PeriodMembership copyWith({bool? active}) => PeriodMembership(
        userId: userId,
        gymId: gymId,
        startAt: startAt,
        endAt: endAt,
        active: active ?? this.active,
      );

  @override
  bool operator ==(Object other) =>
      other is PeriodMembership &&
      other.userId == userId &&
      other.gymId == gymId &&
      other.startAt == startAt &&
      other.endAt == endAt &&
      other.active == active;

  @override
  int get hashCode => Object.hash(userId, gymId, startAt, endAt, active);
}

/// A pass with a fixed number of classes.
///
/// [usedCount] is stored rather than a decreasing "remaining" field: it makes
/// the history auditable and lets security rules constrain writes to a ±1 delta.
final class CountMembership extends Membership {
  const CountMembership({
    required super.userId,
    required super.gymId,
    required super.startAt,
    required this.totalCount,
    this.usedCount = 0,
    this.expiresAt,
    super.active,
  });

  final int totalCount;
  final int usedCount;
  final DateTime? expiresAt;

  int get remainingCount {
    final left = totalCount - usedCount;
    return left < 0 ? 0 : left;
  }

  bool get isExpired {
    final expiry = expiresAt;
    if (expiry == null) return false;
    return daysBetweenKst(nowKstWallClock(), toKstWallClock(expiry)) < 0;
  }

  @override
  MembershipType get type => MembershipType.count;

  @override
  bool get isUsable => active && remainingCount > 0 && !isExpired;

  @override
  String get summaryLabel {
    if (isExpired) return '만료됨';
    return '$remainingCount회 남음';
  }

  CountMembership copyWith({int? usedCount, bool? active}) => CountMembership(
        userId: userId,
        gymId: gymId,
        startAt: startAt,
        totalCount: totalCount,
        usedCount: usedCount ?? this.usedCount,
        expiresAt: expiresAt,
        active: active ?? this.active,
      );

  @override
  bool operator ==(Object other) =>
      other is CountMembership &&
      other.userId == userId &&
      other.gymId == gymId &&
      other.startAt == startAt &&
      other.totalCount == totalCount &&
      other.usedCount == usedCount &&
      other.expiresAt == expiresAt &&
      other.active == active;

  @override
  int get hashCode => Object.hash(
      userId, gymId, startAt, totalCount, usedCount, expiresAt, active);
}
