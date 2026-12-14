// its mAI life: what a run trained: easy base, long run, tempo, threshold,
// intervals or a progression, from the heart rate zones, the pace over
// time and how the second half went.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';

enum RunType { recovery, easy, long, steady, tempo, threshold, intervals, progression }

/// Fast stretches that came back again and again.
typedef RunReps = ({int count, double seconds, double? pace, double? restPace});

class RunAnalysis {
  const RunAnalysis({
    required this.type,
    this.shares,
    this.reps,
    this.halfChange,
    this.decoupling,
  });

  final RunType type;

  /// Share of the time easy, at tempo, at threshold and near the maximum,
  /// from the heart rate reserve; null without heart rate.
  final List<double>? shares;
  final RunReps? reps;

  /// The second half's time against the first's: below 0 faster
  /// (a negative split).
  final double? halfChange;

  /// How far pace per heartbeat fell from the first half to the second
  /// (aerobic decoupling); under 5 % is steady endurance.
  final double? decoupling;
}

/// Intensity bands of the heart rate reserve: easy, tempo, threshold, max.
const runBands = [0.7, 0.8, 0.9];

RunAnalysis analyzeRun(Workout w, WorkoutSeries s, int maxHr, int restHr) {
  final rest = restHr > 0 ? restHr : 60;
  final minutes = w.duration.inSeconds / 60;

  // Time in each band.
  List<double>? shares;
  final hr = s.hr;
  if (hr.length >= 5) {
    final t = List<double>.filled(4, 0);
    for (var i = 0; i < hr.length; i++) {
      final dt = i + 1 < hr.length ? math.min(hr[i + 1].t - hr[i].t, 120.0) : 1.0;
      final p = hrIntensity(hr[i].v, maxHr, rest);
      final band = p < runBands[0]
          ? 0
          : p < runBands[1]
          ? 1
          : p < runBands[2]
          ? 2
          : 3;
      t[band] += dt;
    }
    final total = t.fold(0.0, (a, b) => a + b);
    if (total > 0) shares = [for (final x in t) x / total];
  }

  final reps = findReps(s.speedCourse, hr, raw: s.speed);
  final halfChange = _halves(s);
  final decoupling = reps == null ? _decoupling(s) : null;

  RunType type;
  if (reps != null) {
    type = RunType.intervals;
  } else if (shares != null) {
    final hard = shares[2] + shares[3];
    if (hard >= 0.4) {
      type = RunType.threshold;
    } else if (halfChange != null && halfChange <= -0.05 && _endsHarder(hr)) {
      type = RunType.progression;
    } else if (shares[1] + hard >= 0.5) {
      type = RunType.tempo;
    } else if (minutes >= 75) {
      type = RunType.long;
    } else if (shares[0] >= 0.9 && minutes <= 45 && _meanIntensity(hr, maxHr, rest) < 0.6) {
      type = RunType.recovery;
    } else {
      type = RunType.easy;
    }
  } else if (halfChange != null && halfChange <= -0.05) {
    type = RunType.progression;
  } else {
    type = minutes >= 75 ? RunType.long : RunType.steady;
  }
  return RunAnalysis(type: type, shares: shares, reps: reps, halfChange: halfChange, decoupling: decoupling);
}

double _meanIntensity(List<Pt> hr, int maxHr, int rest) {
  if (hr.isEmpty) return 0;
  return hr.fold(0.0, (a, p) => a + hrIntensity(p.v, maxHr, rest)) / hr.length;
}

/// The last third's heart rate above the first third's.
bool _endsHarder(List<Pt> hr) {
  if (hr.length < 6) return true;
  final n = hr.length ~/ 3;
  double mean(Iterable<Pt> l) => l.fold(0.0, (a, p) => a + p.v) / l.length;
  return mean(hr.skip(hr.length - n)) > mean(hr.take(n)) + 3;
}

