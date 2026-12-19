// its mAI life: what the training does over time. Robust statistics over the
// workouts and body signals, not a learned model: with a few dozen workouts a
// model would only learn noise, while medians of six-week windows show real
// change. Each metric compares the last six weeks with the six before.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/services/health_sync.dart';

enum Metric { efficiency, z2Pace, bestPace, climbRate, weeklyMinutes, weeklyLoad, longest, restingHr, hrv, vo2max }

/// Whether more of a metric is better.
bool higherIsBetter(Metric m) => switch (m) {
  Metric.bestPace || Metric.z2Pace || Metric.restingHr => false,
  _ => true,
};

/// A metric over time: its points, the median of the last [window] days and
/// of the window before, and the change between them.
class MetricTrend {
  const MetricTrend(this.metric, this.points, this.recent, this.before);

  final Metric metric;
  final List<(DateTime, double)> points;
  final double? recent;
  final double? before;

  /// Change from before to recent, as a share (0.05 is 5 %); null without both.
  double? get change => recent == null || before == null || before == 0 ? null : (recent! - before!) / before!.abs();

  /// 1 better, -1 worse, 0 about the same (within 3 %), null unknown.
  int? get verdict {
    final c = change;
    if (c == null) return null;
    if (c.abs() < 0.03) return 0;
    return (c > 0) == higherIsBetter(metric) ? 1 : -1;
  }
}

/// Time in easy (zones 0–2), middle (3) and hard (4–5) heart rate, as shares.
typedef IntensityMix = ({double easy, double middle, double hard, double minutes});

/// Sessions per goal in the last four weeks, and how many make a good dose.
typedef GoalDose = ({TrainingGoal goal, int sessions, int target});

/// A best of the last weeks: which, how much, when.
enum RecordKind { fastestKm, longestRun, biggestClimb, longestSession }

typedef TrainingRecord = ({RecordKind kind, double value, DateTime at});

class TrainingAnalysis {
  const TrainingAnalysis({
    required this.trends,
    required this.mix,
    required this.goals,
    this.records = const [],
    this.sports = const {},
  });

  final Map<Metric, MetricTrend> trends;
  final IntensityMix? mix;
  final List<GoalDose> goals;
  final List<TrainingRecord> records;

  /// Sessions per sport in the last four weeks, most first.
  final Map<Sport, int> sports;

  /// The changes that tell most: the biggest of those with a verdict.
  List<MetricTrend> get highlights {
    final l = [
      for (final t in trends.values)
        if (t.verdict != null && t.verdict != 0) t,
    ]..sort((a, b) => b.change!.abs().compareTo(a.change!.abs()));
    return l.take(3).toList();
  }
}

/// The median speed (m/s) while the heart was in zone 2 (between [lo] and
/// [hi] bpm), from a course with both; null with less than five minutes.
double? zone2Speed(WorkoutSeries s, int lo, int hi) {
  final hr = s.hr;
  final speed = s.speedCourse;
  if (hr.length < 10 || speed.length < 10) return null;
  final picked = <double>[];
  var j = 0;
  var seconds = 0.0;
  for (var i = 0; i < speed.length; i++) {
    final p = speed[i];
    while (j + 1 < hr.length && hr[j + 1].t <= p.t) {
      j++;
    }
    if ((hr[j].t - p.t).abs() > 15) continue;
    if (hr[j].v >= lo && hr[j].v <= hi && p.v > 1.2 && p.v < 7) {
      picked.add(p.v);
      if (i + 1 < speed.length) seconds += math.min(speed[i + 1].t - p.t, 30);
    }
  }
  return seconds < 300 ? null : _median(picked);
}

const window = 42;

double? _median(Iterable<double> v) {
  final l = v.toList()..sort();
  if (l.isEmpty) return null;
  final m = l.length ~/ 2;
  return l.length.isOdd ? l[m] : (l[m - 1] + l[m]) / 2;
}

MetricTrend _trend(Metric m, List<(DateTime, double)> points, DateTime today, {int minEach = 2}) {
  points.sort((a, b) => a.$1.compareTo(b.$1));
  final recentFrom = today.addDays(-window);
  final beforeFrom = today.addDays(-2 * window);
  final recent = [
    for (final (t, v) in points)
      if (!t.isBefore(recentFrom)) v,
  ];
  final before = [
    for (final (t, v) in points)
      if (!t.isBefore(beforeFrom) && t.isBefore(recentFrom)) v,
  ];
  return MetricTrend(
    m,
    points,
    recent.length >= minEach ? _median(recent) : null,
    before.length >= minEach ? _median(before) : null,
  );
}

