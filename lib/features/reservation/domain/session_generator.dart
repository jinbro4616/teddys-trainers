import '../../../core/time/kst.dart';
import '../../gym/domain/gym.dart';
import 'class_session.dart';

/// Expands a gym's recurring schedule into the concrete sessions bookable on
/// [dateKst] (a Seoul wall-clock date; the time-of-day part is ignored).
///
/// Pure and side-effect free — this is the piece worth testing hardest, since
/// every capacity and ordering decision downstream depends on it.
///
/// [reservedCounts] maps a session id to its current booking count; entries
/// missing from the map mean nobody has booked that slot yet.
List<ClassSession> generateSessions({
  required Gym gym,
  required DateTime dateKst,
  Map<String, int> reservedCounts = const {},
}) {
  final date = kstDateOnly(dateKst);
  final dateKey = dateKeyOf(date);
  final weekday = date.weekday;

  final sessions = <ClassSession>[];
  for (final classTime in gym.classTimes) {
    if (!classTime.opensOn(weekday)) continue;

    final sessionId = ClassSession.buildId(dateKey, classTime.id);
    sessions.add(
      ClassSession(
        gymId: gym.id,
        dateKey: dateKey,
        classTimeId: classTime.id,
        startAt: kstToUtc(
          date.year,
          date.month,
          date.day,
          classTime.hour,
          classTime.minute,
        ),
        capacity: gym.capacityOf(classTime),
        reservedCount: reservedCounts[sessionId] ?? 0,
        label: classTime.label,
      ),
    );
  }

  sessions.sort((a, b) => a.startAt.compareTo(b.startAt));
  return sessions;
}
