/// Korea has no daylight saving time, so a fixed +9 offset is exact and we can
/// avoid pulling in the `timezone` package.
///
/// Two representations are used deliberately and must not be mixed up:
///
/// * **instant** — a real UTC `DateTime` (`isUtc == true`). Everything stored in
///   Firestore and every comparison against "now" uses this.
/// * **KST wall clock** — a `DateTime` whose *fields* (year/month/day/hour) read
///   as Seoul local time. Produced by [toKstWallClock]. Only ever used to derive
///   calendar values such as a date key or a weekday. Never store it.
library;

const Duration kstOffset = Duration(hours: 9);

/// The current instant, in UTC.
DateTime nowUtc() => DateTime.now().toUtc();

/// Shifts an instant so its fields read as Seoul wall-clock time.
DateTime toKstWallClock(DateTime instant) => instant.toUtc().add(kstOffset);

/// The current Seoul wall-clock time.
DateTime nowKstWallClock() => toKstWallClock(nowUtc());

/// Converts a Seoul wall-clock date/time into the instant it refers to.
DateTime kstToUtc(int year, int month, int day, [int hour = 0, int minute = 0]) {
  return DateTime.utc(year, month, day, hour, minute).subtract(kstOffset);
}

/// Midnight of [wallClock]'s day, still expressed as a wall clock.
DateTime kstDateOnly(DateTime wallClock) {
  return DateTime.utc(wallClock.year, wallClock.month, wallClock.day);
}

/// Today's date in Seoul, as a wall clock at midnight.
DateTime todayKst() => kstDateOnly(nowKstWallClock());

/// `yyyyMMdd` for a Seoul wall-clock date. This is the key half of every
/// session and reservation document id, so its format must never change.
String dateKeyOf(DateTime wallClock) {
  final y = wallClock.year.toString().padLeft(4, '0');
  final m = wallClock.month.toString().padLeft(2, '0');
  final d = wallClock.day.toString().padLeft(2, '0');
  return '$y$m$d';
}

/// Whole days from [from] to [to], both taken as Seoul wall-clock dates.
/// Negative when [to] is in the past.
int daysBetweenKst(DateTime from, DateTime to) {
  return kstDateOnly(to).difference(kstDateOnly(from)).inDays;
}