/// Repeated fast stretches: at least three of 20 s or more, 12 % faster
/// than the run's middle speed (8 beats above its middle heart rate),
/// with slower stretches between. From the
/// speed, else from the heart rate.
RunReps? findReps(List<Pt> speed, List<Pt> hr, {List<Pt> raw = const []}) {
  final moving = [
    for (final p in speed)
      if (p.v > 1.2) p,
  ];
  final useSpeed = moving.length >= 20;
  final course = useSpeed ? moving : hr;
  if (course.length < 20) return null;
  final sorted = [for (final p in course) p.v]..sort();
  final mid = sorted[sorted.length ~/ 2];
  final hi = useSpeed ? mid * 1.12 : mid + 8;
  // Back out of a fast stretch just above the middle: the smoothed course
  // never quite reaches the recoveries' own pace.
  final lo = useSpeed ? mid * 1.04 : mid + 3;
  final fast = <(double, double)>[];
  final slow = <(double, double)>[];
  double? from;
  var inFast = false;
  for (final p in course) {
    if (!inFast && p.v >= hi) {
      inFast = true;
      from = p.t;
    } else if (inFast && p.v <= lo) {
      inFast = false;
      if (p.t - from! >= 20) fast.add((from, p.t));
    }
  }
  if (inFast && course.last.t - from! >= 20) fast.add((from, course.last.t));
  if (fast.length < 3) return null;
  for (var i = 0; i + 1 < fast.length; i++) {
    slow.add((fast[i].$2, fast[i + 1].$1));
  }
  // Recoveries of at least 20 s between, and reps of similar length.
  if (slow.where((r) => r.$2 - r.$1 >= 20).length < 2) return null;
  final lengths = [for (final r in fast) r.$2 - r.$1]..sort();
  final median = lengths[lengths.length ~/ 2];
  final like = fast.where((r) => (r.$2 - r.$1) >= median * 0.5 && (r.$2 - r.$1) <= median * 2).toList();
  if (like.length < 3) return null;
  // The pace inside: from the measured speed where there is one, only the
  // points clearly fast (or clearly slow) within each stretch, as the
  // smoothing blurs where they begin and end.
  final points = raw.length >= 20 ? raw : moving;
  double? paceIn(List<(double, double)> ranges, bool fastOnes) {
    if (!useSpeed) return null;
    var sum = 0.0;
    var n = 0;
    for (final p in points) {
      if (p.v <= 1.2 || (fastOnes ? p.v < hi : p.v >= hi)) continue;
      if (ranges.any((r) => p.t >= r.$1 - 30 && p.t <= r.$2)) {
        sum += p.v;
        n++;
      }
    }
    return n == 0 || sum <= 0 ? null : 1000 / 60 / (sum / n);
  }

  return (
    count: like.length,
    seconds: like.fold(0.0, (a, r) => a + r.$2 - r.$1) / like.length,
    pace: paceIn(like, true),
    restPace: paceIn(slow, false),
  );
}

/// Time of the second half of the distance against the first.
double? _halves(WorkoutSeries s) {
  final d = s.distance;
  if (d.length < 4 || d.last.v < 1000) return null;
  final half = d.last.v / 2;
  final mid = d.firstWhere((p) => p.v >= half);
  final first = mid.t - d.first.t;
  final second = d.last.t - mid.t;
  if (first <= 0 || second <= 0) return null;
  return (second - first) / first;
}

/// Speed per beat in the first half against the second.
double? _decoupling(WorkoutSeries s) {
  final speed = s.speedCourse;
  if (s.hr.length < 10 || speed.length < 10) return null;
  final end = math.min(s.hr.last.t, speed.last.t);
  final start = math.max(s.hr.first.t, speed.first.t);
  if (end - start < 20 * 60) return null;
  final mid = (start + end) / 2;
  double? ratio(double a, double b) {
    final v = meanIn(speed, a, b);
    final h = meanIn(s.hr, a, b);
    return v == null || h == null || h <= 0 ? null : v / h;
  }

  final r1 = ratio(start, mid);
  final r2 = ratio(mid, end);
  if (r1 == null || r2 == null || r1 <= 0) return null;
  return (r1 - r2) / r1;
}
