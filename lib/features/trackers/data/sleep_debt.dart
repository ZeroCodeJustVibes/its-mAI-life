// its mAI life: sleep debt as unstrap counts it (github.com/sayed0am/unstrap,
// MIT, docs/algorithms/calculations.md §9): over the last 14 nights, oldest
// first, naps counted and missing nights skipped. A short night adds its
// shortfall, old debt halves over 7 nights, and a long night pays back its
// extra sleep, at most 2 hours. Needs 7 of the 14 nights. On top: how much to
// sleep tonight and how many nights it takes to clear.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/readiness.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';

typedef SleepDebtView = ({
  /// Minutes owed.
  double minutes,

  /// Nights the debt counted from (7 to 14).
  int nights,

  /// Minutes to sleep tonight: the need plus a share of the debt.
  int tonight,

  /// Nights at [extra] minutes over the need until the debt is under an hour.
  int nightsToClear,

  /// Minutes over the need per night the plan counts with.
  int extra,
});

abstract final class SleepDebt {
  /// Up to an hour owed counts as none (unstrap's free band).
  static const free = Readiness.debtFree;

  /// The strap's naps of [day] outside the main sleep, minutes (a stretch of
  /// the night the strap also lists as a nap would count twice).
  static int napMinutes(DateTime day, {Map<String, SleepNight>? nights}) =>
      StrapSeriesStore.napsOn(day, nights: nights).fold(0, (a, n) => a + n.length.inMinutes);

  /// Asleep on [day] (the night ending that morning and the day's naps), or
  /// null without a night.
  static int? asleepOn(DateTime day, Map<String, SleepNight> nights) {
    final n = nights[day.dayKey];
    if (n == null) return null;
    return n.asleepMinutes + napMinutes(day, nights: nights);
  }

  /// The debt on the morning of [day] against [need] minutes, null with
  /// fewer than 7 of the last 14 nights.
  static SleepDebtView? on(DateTime day, int need, {Map<String, SleepNight>? nights}) {
    final all = nights ?? SleepNights.all();
    final last = [
      for (var i = Readiness.debtNights - 1; i >= 0; i--) asleepOn(day.addDays(-i), all),
    ];
    final counted = last.whereType<int>().length;
    if (counted < Readiness.debtMinNights || need <= 0) return null;
    final debt = Readiness.sleepDebt(last, need);
    final extra = extraFor(debt);
    return (
      minutes: debt,
      nights: counted,
      tonight: tonightFor(debt, need),
      nightsToClear: nightsToClear(debt, need, extra: extra),
      extra: extra,
    );
  }

  /// Extra minutes a night worth planning: 30 for a small debt, up to 90
  /// (more is hard to sleep, and a long night pays back at most 2 h anyway).
  static int extraFor(double debt) => debt <= free ? 0 : (debt / 4 / 15).round().clamp(2, 6) * 15;

  /// Tonight: the need plus [extraFor] the debt, in quarter hours.
  static int tonightFor(double debt, int need) => need + extraFor(debt);

  /// Nights of sleeping [extra] minutes over [need] until the debt is under
  /// an hour, counted with the same decay and payback; at most 30.
  static int nightsToClear(double debt, int need, {required int extra}) {
    var d = debt;
    var n = 0;
    while (d > free && n < 30) {
      final surplus = extra.toDouble();
      d = math.max(0, d * Readiness.debtDecay - math.min(surplus, Readiness.debtMaxCredit));
      n++;
    }
    return n;
  }

  /// Each day's debt from [first] over [days] days, for the chart.
  static List<double?> course(DateTime first, int days, int need) {
    final all = SleepNights.all();
    return [for (var i = 0; i < days; i++) on(first.addDays(i), need, nights: all)?.minutes];
  }
}
