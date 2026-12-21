// its mAI life: what to train today and this week, from the weekly goal,
// the recovery score and the training load of the last weeks.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/body_models.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/trackers/data/recovery.dart';

enum Intensity { rest, easy, moderate, hard, done }

enum PlanReason {
  doneToday,
  recoveryLow,
  recoveryHigh,
  hardYesterday,
  loadHigh,
  goalReached,
  behind,
  restedLong,
  spacing,
  steady,
  energyLow,
  illness,
}

/// Acute (7 days) against chronic (28 days) training load. [building]
/// while there are fewer than 14 days since the start day to compare to.
enum LoadStatus { none, building, low, optimal, high, veryHigh }

class Suggestion {
  const Suggestion({
    required this.intensity,
    required this.sport,
    this.minutes = (0, 0),
    this.zone = 0,
    this.reasons = const [],
    this.session,
  });

  /// The session for the training goals, when goals are set.
  final Session? session;

  final Intensity intensity;
  final Sport sport;

  /// From and to.
  final (int, int) minutes;

  /// Heart rate zone 1–5 to stay in, 0 for none.
  final int zone;
  final List<PlanReason> reasons;
}

class PlanDay {
  const PlanDay({required this.day, this.done = const [], this.planned});

  final DateTime day;
  final List<Workout> done;

  /// What is planned for a day without a workout yet.
  final Intensity? planned;
}

class TrainingLoad {
  const TrainingLoad({
    required this.acute,
    required this.chronic,
    required this.daily,
    this.days = 28,
    this.today = 0,
    this.fitness,
  });

  /// Today's load so far.
  final double today;

  /// Fitness, fatigue and form over up to 90 days (unstrap's 42/7-day model).
  final FitnessFatigue? fitness;

  /// Today's strain, 0–21.
  double get strain => BodyModels.strain(today);

  /// Days a ratio needs: a week to compare plus the week compared.
  static const baselineDays = 14;

  /// Load of the last 7 days.
  final double acute;

  /// Mean weekly load of the last 28 days, or of the days since the start
  /// day when that is more recent.
  final double chronic;

  /// Load per day of the last 28 days, oldest first; null before the start
  /// day.
  final List<double?> daily;

  /// Days of the last 28 since the start day, 1–28.
  final int days;

  /// Days until the ratio can be computed; 0 once it can.
  int get daysToBaseline => math.max(0, baselineDays - days);

  /// Null until there are two weeks since the start day and workouts
  /// before the last 7 days to compare to.
  double? get ratio {
    if (daysToBaseline > 0) return null;
    final before = daily.take(daily.length - 7).fold(0.0, (a, b) => a + (b ?? 0));
    return chronic <= 0 || before <= 0 ? null : acute / chronic;
  }

  LoadStatus get status {
    final r = ratio;
    if (r == null) {
      if (acute <= 0) return LoadStatus.none;
      return daysToBaseline > 0 ? LoadStatus.building : LoadStatus.optimal;
    }
    return r < 0.8
        ? LoadStatus.low
        : r <= 1.3
        ? LoadStatus.optimal
        : r <= 1.5
        ? LoadStatus.high
        : LoadStatus.veryHigh;
  }
}

class WorkoutPlan {
  const WorkoutPlan({
    required this.today,
    required this.week,
    required this.load,
    required this.weekDone,
    required this.goal,
  });

  final Suggestion today;
  final List<PlanDay> week;
  final TrainingLoad load;
  final int weekDone;
  final int goal;

  static const hardLoad = 140.0;

