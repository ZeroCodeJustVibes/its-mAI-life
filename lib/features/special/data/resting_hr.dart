// its mAI life: the heart profile, resting and maximum heart rate, from what
// was recorded (or as set by hand), and the zones that count from it.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// Where a value of the heart profile comes from.
enum HrSource { manual, detected, age, fallback, none }

typedef HeartProfile = ({
  int maxHr,
  HrSource maxSource,
  int maxWorkouts,
  int restHr,
  HrSource restSource,
  int restDays,
});

/// The highest heart rate held for five readings in a row: a single spike
/// (a loose strap, static) does not count. Null for fewer than five.
int? sustainedPeak(List<Pt> hr) {
  if (hr.length < 5) return null;
  var best = 0.0;
  for (var i = 2; i + 2 < hr.length; i++) {
    final w = [for (var k = i - 2; k <= i + 2; k++) hr[k].v]..sort();
    best = math.max(best, w[2]);
  }
  return best.round();
}

/// The maximum heart rate seen in workouts of the last year, with outliers
/// left out: each workout's peak held for a few seconds, then the highest
/// peak that another workout comes within 5 bpm of. A single far higher
/// reading is not believed. Null without workout heart rates.
({int bpm, int workouts})? detectMaxHr(
  Iterable<Workout> workouts,
  DateTime day, {
  WorkoutSeries? Function(String id)? series,
}) {
  // Asked on every heartbeat of a live workout: the last answer holds while
  // the workouts, the kept courses and the day are the same.
  final key = (identityHashCode(workouts), workouts.length, HealthDb.generation, day.epochDay);
  if (series == null && _maxCache?.key == key) return _maxCache!.value;
  final value = _detectMaxHr(workouts, day, series ?? WorkoutSeriesStore.of);
  if (series == null) _maxCache = (key: key, value: value);
  return value;
}

({Object key, ({int bpm, int workouts})? value})? _maxCache;

/// Detects again from all that was recorded: reads the heart rate course of
/// every workout of the last year (only those lately opened are at hand
/// otherwise), then forgets the last answer.
Future<void> recalculateHeartProfile(Iterable<Workout> workouts, DateTime day) async {
  final since = day.addDays(-365);
  await WorkoutSeriesStore.preload([
    for (final w in workouts)
      if (!w.start.isBefore(since)) w.id,
  ]);
  _maxCache = null;
}

({int bpm, int workouts})? _detectMaxHr(
  Iterable<Workout> workouts,
  DateTime day,
  WorkoutSeries? Function(String id) series,
) {
  final since = day.addDays(-365);
  final peaks = <int>[];
  for (final w in workouts) {
    if (w.start.isBefore(since) || w.start.isAfter(day.addDays(1))) continue;
    final s = series(w.id);
    final p = (s == null ? null : sustainedPeak(s.hr)) ?? w.maxHr;
    if (p != null && p >= 100 && p <= 225) peaks.add(p);
  }
  if (peaks.isEmpty) return null;
  peaks.sort((a, b) => b - a);
  if (peaks.length == 1) return (bpm: peaks.first, workouts: 1);
  for (var i = 0; i + 1 < peaks.length; i++) {
    if (peaks[i] - peaks[i + 1] <= 5) return (bpm: peaks[i], workouts: peaks.length);
  }
  return (bpm: peaks[1], workouts: peaks.length);
}

/// The resting heart rate measured: the median of the days of the last 30
/// (or, with fewer than three, 90) that have one, plausible values only.
({int bpm, int days})? detectRestingHr(DateTime day) {
  final all = HeartDays.all();
  for (final span in const [30, 90]) {
    final from = day.addDays(-span).epochDay;
    final values = [
      for (final e in all.entries)
        if (dayKeyEpoch(e.key) >= from && dayKeyEpoch(e.key) <= day.epochDay)
          if (e.value.resting case final r? when r >= 30 && r <= 110) r,
    ]..sort();
    if (values.length >= 3 || (span == 90 && values.isNotEmpty)) {
      return (bpm: values[values.length ~/ 2], days: values.length);
    }
  }
  return null;
}

/// The heart profile on [day]: the values set by hand when the profile says
/// so, else what was recorded. Without enough workouts the maximum is at
/// least 220 − age, as one easy workout says little about the maximum.
HeartProfile heartProfileOf(UserProfile profile, Iterable<Workout> workouts, DateTime day) {
  final fromAge = profile.maxHeartRateOn(day);
  final int maxHr;
  final HrSource maxSource;
  var maxWorkouts = 0;
  if (profile.hrManual && profile.maxHeartRate > 0) {
    (maxHr, maxSource) = (profile.maxHeartRate, HrSource.manual);
  } else if (detectMaxHr(workouts, day) case final d?) {
    maxWorkouts = d.workouts;
    if (d.workouts >= 3 || fromAge == null || d.bpm >= fromAge) {
      (maxHr, maxSource) = (math.max(d.bpm, 120), HrSource.detected);
    } else {
      (maxHr, maxSource) = (fromAge, HrSource.age);
    }
  } else if (fromAge != null) {
    (maxHr, maxSource) = (fromAge, HrSource.age);
  } else {
    (maxHr, maxSource) = (190, HrSource.fallback);
  }

  final int restHr;
  final HrSource restSource;
  var restDays = 0;
  if (profile.hrManual && profile.restingHeartRate > 0) {
    (restHr, restSource) = (profile.restingHeartRate, HrSource.manual);
  } else if (detectRestingHr(day) case final d?) {
    restDays = d.days;
    (restHr, restSource) = (d.bpm, HrSource.detected);
  } else {
    (restHr, restSource) = (0, HrSource.none);
  }
  return (
    maxHr: maxHr,
    maxSource: maxSource,
    maxWorkouts: maxWorkouts,
    restHr: restHr,
    restSource: restSource,
    restDays: restDays,
  );
}

/// The maximum heart rate on [day], as [heartProfileOf] finds it.
int maxHrFor(UserProfile profile, Iterable<Workout> workouts, DateTime day) =>
    heartProfileOf(profile, workouts, day).maxHr;

/// The resting heart rate, set by hand or measured; 0 when not known.
int restingHrFor(UserProfile profile) {
  if (profile.hrManual && profile.restingHeartRate > 0) return profile.restingHeartRate;
  return detectRestingHr(AppClock.today())?.bpm ?? 0;
}

/// The resting heart rate the heart rate zones count from: with Karvonen
/// zones (the default) the resting heart rate, else 0 (share of the maximum).
int zoneRestHrFor(UserProfile profile) => profile.hrZonesReserve ? restingHrFor(profile) : 0;
