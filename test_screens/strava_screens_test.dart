// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/profile/pages/health_page.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/pages/workout_form_page.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';

import '../test/support/app_harness.dart';
import 'screens_support.dart';

Widget backed(Widget child) => Builder(
      builder: (context) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: child,
      ),
    );

void main() {
  useEmptyStore();
  setUpAll(loadAppFonts);

  tearDown(() => HealthConnect.debugAccess = null);

  testWidgets('health connect page with Strava', (tester) async {
    HealthConnect.debugAccess = HealthAccess.granted;
    await pumpScreen(tester, backed(const HealthPage()));
    await tester.pumpAndSettle();
    await shoot(tester, 'strava_health');
  });

  testWidgets('a ride from Strava', (tester) async {
    final w = Workout(
      id: 'hc-s',
      sport: Sport.cycling,
      start: DateTime(2026, 12, 3, 7, 12),
      duration: const Duration(minutes: 64),
      source: WorkoutSource.health,
      healthId: 's',
      app: 'com.strava',
      title: 'Morning Ride',
      meters: 25400,
      elevation: 210,
      kcal: 610,
      avgHr: 132,
      maxHr: 171,
    );
    await pumpScreen(tester, backed(WorkoutFormPage(workout: w)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -1500),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    await shoot(tester, 'strava_workout');
  });
}
