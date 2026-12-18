import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/special/data/run_modes.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_plan.dart';
import 'package:its_mai_life/features/trackers/data/recovery.dart';

Workout w(String id, DateTime start, Sport sport, int minutes, {double? climb, double? km, int? avgHr}) => Workout(
  id: id,
  sport: sport,
  start: start,
  duration: Duration(minutes: minutes),
  elevation: climb,
  meters: km == null ? null : km * 1000,
  avgHr: avgHr,
);

void main() {
  final today = DateTime(2026, 12, 16); // a Wednesday

  test('a workout serves the goals its length, climb and heart say', () {
    expect(goalsServed(w('a', today, Sport.running, 60, km: 10)), contains(TrainingGoal.endurance));
    expect(goalsServed(w('b', today, Sport.running, 50, km: 8.7, climb: 807)), contains(TrainingGoal.uphill));
    expect(goalsServed(w('c', today, Sport.running, 40, avgHr: 165)), contains(TrainingGoal.speed));
    expect(goalsServed(w('d', today, Sport.strength, 45)), {TrainingGoal.strength, TrainingGoal.health});
  });

  test('the goal that got the least work comes next', () {
    final goals = [TrainingGoal.uphill, TrainingGoal.speed, TrainingGoal.endurance];
    expect(nextGoal(goals, const [], today), TrainingGoal.uphill);
    final done = [
      w('a', today.subtract(const Duration(days: 2)), Sport.running, 60, km: 9, climb: 600),
      w('b', today.subtract(const Duration(days: 4)), Sport.running, 50, km: 10),
    ];
    expect(nextGoal(goals, done, today), TrainingGoal.speed);
  });

  test('sessions per goal and day, energy shortens them', () {
    final s = sessionFor(TrainingGoal.speed, Intensity.hard)!;
    expect((s.kind, s.runMode, s.runOption), (SessionKind.intervals, RunMode.vo2max, 5));
    expect(sessionFor(TrainingGoal.endurance, Intensity.easy)!.runMode, RunMode.zone2);
    expect(sessionFor(TrainingGoal.trail, Intensity.moderate, weekend: true)!.kind, SessionKind.longTrail);
    expect(sessionFor(TrainingGoal.uphill, Intensity.rest), isNull);
    expect(sessionFor(TrainingGoal.endurance, Intensity.easy, scale: 0.8)!.minutes, (35, 50));
    expect(energyAdjusted(Intensity.hard, 30).intensity, Intensity.moderate);
    expect(energyAdjusted(Intensity.hard, 80).lowered, isFalse);
  });

  test('the plan picks the goal session, energy takes the edge off', () {
    final plan = WorkoutPlan.of(
      today: today,
      workouts: const [],
      loads: const {},
      goal: 3,
      recovery: RecoveryLevel.high,
      goals: const [TrainingGoal.speed],
    );
    expect(plan.today.session?.goal, TrainingGoal.speed);
    final tired = WorkoutPlan.of(
      today: today,
      workouts: const [],
      loads: const {},
      goal: 3,
      recovery: RecoveryLevel.high,
      goals: const [TrainingGoal.speed],
      energy: 25,
    );
    expect(tired.today.reasons, contains(PlanReason.energyLow));
    expect(tired.today.intensity, isNot(Intensity.hard));
  });
}
