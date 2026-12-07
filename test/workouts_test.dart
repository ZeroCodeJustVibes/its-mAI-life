// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/today/today_life.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/sleep_card.dart';
import 'package:its_mai_life/features/special/widgets/workout_card.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

Habit _workoutHabit() => testHabit(id: 'gym', name: 'Workout').copyWith(
  special: 'workout',
  interval: HabitInterval.weekly,
  targetFrequency: 3,
  createdAt: AppClock.today().addDays(-30),
);

Workout _ride(DateTime start) => Workout(
  id: 'ride',
  sport: Sport.cycling,
  start: start,
  duration: const Duration(minutes: 50),
  meters: 21000,
  steps: 4000,
);

void main() {
  useEmptyStore();

  test('a sport change drops metrics that do not fit', () {
    final w = _ride(DateTime(2026, 12, 1, 8));
    expect(w.fitted().steps, isNull);
    expect(w.fitted().meters, 21000);
    final climb = w.copyWith(sport: Sport.climbing, routes: 12).fitted();
    expect(climb.meters, isNull);
    expect(climb.routes, 12);
    expect(w.speedKmh!.toStringAsFixed(1), '25.2');
  });

  test('workouts survive a round trip', () {
    final w = _ride(DateTime(2026, 12, 1, 8)).copyWith(avgHr: 140, notes: 'x');
    final back = Workout.fromMap(w.toMap());
    expect(back.sport, Sport.cycling);
    expect(back.duration, const Duration(minutes: 50));
    expect(back.avgHr, 140);
    expect(back.notes, 'x');
  });

  testWidgets('logging a workout checks off the habit, deleting undoes it', (
    tester,
  ) async {
    await seedHabits(tester, [_workoutHabit()]);
    await pumpScreen(tester, const HomePage());
    final context = tester.element(find.byType(HomePage));
    final habits = context.read<HabitsController>();
    final workouts = context.read<WorkoutsController>();
    final morning = DateTime.now().subtract(const Duration(minutes: 1));

    await tester.runAsync(() => workouts.save(_ride(morning), habits));
    await tester.pump();
    final day = AppClock.today();
    expect(habits.byId('gym')!.completions.containsKey(day.dayKey), isTrue);
    expect(workouts.weekOf(day), hasLength(1));
    expect(workouts.quickSports.first, Sport.cycling);

    await tester.runAsync(() => workouts.remove('ride', habits));
    await tester.pump();
    expect(habits.byId('gym')!.completions.containsKey(day.dayKey), isFalse);
  });

  testWidgets('smart habits show their card instead of a list row', (
    tester,
  ) async {
    await seedHabits(tester, [
      _workoutHabit(),
      testHabit(
        id: 'sleep',
        name: 'Sleep',
        kind: HabitKind.quantitative,
        perDayTarget: 480,
        order: 1,
      ).copyWith(special: 'sleep'),
      testHabit(id: 'read', name: 'Read', order: 2),
    ]);
    await pumpScreen(tester, const HomePage());
    // One Smart views row on Today; its cards are on their own page.
    expect(find.byType(WorkoutCard), findsNothing);
    expect(find.text('0 of 1 done today · 1 tracker'), findsOneWidget);
    await tester.tap(find.text('Smart views'));
    await tester.pumpAndSettle();
    expect(find.byType(SmartViewsPage), findsOneWidget);
    expect(find.byType(WorkoutCard), findsOneWidget);
    expect(find.byType(SleepCard), findsOneWidget);
    expect(find.text('0 of 3 this week'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Read'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Read'), findsWidgets);
  });

  testWidgets('recommended habits create smart habits from the profile', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const HomePage(),
    );
    await tester.tap(find.text('Recommended habits').first);
    await tester.pumpAndSettle();
    expect(find.text('Add 4'), findsOneWidget);
    await tester.tap(find.text('Add 4'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    // Let the home widget's delayed sync run.
    await tester.pump(const Duration(seconds: 1));
    final habits = tester
        .element(find.byType(HomePage))
        .read<HabitsController>()
        .habits;
    expect(
      habits.map((h) => h.special).toSet(),
      containsAll(['sleep', 'workout']),
    );
    final sleep = habits.firstWhere((h) => h.special == 'sleep');
    expect(sleep.perDayTarget, 480);
    expect(sleep.hasMinimum, isTrue);
    final steps = habits.firstWhere((h) => h.readsSteps);
    expect(steps.perDayTarget, 8000);
    await openSmartViews(tester);
    expect(find.byType(WorkoutCard), findsOneWidget);
    expect(find.byType(Scaffold), findsWidgets);
  });
}
