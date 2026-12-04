import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/services/health_connect.dart';

void main() {
  final start = DateTime(2026, 12, 1, 7);
  Workout garmin() => Workout(
        id: 'hc-g',
        sport: Sport.fromHealthType(8), // biking
        start: start,
        duration: const Duration(minutes: 60),
        source: WorkoutSource.health,
        healthId: 'g',
        app: 'com.garmin.android.apps.connectmobile',
        meters: 25000,
      );
  ExerciseSession strava({int minutesLate = 1, int type = 8}) =>
      ExerciseSession(
        id: 's',
        start: start.add(Duration(minutes: minutesLate)),
        end: start.add(Duration(minutes: 60 + minutesLate)),
        type: type,
        title: 'Morning Ride',
        source: 'com.strava',
        avgHr: 132,
      );

  test('the same ride from Strava is a duplicate and fills in what is missing',
      () {
    final twin = WorkoutsController.duplicateOf([garmin()], strava());
    expect(twin?.id, 'hc-g');
    final filled = WorkoutsController.enrichFromHealth(twin!, strava())!;
    expect(filled.title, 'Morning Ride');
    expect(filled.avgHr, 132);
    expect(filled.meters, 25000);
    expect(filled.app, 'com.garmin.android.apps.connectmobile');
  });

  test('a later or different workout is not a duplicate', () {
    expect(WorkoutsController.duplicateOf([garmin()], strava(minutesLate: 50)),
        isNull);
    expect(
        WorkoutsController.duplicateOf([garmin()], strava(type: 56)), isNull);
  });

  test('the app is kept and named', () {
    final w = Workout.fromMap(garmin().toMap());
    expect(w.app, 'com.garmin.android.apps.connectmobile');
    expect(workoutAppName('com.strava'), 'Strava');
    expect(workoutAppName('org.unknown'), '');
  });

  test('a first import without the app learns it later', () {
    final old = Workout(
      id: 'hc-s',
      sport: Sport.fromHealthType(8),
      start: start,
      duration: const Duration(minutes: 60),
      source: WorkoutSource.health,
      healthId: 's',
    );
    expect(WorkoutsController.enrichFromHealth(old, strava())!.app,
        'com.strava');
  });
}
