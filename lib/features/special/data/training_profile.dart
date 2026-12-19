// its mAI life: what the training puts its weight on, on six axes, against
// what the goals ask for, and what to do more of. Each workout's minutes of
// the last four weeks are shared out: an uphill run partly to Uphill by how
// fast it climbed, the rest to Endurance or Speed by how hard the heart
// worked; bouldering to Climbing with some Strength; yoga to Mobility.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_plan.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';

enum TrainAxis { endurance, speed, strength, climbing, uphill, mobility }

/// How a workout's time splits over the axes; the shares add up to 1.
Map<TrainAxis, double> axesOf(Workout w, {WorkoutSeries? series, int maxHr = 190, int restHr = 0}) {
  final minutes = w.duration.inSeconds / 60;
  // The share of the time that was hard: from the heart rate course, else
  // from the mean heart rate or how hard it felt.
  double hardShare() {
    if (series != null && series.hr.length >= 10) {
      final z = series.zones(maxHr, restHr: restHr);
      final total = z.fold(0.0, (a, b) => a + b);
      if (total > 0) return (z[4] + z[5]) / total;
    }
    if (w.avgHr case final hr? when hr >= zoneBpm(0.8, maxHr, restHr: restHr)) return 0.5;
    if ((w.effort ?? 0) >= 8) return 0.5;
    return 0.1;
  }

  // Climbing on foot: 8 m a minute (480 m an hour) counts fully as uphill.
  double uphill() => minutes <= 0 ? 0 : ((w.elevation ?? 0) / (minutes * 8)).clamp(0.0, 0.7);

  switch (w.sport) {
    case Sport.climbing:
      return {TrainAxis.climbing: 0.7, TrainAxis.strength: 0.3};
    case Sport.strength:
      return {TrainAxis.strength: 1};
    case Sport.hiit:
      return {TrainAxis.speed: 0.5, TrainAxis.strength: 0.5};
    case Sport.yoga:
      return {TrainAxis.mobility: 1};
    case Sport.teamSport || Sport.racket || Sport.martialArts || Sport.dancing:
      return {TrainAxis.speed: 0.3, TrainAxis.endurance: 0.4, TrainAxis.strength: 0.3};
    case Sport.running || Sport.walking || Sport.hiking:
      final up = uphill();
      final hard = hardShare() * (1 - up);
      return {TrainAxis.uphill: up, TrainAxis.speed: hard, TrainAxis.endurance: 1 - up - hard};
    case Sport.cycling || Sport.rowing || Sport.swimming || Sport.skiing:
      final hard = hardShare();
      return {TrainAxis.speed: hard, TrainAxis.endurance: 1 - hard};
    case Sport.other:
      return {TrainAxis.endurance: 1};
  }
}

/// What a goal asks of the axes.
Map<TrainAxis, double> goalAxes(TrainingGoal g) => switch (g) {
  TrainingGoal.endurance => {TrainAxis.endurance: 1},
  TrainingGoal.speed => {TrainAxis.speed: 1, TrainAxis.endurance: 0.6},
  TrainingGoal.uphill => {TrainAxis.uphill: 1, TrainAxis.strength: 0.3, TrainAxis.endurance: 0.3},
  TrainingGoal.trail => {TrainAxis.endurance: 0.8, TrainAxis.uphill: 0.7},
  TrainingGoal.strength => {TrainAxis.strength: 1, TrainAxis.mobility: 0.2},
  TrainingGoal.climbing => {TrainAxis.climbing: 1, TrainAxis.strength: 0.4, TrainAxis.mobility: 0.2},
  TrainingGoal.mobility => {TrainAxis.mobility: 1},
  TrainingGoal.health => {
    TrainAxis.endurance: 0.6,
    TrainAxis.strength: 0.4,
    TrainAxis.mobility: 0.3,
    TrainAxis.speed: 0.2,
  },
};

