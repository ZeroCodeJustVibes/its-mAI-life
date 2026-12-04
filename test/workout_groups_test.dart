// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/pages/workouts_page.dart';

import 'support/app_harness.dart';

Workout _w(String id, Sport sport, int daysAgo, int minutes) => Workout(
      id: id,
      sport: sport,
      start: AppClock.today().addDays(-daysAgo).add(const Duration(hours: 18)),
      duration: Duration(minutes: minutes),
    );

void main() {
  useEmptyStore();

  final workouts = [
    _w('a', Sport.running, 5, 30),
    _w('b', Sport.cycling, 1, 60),
    _w('c', Sport.running, 2, 40),
    _w('d', Sport.cycling, 9, 45),
  ];

  test('workouts group by sport, the latest sport first', () {
    final groups = groupWorkouts(workouts);
    expect(groups.map((g) => g.$1), [Sport.cycling, Sport.running]);
    expect(groups.first.$2.map((w) => w.id), ['b', 'd']);
    expect(groups.last.$2.map((w) => w.id), ['c', 'a']);
  });

  testWidgets('the workout list shows one section per sport', (tester) async {
    await pumpScreen(
      tester,
      const WorkoutsPage(),
      settings: {
        'lifeWorkouts': {
          'workouts': [for (final w in workouts) w.toMap()],
        },
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Cycling'), findsOneWidget);
    expect(find.text('Running'), findsOneWidget);
    expect(find.textContaining('2 workouts'), findsNWidgets(2));
    // The latest sport is open, the other folded.
    expect(find.byType(ListTile), findsNWidgets(2 + 2));
  });
}
