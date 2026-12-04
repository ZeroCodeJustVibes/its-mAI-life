import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/statistics/data/monthly_recap.dart';
import 'package:its_mai_life/services/health_connect.dart';

import 'support/app_harness.dart';

void main() {
  final today = DateTime(2026, 12, 4);
  List<DateTime> novDays(bool Function(int day) keep) => [
        for (var d = 1; d <= 30; d++)
          if (keep(d)) DateTime(2026, 11, d),
      ];

  Habit habit(String id, List<DateTime> done) => testHabit(
        id: id,
        name: id,
        done: done,
      ).copyWith(createdAt: DateTime(2026, 9, 1));

  test('a month ranks its frequent habits and counts the month', () {
    final read = habit('read', novDays((d) => d <= 20));
    final run = habit('run', novDays((d) => d.isEven));
    final rare = habit('rare', novDays((d) => d == 3));
    final recap =
        MonthlyRecap.of([rare, run, read], DateTime(2026, 11), today: today)!;
    expect(recap.habits.map((h) => h.habit.id), ['read', 'run']);
    final top = recap.top!;
    expect(top.days, 20);
    expect(top.bestRun, 20);
    expect(top.scheduled, 30);
    expect(top.ratePct, 67);
    expect(recap.totalDone, 20 + 15 + 1);
    expect(recap.activeDays, 25);
    expect(recap.perfectDays, 0);
  });

  test('the change compares with the month before', () {
    final read = habit('read', [
      ...novDays((d) => d <= 10),
      for (var d = 1; d <= 4; d++) DateTime(2026, 10, d),
    ]);
    final recap = MonthlyRecap.of([read], DateTime(2026, 11), today: today)!;
    expect(recap.top!.change, 6);
  });

  test('the running month counts up to today; empty months drop out', () {
    final read = habit('read', [
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 2),
      ...novDays((d) => true),
    ]);
    final recaps = MonthlyRecap.recent([read], today: today);
    expect(recaps.map((r) => r.month.month), [12, 11]);
    expect(recaps.first.totalDone, 2);
  });

  test('a re-import fills in what the watch synced later', () {
    final old = Workout(
      id: 'hc-1',
      sport: Sport.other,
      start: today,
      duration: const Duration(minutes: 30),
      source: WorkoutSource.health,
      healthId: '1',
    );
    final later = ExerciseSession(
      id: '1',
      start: today,
      end: today.add(const Duration(minutes: 30)),
      type: 56,
      meters: 5000,
      avgHr: 150,
      maxHr: 171,
      elevation: 40,
    );
    final filled = WorkoutsController.enrichFromHealth(old, later)!;
    expect(filled.sport, Sport.running);
    expect(filled.meters, 5000);
    expect(filled.avgHr, 150);
    expect(filled.maxHr, 171);
    expect(filled.elevation, 40);
    expect(WorkoutsController.enrichFromHealth(filled, later), isNull);
  });
}
