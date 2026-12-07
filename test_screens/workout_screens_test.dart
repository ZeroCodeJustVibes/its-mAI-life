// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/app/home_shell.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/pages/workout_detail_page.dart';
import 'package:its_mai_life/features/special/pages/workout_hub_page.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';

import '../test/support/app_harness.dart';
import 'screens_support.dart';
import 'tracker_screens_test.dart' show backed, seedTrackers;

/// A 47 minute run with a warm-up, three faster kilometres and a cool-down.
WorkoutSeries runSeries() {
  const length = 47 * 60;
  final dist = <Pt>[];
  final steps = <Pt>[];
  final hr = <Pt>[];
  var d = 0.0;
  var s = 0.0;
  for (var t = 0; t <= length; t += 10) {
    final fast = t > 900 && t < 1900;
    final v = (t < 300 ? 2.6 : fast ? 3.55 : 3.0) + math.sin(t / 47) * 0.12;
    if (t > 0) {
      d += v * 10;
      s += (fast ? 2.95 : 2.7) * 10;
    }
    dist.add(Pt(t.toDouble(), d));
    steps.add(Pt(t.toDouble(), s));
    final target = t < 300 ? 118 + t / 10 : fast ? 168 : 150;
    hr.add(Pt(t.toDouble(), target + math.sin(t / 23) * 3));
  }
  return WorkoutSeries(
    hr: downsample(hr),
    distance: downsample(dist),
    steps: downsample(steps),
    spo2: [for (var t = 120; t < length; t += 300) Pt(t.toDouble(), 96 - (t ~/ 300) % 3 * 0.8)],
  );
}

Future<void> seedWorkouts(WidgetTester tester) async {
  await seedTrackers(tester);
  final today = AppClock.today();
  final series = runSeries();
  final run = Workout(
    id: 'run1',
    sport: Sport.running,
    start: today.addDays(-1).add(const Duration(hours: 18, minutes: 5)),
    duration: const Duration(minutes: 47),
    source: WorkoutSource.health,
    app: 'com.strava',
    title: 'Evening run',
    meters: series.totalMeters,
    steps: series.steps.last.v.round(),
    elevation: 64,
    kcal: 612,
    avgHr: statsOf(series.hr).avg!.round(),
    maxHr: statsOf(series.hr).max!.round(),
  );
  final more = <Workout>[
    for (var i = 3; i < 28; i += 2)
      Workout(
        id: 'w$i',
        sport: i % 7 == 0 ? Sport.cycling : i % 5 == 0 ? Sport.strength : Sport.running,
        start: today.addDays(-i).add(const Duration(hours: 7, minutes: 30)),
        duration: Duration(minutes: 35 + (i * 7) % 30),
        source: WorkoutSource.health,
        meters: i % 5 == 0 ? null : 6000.0 + (i * 300) % 4000,
        avgHr: 138 + (i * 5) % 20,
      ),
  ];
  await tester.runAsync(() async {
    await LocalStore.writeSetting(WorkoutsController.storeKey, {
      'workouts': [for (final w in [run, ...more]) w.toMap()],
    });
    await LocalStore.writeSetting(WorkoutSeriesStore.key, {'run1': series.toMap()});
    await LocalStore.writeSetting('lifeProfile', {
      'birthDate': DateTime(1992, 5, 4).toIso8601String(),
      'weeklyWorkouts': 4,
    });
  });
  await seedHabits(tester, [
    testHabit(id: 'wo', name: 'Workout', color: const Color(0xFFFF6D00))
        .copyWith(special: 'workout', interval: HabitInterval.weekly, targetFrequency: 4),
    testHabit(id: 'rc', name: 'Recovery', kind: HabitKind.quantitative, perDayTarget: 0)
        .copyWith(special: 'recovery', tracking: true),
  ]);
}

void main() {
  useEmptyStore();
  setUpAll(loadAppFonts);

  testWidgets('workout tab', (tester) async {
    await seedWorkouts(tester);
    await pumpScreen(tester, backed(const WorkoutHubPage()));
    await tester.pumpAndSettle();
    for (var k = 1; k <= 4; k++) {
      await shoot(tester, 'workout_hub_$k');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('workout detail', (tester) async {
    await seedWorkouts(tester);
    await pumpScreen(tester, backed(const WorkoutDetailPage(workoutId: 'run1')));
    await tester.pumpAndSettle();
    await shoot(tester, 'workout_detail_1');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -750));
    await tester.pumpAndSettle();
    // Scrub the heart rate chart.
    final chart = find.byType(CustomPaint).at(2);
    await tester.tapAt(tester.getCenter(chart));
    await tester.pump();
    await shoot(tester, 'workout_detail_2');
    for (var k = 3; k <= 4; k++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -750));
      await tester.pumpAndSettle();
      await shoot(tester, 'workout_detail_$k');
    }
  });

  testWidgets('nav bar has Workout instead of To-Dos', (tester) async {
    await seedWorkouts(tester);
    await pumpScreen(tester, const HomeShell());
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Workout').last);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await shoot(tester, 'workout_nav');
    await tester.pump(const Duration(seconds: 3));
  });
}
