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

enum Metric { efficiency, bestPace, climbRate, weeklyMinutes, longest, restingHr, hrv, vo2max }

/// Whether more of a metric is better.
bool higherIsBetter(Metric m) => switch (m) {
  Metric.bestPace || Metric.restingHr => false,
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

class TrainingAnalysis {
  const TrainingAnalysis({required this.trends, required this.mix, required this.goals});

  final Map<Metric, MetricTrend> trends;
  final IntensityMix? mix;
  final List<GoalDose> goals;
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
}) {
  today = today.atMidnight;
  final from = today.addDays(-2 * window);
  final ws = [
    for (final w in workouts)
      if (!w.start.isBefore(from) && w.start.isBefore(today.addDays(1))) w,
  ];
  final onFoot = {Sport.running, Sport.hiking, Sport.walking};

  // Aerobic efficiency: metres per heartbeat on steady runs.
  final efficiency = <(DateTime, double)>[];
  final bestPace = <(DateTime, double)>[];
  final climbRate = <(DateTime, double)>[];
  final longest = <(DateTime, double)>[];
  for (final w in ws) {
    final minutes = w.duration.inSeconds / 60;
    final m = w.meters ?? 0;
    if (w.sport == Sport.running && minutes >= 20 && m >= 2000 && (w.avgHr ?? 0) > 60) {
      efficiency.add((w.start, m / (w.avgHr! * minutes)));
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

  final trends = {
    Metric.efficiency: _trend(Metric.efficiency, efficiency, today),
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
  return TrainingAnalysis(trends: trends, mix: mix, goals: dose);
}

/// The metrics that tell how a goal is going, most telling first.
List<Metric> metricsFor(TrainingGoal g) => switch (g) {
  TrainingGoal.endurance => const [Metric.efficiency, Metric.longest, Metric.restingHr],
  TrainingGoal.speed => const [Metric.bestPace, Metric.vo2max],
  TrainingGoal.uphill => const [Metric.climbRate],
  TrainingGoal.trail => const [Metric.longest, Metric.climbRate],
  TrainingGoal.strength => const [Metric.weeklyMinutes],
  TrainingGoal.health => const [Metric.restingHr, Metric.hrv, Metric.weeklyMinutes],
};
