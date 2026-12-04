// its mAI life: rolling averages and correlations of check-ins against
// sleep, water, workouts and the user's evening warning-sign habits.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/checkin/data/checkin.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/special/data/workout.dart';

/// Correlations are shown from this many paired days.
const minCorrelationDays = 7;

enum CheckinFactorKind { sleep, water, workout, trigger, kss }

class CheckinFactor {
  const CheckinFactor({
    required this.kind,
    required this.lapses,
    required this.median,
    this.name = '',
  });

  final CheckinFactorKind kind;

  /// The trigger habit's name.
  final String name;

  /// Pairs of (factor, lapses) and (factor, median reaction) per day.
  final List<(double, double)> lapses;
  final List<(double, double)> median;

  int get days => lapses.length;
  double? get lapsesR => days < minCorrelationDays ? null : pearson(lapses);
  double? get medianR => days < minCorrelationDays ? null : pearson(median);
}

/// The 7-day rolling average of [value] for each of the last [days] days
/// up to [today] (null where the week has no value).
List<double?> rollingAverage(
  List<Checkin> checkins,
  num? Function(Checkin) value, {
  required DateTime today,
  int days = 60,
}) {
  final byDay = <int, double>{
    for (final c in checkins)
      if (value(c) case final v?) parseDayKey(c.date).epochDay: v.toDouble(),
  };
  final end = today.epochDay;
  return [
    for (var e = end - days + 1; e <= end; e++)
      () {
        var sum = 0.0;
        var n = 0;
        for (var k = e - 6; k <= e; k++) {
          if (byDay[k] case final v?) {
            sum += v;
            n++;
          }
        }
        return n == 0 ? null : sum / n;
      }(),
  ];
}

List<CheckinFactor> checkinFactors({
  required List<Checkin> checkins,
  required Iterable<Habit> habits,
  required Iterable<Workout> workouts,
  required Set<String> triggerHabits,
}) {
  final days = [
    for (final c in checkins)
      if (c.pvtMedianMs != null && c.pvtLapses != null) c,
  ];
  Habit? special(String key) {
    for (final h in habits) {
      if (h.special == key && !h.isArchived) return h;
    }
    return null;
  }

  Habit? water;
  for (final h in habits) {
    if (h.quantKind == QuantKind.water && !h.isArchived) water = h;
  }
  final drank = water;
  final sleep = special('sleep');
  final minutesByDay = <int, double>{};
  for (final w in workouts) {
    final e = w.start.atMidnight.epochDay;
    minutesByDay[e] = (minutesByDay[e] ?? 0) + w.duration.inMinutes;
  }

  CheckinFactor factor(
    CheckinFactorKind kind,
    double? Function(DateTime day) x, {
    String name = '',
  }) {
    final lapses = <(double, double)>[];
    final median = <(double, double)>[];
    for (final c in days) {
      final v = x(parseDayKey(c.date));
      if (v == null) continue;
      lapses.add((v, c.pvtLapses!.toDouble()));
      median.add((v, c.pvtMedianMs!.toDouble()));
    }
    return CheckinFactor(
      kind: kind,
      name: name,
      lapses: lapses,
      median: median,
    );
  }

  final byDate = {for (final c in days) c.date: c};
  return [
    if (sleep != null)
      factor(
        CheckinFactorKind.sleep,
        (d) => sleep.completions[d.dayKey]?.count,
      ),
    factor(
      CheckinFactorKind.kss,
      (d) => byDate[d.dayKey]?.kss?.toDouble(),
    ),
    if (drank != null)
      factor(CheckinFactorKind.water, (d) {
        final day = d.addDays(-1);
        if (day.isBefore(drank.startedAt)) return null;
        return drank.amountOn(day) ?? 0;
      }),
    if (workouts.isNotEmpty)
      factor(
        CheckinFactorKind.workout,
        (d) => minutesByDay[d.addDays(-1).epochDay] ?? 0,
      ),
    for (final h in habits)
      if (triggerHabits.contains(h.id))
        factor(
          CheckinFactorKind.trigger,
          name: h.name,
          (d) => (h.completions[d.addDays(-1).dayKey]?.count ?? 0) > 0
              ? 1
              : 0,
        ),
  ];
}
