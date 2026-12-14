import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/special/data/run_analysis.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';

void main() {
  final start = DateTime(2026, 12, 10, 18);
  Workout run(int minutes) => Workout(
    id: 'r',
    sport: Sport.running,
    start: start,
    duration: Duration(minutes: minutes),
  );

  /// A course every 10 s from speed (m/s) and heart rate by time.
  WorkoutSeries course(int minutes, double Function(double t) speed, double Function(double t) hr) {
    final sp = <Pt>[];
    final hrs = <Pt>[];
    final dist = <Pt>[];
    var d = 0.0;
    for (var t = 0.0; t <= minutes * 60; t += 10) {
      sp.add(Pt(t, speed(t)));
      hrs.add(Pt(t, hr(t)));
      dist.add(Pt(t, d));
      d += speed(t) * 10;
    }
    return WorkoutSeries(speed: sp, hr: hrs, distance: dist);
  }

  test('an easy run at low heart rate builds the base', () {
    final a = analyzeRun(run(50), course(50, (_) => 3.0, (_) => 138), 190, 55);
    expect(a.type, RunType.easy);
    expect(a.shares![0], greaterThan(0.9));
    expect(a.reps, isNull);
    expect(a.halfChange!.abs(), lessThan(0.02));
    expect(a.decoupling!.abs(), lessThan(0.05));
  });

  test('long, threshold and recovery', () {
    expect(analyzeRun(run(95), course(95, (_) => 3.0, (_) => 140), 190, 55).type, RunType.long);
    expect(analyzeRun(run(40), course(40, (_) => 4.0, (_) => 172), 190, 55).type, RunType.threshold);
    expect(analyzeRun(run(25), course(25, (_) => 2.6, (_) => 120), 190, 55).type, RunType.recovery);
  });

  test('repeats are found as intervals', () {
    // Warm-up 10 min, then 6 × (60 s fast, 90 s slow), cool-down.
    bool fast(double t) => t >= 600 && t < 600 + 6 * 150 && (t - 600) % 150 < 60;
    final a = analyzeRun(
      run(30),
      course(30, (t) => fast(t) ? 4.6 : 2.9, (t) => fast(t) ? 175 : 145),
      190,
      55,
    );
    expect(a.type, RunType.intervals);
    expect(a.reps!.count, inInclusiveRange(5, 6));
    expect(a.reps!.pace, lessThan(4.0));
  });

  test('a faster second half with a rising heart is a progression', () {
    final a = analyzeRun(
      run(50),
      course(50, (t) => t < 1500 ? 2.9 : 3.3, (t) => t < 1500 ? 138 : 150),
      190,
      55,
    );
    expect(a.halfChange, lessThan(-0.05));
    expect(a.type, RunType.progression);
  });
}
