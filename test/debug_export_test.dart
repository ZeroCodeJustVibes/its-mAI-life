import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/services/debug_export.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('the debug export holds the workouts and the heart profile, not the notes', () async {
    final day = AppClock.today().addDays(-2);
    final w = Workout(
      id: 'w1',
      sport: Sport.running,
      start: day.add(const Duration(hours: 8)),
      duration: const Duration(minutes: 40),
      source: WorkoutSource.manual,
      maxHr: 181,
    );
    final old = Workout(
      id: 'old',
      sport: Sport.running,
      start: day.addDays(-200),
      duration: const Duration(minutes: 40),
      source: WorkoutSource.manual,
    );
    const profile = UserProfile(about: 'private words', restingHeartRate: 50, hrManual: true);
    final files = await DebugExport.entries(profile: profile, workouts: [w, old], version: '1.0');
    expect(files.keys, containsAll(['info.json', 'profile.json', 'workouts.json', 'strap_series.json']));
    final workouts = jsonDecode(utf8.decode(files['workouts.json']!)) as List;
    expect(workouts.map((m) => (m as Map)['id']), ['w1']);
    final p = utf8.decode(files['profile.json']!);
    expect(p, isNot(contains('private words')));
    expect((jsonDecode(p) as Map)['heartProfile']['restHr'], 50);
  });
}