/// Shares that add up to 1 from weights.
Map<TrainAxis, double> _shares(Map<TrainAxis, double> weights) {
  final total = weights.values.fold(0.0, (a, b) => a + b);
  return {for (final a in TrainAxis.values) a: total <= 0 ? 0 : (weights[a] ?? 0) / total};
}

/// A thing to do more of: the axis short of what the goals ask, by how much,
/// and a session that adds to it.
typedef Recommendation = ({TrainAxis axis, double done, double wanted, TrainingGoal goal, Session session});

class TrainingProfile {
  const TrainingProfile({
    required this.done,
    required this.wanted,
    required this.minutes,
    required this.recommendations,
  });

  /// The share of the time on each axis, adding up to 1.
  final Map<TrainAxis, double> done;

  /// What the goals ask, as shares; empty without goals.
  final Map<TrainAxis, double> wanted;

  /// Minutes of the last four weeks.
  final double minutes;
  final List<Recommendation> recommendations;
}

TrainingProfile trainingProfile({
  required List<Workout> workouts,
  required DateTime today,
  required WorkoutSeries? Function(String id) series,
  List<TrainingGoal> goals = const [],
  int maxHr = 190,
  int restHr = 0,
  int days = 28,
}) {
  final since = today.atMidnight.addDays(-days);
  final weights = <TrainAxis, double>{};
  var minutes = 0.0;
  for (final w in workouts) {
    if (w.start.isBefore(since) || w.start.isAfter(today.addDays(1))) continue;
    final m = w.duration.inSeconds / 60;
    if (m <= 0) continue;
    minutes += m;
    axesOf(
      w,
      series: series(w.id),
      maxHr: maxHr,
      restHr: restHr,
    ).forEach((a, s) => weights[a] = (weights[a] ?? 0) + s * m);
  }
  final done = _shares(weights);

  // The goals: the first counts most.
  final asked = <TrainAxis, double>{};
  for (final (i, g) in goals.indexed) {
    final weight = 1 / (1 + i * 0.4);
    goalAxes(g).forEach((a, v) => asked[a] = (asked[a] ?? 0) + v * weight);
  }
  final wanted = asked.isEmpty ? const <TrainAxis, double>{} : _shares(asked);

  // Short of the goals by at least 8 points: do more of that, with the
  // session of the goal that asks most for it.
  final recs = <Recommendation>[];
  if (wanted.isNotEmpty) {
    final gaps = [
      for (final a in TrainAxis.values)
        if ((wanted[a] ?? 0) - (done[a] ?? 0) >= 0.08) a,
    ]..sort((x, y) => ((wanted[y]! - done[y]!) - (wanted[x]! - done[x]!)).sign.toInt());
    for (final a in gaps.take(3)) {
      final goal = goals.reduce((x, y) => (goalAxes(y)[a] ?? 0) > (goalAxes(x)[a] ?? 0) ? y : x);
      final intensity = switch (a) {
        TrainAxis.speed || TrainAxis.uphill => Intensity.hard,
        TrainAxis.mobility => Intensity.easy,
        _ => Intensity.moderate,
      };
      final session = sessionFor(goalFor(a), intensity);
      if (session != null) recs.add((axis: a, done: done[a] ?? 0, wanted: wanted[a]!, goal: goal, session: session));
    }
  }
  return TrainingProfile(done: done, wanted: wanted, minutes: minutes, recommendations: recs);
}

/// The goal whose sessions work [a].
TrainingGoal goalFor(TrainAxis a) => switch (a) {
  TrainAxis.endurance => TrainingGoal.endurance,
  TrainAxis.speed => TrainingGoal.speed,
  TrainAxis.strength => TrainingGoal.strength,
  TrainAxis.climbing => TrainingGoal.climbing,
  TrainAxis.uphill => TrainingGoal.uphill,
  TrainAxis.mobility => TrainingGoal.mobility,
};