/// Sessions per goal that make a good dose in four weeks.
int goalTarget(TrainingGoal g) => switch (g) {
  TrainingGoal.endurance => 6,
  TrainingGoal.speed => 4,
  TrainingGoal.uphill => 4,
  TrainingGoal.trail => 2,
  TrainingGoal.strength => 6,
  TrainingGoal.climbing => 6,
  TrainingGoal.mobility => 6,
  TrainingGoal.health => 8,
};

TrainingAnalysis analyzeTraining({
  required List<Workout> workouts,
  required WorkoutSeries? Function(String id) series,
  required DateTime today,
  required int maxHr,
  int restHr = 0,
  List<TrainingGoal> goals = const [],
  List<(DateTime, double)> vo2max = const [],
  double Function(Workout w)? load,
}) {
  today = today.atMidnight;
  final from = today.addDays(-2 * window);
  final ws = [
    for (final w in workouts)
      if (!w.start.isBefore(from) && w.start.isBefore(today.addDays(1))) w,
  ];
  final onFoot = {Sport.running, Sport.hiking, Sport.walking};

  // Aerobic efficiency: metres per heartbeat on runs, each metre climbed
  // counted as eight on the flat, so a hilly run does not look worse.
  final efficiency = <(DateTime, double)>[];
  // The pace with the heart in zone 2: the plainest sign of endurance.
  final z2Pace = <(DateTime, double)>[];
  final lo = zoneBpm(0.6, maxHr, restHr: restHr).round();
  final hi = zoneBpm(0.7, maxHr, restHr: restHr).round();
  final bestPace = <(DateTime, double)>[];
  final climbRate = <(DateTime, double)>[];
  final longest = <(DateTime, double)>[];
  for (final w in ws) {
    final minutes = w.duration.inSeconds / 60;
    final m = w.meters ?? 0;
    if (w.sport == Sport.running && minutes >= 20 && m >= 2000 && (w.avgHr ?? 0) > 60) {
      efficiency.add((w.start, (m + 8 * (w.elevation ?? 0)) / (w.avgHr! * minutes)));
    }
    if (w.sport == Sport.running) {
      if (series(w.id) case final s? when s.hr.isNotEmpty) {
        if (zone2Speed(s, lo, hi) case final v?) z2Pace.add((w.start, 1000 / v / 60));
      }
    }
    if (w.sport == Sport.running && m >= 1500) {
      if (series(w.id)?.bestPace case final p? when p > 2 && p < 15) bestPace.add((w.start, p));
    }
    if (onFoot.contains(w.sport) && (w.elevation ?? 0) >= 150 && minutes >= 20) {
      climbRate.add((w.start, w.elevation! / (minutes / 60)));
    }
    if (minutes >= 10) longest.add((w.start, minutes));
  }

  // Weekly minutes, one point per week.
  final weekly = <(DateTime, double)>[];
  for (var i = 0; i < 2 * window ~/ 7; i++) {
    final end = today.addDays(-7 * i + 1);
    final start = end.addDays(-7);
    final sum = [
      for (final w in ws)
        if (!w.start.isBefore(start) && w.start.isBefore(end)) w.duration.inMinutes,
    ].fold(0, (a, b) => a + b);
    weekly.add((start, sum.toDouble()));
  }

  // The longest session of each week, so many short ones do not hide it.
  final longestWeekly = <(DateTime, double)>[];
  for (var i = 0; i < 2 * window ~/ 7; i++) {
    final end = today.addDays(-7 * i + 1);
    final start = end.addDays(-7);
    final week = [
      for (final (t, v) in longest)
        if (!t.isBefore(start) && t.isBefore(end)) v,
    ];
    if (week.isNotEmpty) longestWeekly.add((start, week.reduce(math.max)));
  }

  final heart = HeartDays.all();
  final resting = <(DateTime, double)>[];
  final hrv = <(DateTime, double)>[];
  for (var i = 0; i < 2 * window; i++) {
    final d = today.addDays(-i);
    final h = heart[d.dayKey];
    if (h?.resting case final r? when r > 30 && r < 110) resting.add((d, r.toDouble()));
    if (h?.hrv case final v? when v > 5 && v < 250) hrv.add((d, v));
  }

  // Training load per week, as the plan counts it.
  final weeklyLoad = <(DateTime, double)>[];
  if (load != null) {
    for (var i = 0; i < 2 * window ~/ 7; i++) {
      final end = today.addDays(-7 * i + 1);
      final start = end.addDays(-7);
      weeklyLoad.add((
        start,
        [
          for (final w in ws)
            if (!w.start.isBefore(start) && w.start.isBefore(end)) load(w),
        ].fold(0.0, (a, b) => a + b),
      ));
    }
  }

  final trends = {
    Metric.efficiency: _trend(Metric.efficiency, efficiency, today),
    Metric.z2Pace: _trend(Metric.z2Pace, z2Pace, today, minEach: 1),
    Metric.weeklyLoad: _trend(Metric.weeklyLoad, weeklyLoad, today, minEach: 3),
    Metric.bestPace: _trend(Metric.bestPace, bestPace, today),
    Metric.climbRate: _trend(Metric.climbRate, climbRate, today),
    Metric.weeklyMinutes: _trend(Metric.weeklyMinutes, weekly, today, minEach: 3),
    Metric.longest: _trend(Metric.longest, longestWeekly, today),
    Metric.restingHr: _trend(Metric.restingHr, resting, today, minEach: 5),
    Metric.hrv: _trend(Metric.hrv, hrv, today, minEach: 5),
    Metric.vo2max: _trend(Metric.vo2max, [...vo2max], today, minEach: 1),
  };

  // The intensity mix of the last four weeks, from the heart rate courses.
  final zones = List<double>.filled(6, 0);
  for (final w in ws) {
    if (w.start.isBefore(today.addDays(-28))) continue;
    final s = series(w.id);
    if (s == null || s.hr.length < 10) continue;
    final z = s.zones(maxHr, restHr: restHr);
    for (var i = 0; i < 6; i++) {
      zones[i] += z[i];
    }
  }
  final total = zones.fold(0.0, (a, b) => a + b);
  final mix = total < 30 * 60
      ? null
      : (
          easy: (zones[0] + zones[1] + zones[2]) / total,
          middle: zones[3] / total,
          hard: (zones[4] + zones[5]) / total,
          minutes: total / 60,
        );

  final dose = [
    for (final g in goals)
      (
        goal: g,
        sessions: [
          for (final w in ws)
            if (!w.start.isBefore(today.addDays(-28)) && goalsServed(w, maxHr: maxHr).contains(g)) w,
        ].length,
        target: goalTarget(g),
      ),
  ];
  // The bests of the last twelve weeks.
  TrainingRecord? best(RecordKind kind, Iterable<(DateTime, double)> points, {bool lowest = false}) {
    (DateTime, double)? top;
    for (final p in points) {
      if (top == null || (lowest ? p.$2 < top.$2 : p.$2 > top.$2)) top = p;
    }
    return top == null ? null : (kind: kind, value: top.$2, at: top.$1);
  }

  final records = [
    ?best(RecordKind.fastestKm, bestPace, lowest: true),
    ?best(RecordKind.longestRun, [
      for (final w in ws)
        if (w.sport == Sport.running && (w.meters ?? 0) > 0) (w.start, w.meters! / 1000),
    ]),
    ?best(RecordKind.biggestClimb, [
      for (final w in ws)
        if ((w.elevation ?? 0) > 0) (w.start, w.elevation!),
    ]),
    ?best(RecordKind.longestSession, longest),
  ];
  final sports = <Sport, int>{};
  for (final w in ws) {
    if (!w.start.isBefore(today.addDays(-28))) sports[w.sport] = (sports[w.sport] ?? 0) + 1;
  }
  final sorted = Map.fromEntries(sports.entries.toList()..sort((a, b) => b.value - a.value));
  return TrainingAnalysis(trends: trends, mix: mix, goals: dose, records: records, sports: sorted);
}

/// The metrics that tell how a goal is going, most telling first.
List<Metric> metricsFor(TrainingGoal g) => switch (g) {
  TrainingGoal.endurance => const [Metric.z2Pace, Metric.efficiency, Metric.longest, Metric.restingHr],
  TrainingGoal.speed => const [Metric.bestPace, Metric.vo2max],
  TrainingGoal.uphill => const [Metric.climbRate],
  TrainingGoal.trail => const [Metric.longest, Metric.climbRate, Metric.z2Pace],
  TrainingGoal.strength || TrainingGoal.climbing || TrainingGoal.mobility => const [Metric.weeklyMinutes],
  TrainingGoal.health => const [Metric.restingHr, Metric.hrv, Metric.weeklyMinutes],
};