  /// Builds the plan for [today]. [loads] holds the training load of each
  /// workout by id; [cutoff] moves late-night workouts to the day before.
  /// The load counts from [since] on (a fresh start), else from the day of
  /// the first workout.
  static WorkoutPlan of({
    required DateTime today,
    required List<Workout> workouts,
    required Map<String, double> loads,
    required int goal,
    RecoveryLevel? recovery,
    int cutoffHour = 0,
    DateTime? since,
    List<TrainingGoal> goals = const [],
    double? energy,
    int maxHr = 190,
    bool illness = false,
  }) {
    today = today.atMidnight;
    DateTime dayOf(Workout w) => w.start.subtract(Duration(hours: cutoffHour)).atMidnight;
    double loadOn(DateTime d) => [
      for (final w in workouts)
        if (dayOf(w) == d) loads[w.id] ?? 0,
    ].fold(0.0, (a, b) => a + b);

    final start = since?.atMidnight ?? loadStart(workouts, cutoffHour);
    final days = start == null ? 28 : (today.difference(start).inHours / 24).round().clamp(0, 27) + 1;
    final all = [for (var i = 27; i >= 0; i--) loadOn(today.addDays(-i))];
    final daily = [
      for (var i = 0; i < 28; i++) i >= 28 - days ? all[i] : null,
    ];
    final counted = [for (final v in daily) ?v];
    final acute = counted.reversed.take(7).fold(0.0, (a, b) => a + b);
    // The weekly mean of the days there are, at least a week.
    final chronic = counted.fold(0.0, (a, b) => a + b) / math.max(7, days) * 7;
    final longStart = start == null ? 90 : (today.difference(start).inHours / 24).round().clamp(0, 89) + 1;
    final load = TrainingLoad(
      acute: acute,
      chronic: chronic,
      daily: daily,
      days: days,
      today: loadOn(today),
      fitness: BodyModels.fitnessFatigue([for (var i = longStart - 1; i >= 0; i--) loadOn(today.addDays(-i))]),
    );

    final weekStart = today.addDays(-((today.weekday - Habit.weekStart) % 7));
    final weekDays = [for (var i = 0; i < 7; i++) weekStart.addDays(i)];
    List<Workout> on(DateTime d) => [
      for (final w in workouts)
        if (dayOf(w) == d) w,
    ];
    final weekDone = weekDays.where((d) => on(d).isNotEmpty).length;
    final remaining = math.max(0, goal - weekDone);
    final daysLeft = weekDays.where((d) => !d.isBefore(today)).length;
    final yesterday = loadOn(today.addDays(-1));
    final trainedYesterday = on(today.addDays(-1)).isNotEmpty;
    var sinceHard = 99;
    var sinceAny = 99;
    for (var i = 1; i <= 27; i++) {
      final l = all[27 - i];
      if (l >= hardLoad && sinceHard == 99) sinceHard = i;
      if (on(today.addDays(-i)).isNotEmpty && sinceAny == 99) sinceAny = i;
    }
    final hardThisWeek = weekDays.any(
      (d) => d.isBefore(today) && loadOn(d) >= hardLoad,
    );

    // The sport done most in the last 30 days, and how long it usually takes.
    final recent = [
      for (final w in workouts)
        if (!dayOf(w).isBefore(today.addDays(-30))) w,
    ];
    final counts = <Sport, int>{};
    for (final w in recent) {
      counts[w.sport] = (counts[w.sport] ?? 0) + 1;
    }
    final favourite = counts.isEmpty
        ? Sport.running
        : (counts.entries.toList()..sort((a, b) => b.value - a.value)).first.key;
    final durations = [
      for (final w in recent)
        if (w.sport == favourite) w.duration.inMinutes,
    ]..sort();
    final usual = durations.isEmpty ? 45 : durations[durations.length ~/ 2].clamp(20, 120);

    (int, int) range(double f) {
      final m = usual * f;
      return ((m * 0.85 / 5).round() * 5, (m * 1.15 / 5).round() * 5);
    }

    Suggestion pick(Intensity i, List<PlanReason> why) => switch (i) {
      Intensity.rest || Intensity.done => Suggestion(
        intensity: i,
        sport: Sport.yoga,
        minutes: (10, 20),
        reasons: why,
      ),
      Intensity.easy => Suggestion(
        intensity: i,
        sport: favourite,
        minutes: range(0.7),
        zone: 2,
        reasons: why,
      ),
      Intensity.moderate => Suggestion(
        intensity: i,
        sport: favourite,
        minutes: range(1),
        zone: 3,
        reasons: why,
      ),
      Intensity.hard => Suggestion(
        intensity: i,
        sport: favourite,
        minutes: range(0.8),
        zone: 4,
        reasons: why,
      ),
    };

    final status = load.status;
    final behind = remaining > 0 && remaining >= daysLeft;
    Suggestion suggestion;
    if (on(today).isNotEmpty) {
      suggestion = pick(Intensity.done, [PlanReason.doneToday]);
    } else if (illness) {
      // Training on a coming infection makes it worse: rest first.
      suggestion = pick(Intensity.rest, [PlanReason.illness]);
    } else if (recovery == RecoveryLevel.low) {
      suggestion = behind
          ? pick(Intensity.easy, [PlanReason.recoveryLow, PlanReason.behind])
          : pick(Intensity.rest, [PlanReason.recoveryLow]);
    } else if (status == LoadStatus.veryHigh) {
      suggestion = pick(
        behind ? Intensity.easy : Intensity.rest,
        [PlanReason.loadHigh],
      );
    } else if (yesterday >= hardLoad) {
      suggestion = pick(
        remaining == 0 ? Intensity.rest : Intensity.easy,
        [PlanReason.hardYesterday],
      );
    } else if (remaining == 0) {
      suggestion = pick(Intensity.easy, [PlanReason.goalReached]);
    } else if (recovery == RecoveryLevel.high && sinceHard >= 2 && status != LoadStatus.high) {
      suggestion = pick(Intensity.hard, [
        PlanReason.recoveryHigh,
        if (behind) PlanReason.behind,
      ]);
    } else if (behind) {
      suggestion = pick(Intensity.moderate, [PlanReason.behind]);
    } else if (trainedYesterday && remaining <= daysLeft - 2) {
      suggestion = pick(Intensity.rest, [PlanReason.spacing]);
    } else if (sinceAny >= 3) {
      suggestion = pick(Intensity.moderate, [PlanReason.restedLong]);
    } else {
      suggestion = pick(Intensity.moderate, [PlanReason.steady]);
    }

    // Today's energy can shorten the session or take the edge off it.
    if (suggestion.intensity case Intensity.easy || Intensity.moderate || Intensity.hard) {
      final e = energyAdjusted(suggestion.intensity, energy);
      if (e.lowered) {
        final base = pick(e.intensity, [...suggestion.reasons, PlanReason.energyLow]);
        suggestion = Suggestion(
          intensity: base.intensity,
          sport: base.sport,
          minutes: ((base.minutes.$1 * e.scale / 5).round() * 5, (base.minutes.$2 * e.scale / 5).round() * 5),
          zone: base.zone,
          reasons: base.reasons,
        );
      }
      // The session that serves the goal that got the least work lately.
      if (nextGoal(goals, workouts, today, maxHr: maxHr) case final goal?) {
        if (sessionFor(goal, suggestion.intensity, weekend: today.weekday >= 6, scale: e.scale) case final s?) {
          suggestion = Suggestion(
            intensity: suggestion.intensity,
            sport: s.sport,
            minutes: s.minutes,
            zone: suggestion.zone,
            reasons: suggestion.reasons,
            session: s,
          );
        }
      }
    }

    // The rest of the week: sessions still needed, spread out evenly,
    // easy and moderate in turn with one hard day if there was none yet.
    final trainsToday = switch (suggestion.intensity) {
      Intensity.easy || Intensity.moderate || Intensity.hard => true,
      _ => false,
    };
    final future = weekDays.where((d) => d.isAfter(today)).toList();
    final left = math.min(
      future.length,
      math.max(0, remaining - (trainsToday ? 1 : 0)),
    );
    final planned = <DateTime, Intensity>{};
    var hard = hardThisWeek || suggestion.intensity == Intensity.hard;
    for (var i = 0; i < left; i++) {
      final at = ((i + 0.5) * future.length / left - 0.5).round();
      final d = future[at.clamp(0, future.length - 1)];
      Intensity kind;
      if (!hard && i == left ~/ 2 && status != LoadStatus.veryHigh) {
        kind = Intensity.hard;
        hard = true;
      } else {
        kind = i.isEven ? Intensity.moderate : Intensity.easy;
      }
      planned[d] = kind;
    }
    final week = [
      for (final d in weekDays)
        PlanDay(
          day: d,
          done: on(d),
          planned: on(d).isNotEmpty
              ? null
              : d == today
              ? suggestion.intensity
              : d.isAfter(today)
              ? planned[d] ?? Intensity.rest
              : null,
        ),
    ];
    return WorkoutPlan(
      today: suggestion,
      week: week,
      load: load,
      weekDone: weekDone,
      goal: goal,
    );
  }
}

/// The day of the first workout, where the load starts without a start day.
DateTime? loadStart(List<Workout> workouts, [int cutoffHour = 0]) {
  DateTime? first;
  for (final w in workouts) {
    final d = w.start.subtract(Duration(hours: cutoffHour)).atMidnight;
    if (first == null || d.isBefore(first)) first = d;
  }
  return first;
}
