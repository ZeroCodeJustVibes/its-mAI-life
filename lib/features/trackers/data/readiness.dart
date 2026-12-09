// its mAI life: morning readiness the way unstrap scores it
// (github.com/sayed0am/unstrap, MIT, docs/algorithms/recovery.md): each
// part against your own baseline (median and MAD of up to 60 earlier valid
// nights), changes under half a scale unit counted as noise, a logistic
// curve from deviation to points, the week's HRV weighted over one night,
// sleep debt over 14 nights, and one collapsed body signal capping the rest.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// How far the baseline has come: scored from 7 valid nights, settled from
/// 14, calibrated from 28.
enum ReadinessPhase { learning, scored, calibrated }

class Readiness {
  const Readiness({
    required this.score,
    required this.phase,
    required this.validNights,
    this.hrv,
    this.resting,
    this.sleep,
    this.sleepBalance,
    this.sleepDebtMinutes,
    this.hrvWeek,
    this.capped = false,
  });

  final int score;
  final ReadinessPhase phase;
  final int validNights;

  /// Each part's points, 0 to 100; null without data.
  final double? hrv;
  final double? resting;
  final double? sleep;
  final double? sleepBalance;

  /// Decayed sleep debt over the last 14 nights.
  final double? sleepDebtMinutes;

  /// Mean ln HRV of the last 7 nights, when there were 3 or more.
  final double? hrvWeek;

  /// A collapsed HRV or resting heart rate held the score down.
  final bool capped;

  static const scoredNights = 7;
  static const settledNights = 14;
  static const calibratedNights = 28;
  static const baselineNights = 60;
  static const minSleepMinutes = 180;
  static const madScale = 1.4826;
  static const swc = 0.5;
  static const hrvLnFloor = 0.05;
  static const restingFloor = 2.0;
  static const hrvNightWeight = 0.4;
  static const hrvWeekWeight = 0.6;
  static const hrvWeekMinNights = 3;
  static const redFlag = 40;
  static const redFlagHeadroom = 30;
  static const debtNights = 14;
  static const debtMinNights = 7;
  static const debtFree = 60.0;
  static const debtZero = 360.0;
  static const debtMaxCredit = 120.0;
  static final debtDecay = math.pow(0.5, 1 / 7).toDouble();

  /// Weights of the parts that have data, renormalised (unstrap's 0.30,
  /// 0.22, 0.16 and 0.12).
  static const weights = (hrv: 0.30, resting: 0.22, sleep: 0.16, balance: 0.12);

  /// Points from a deviation in baseline units: 0 → 80, +1 → 93, −1 → 55,
  /// −2 → 27.
  static double scoreFromZ(double z) => 100 / (1 + math.exp(-(1.386 + 1.19 * z)));

  /// Changes under the smallest worthwhile change are noise.
  static double deadZone(double z) => z.sign * math.max(0, z.abs() - swc);

  static double median(List<double> v) {
    final s = [...v]..sort();
    final n = s.length;
    return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
  }

  /// Centre and scale: the median, and 1.4826·MAD but at least [floor].
  static ({double centre, double scale}) baseline(List<double> v, double floor) {
    final c = median(v);
    final mad = median([for (final x in v) (x - c).abs()]);
    return (centre: c, scale: math.max(madScale * mad, floor));
  }

  /// Sleep debt after the nights, oldest first, each the minutes asleep
  /// (null for a night without data) against [need].
  static double sleepDebt(List<int?> nights, int need) {
    var debt = 0.0;
    for (final asleep in nights) {
      if (asleep == null) continue;
      final d = need - asleep;
      debt = d >= 0 ? debt * debtDecay + d : math.max(0, debt * debtDecay - math.min(-d.toDouble(), debtMaxCredit));
    }
    return debt;
  }

  static double balanceScore(double debt) =>
      debt <= debtFree ? 100 : (100 * (1 - (debt - debtFree) / (debtZero - debtFree))).clamp(0, 100).toDouble();

  /// Sleep points from the night alone: 0.7 duration ((asleep/need)², capped)
  /// and 0.3 continuity (awake time past the first half hour costs).
  static double sleepScore(SleepNight n, int need) {
    final duration = 100 * math.pow(math.min(1, n.asleepMinutes / need), 2);
    final continuity = n.hasStages ? (100 - (n.awakeMinutes - 30) * (100 / 90)).clamp(0, 100).toDouble() : null;
    return continuity == null ? duration.toDouble() : 0.7 * duration + 0.3 * continuity;
  }

  /// Readiness for the morning of [day], or null while fewer than 7 earlier
  /// nights are valid (asleep 3 h or more, with HRV and resting heart rate),
  /// or without HRV or resting heart rate this morning.
  static Readiness? on(
    DateTime day, {
    required Map<String, SleepNight> nights,
    required Map<String, HeartDay> heart,
    int needMinutes = 480,
  }) {
    bool valid(String k) {
      final n = nights[k];
      final h = heart[k];
      return n != null && n.asleepMinutes >= minSleepMinutes && h?.hrv != null && h!.hrv! > 0 && h.resting != null;
    }

    final prior = <String>[];
    for (var i = 1; i <= 365 && prior.length < baselineNights; i++) {
      final k = day.addDays(-i).dayKey;
      if (valid(k)) prior.add(k);
    }
    if (prior.length < scoredNights) return null;
    final today = heart[day.dayKey];
    final night = nights[day.dayKey];
    final hrvNow = today?.hrv;
    final restingNow = today?.resting;
    if ((hrvNow == null || hrvNow <= 0) && restingNow == null) return null;

    final lnHrv = [for (final k in prior) math.log(heart[k]!.hrv!)];
    final hrvBase = baseline(lnHrv, hrvLnFloor);
    final restBase = baseline([for (final k in prior) heart[k]!.resting!.toDouble()], restingFloor);

    // HRV: tonight and the week's mean, the week weighted more.
    final week = [
      for (var i = 0; i < 7; i++)
        if (heart[day.addDays(-i).dayKey]?.hrv case final v? when v > 0) math.log(v),
    ];
    final hrvWeek = week.length >= hrvWeekMinNights ? week.reduce((a, b) => a + b) / week.length : null;
    double? hrv;
    if (hrvNow != null && hrvNow > 0) {
      final zNight = (math.log(hrvNow) - hrvBase.centre) / hrvBase.scale;
      final z = hrvWeek == null
          ? zNight
          : hrvNightWeight * zNight + hrvWeekWeight * (hrvWeek - hrvBase.centre) / hrvBase.scale;
      hrv = scoreFromZ(deadZone(z));
    }
    final resting = restingNow == null ? null : scoreFromZ(deadZone(-(restingNow - restBase.centre) / restBase.scale));
    final sleep = night == null ? null : sleepScore(night, needMinutes);

    final last = [for (var i = debtNights - 1; i >= 0; i--) nights[day.addDays(-i).dayKey]?.asleepMinutes];
    final counted = last.whereType<int>().length;
    final debt = counted >= debtMinNights ? sleepDebt(last, needMinutes) : null;
    final balance = debt == null ? null : balanceScore(debt);

    final parts = [
      if (hrv != null) (hrv, weights.hrv),
      if (resting != null) (resting, weights.resting),
      if (sleep != null) (sleep, weights.sleep),
      if (balance != null) (balance, weights.balance),
    ];
    final w = parts.fold(0.0, (a, p) => a + p.$2);
    var score = parts.fold(0.0, (a, p) => a + p.$1 * p.$2) / w;
    // One collapsed body signal is not averaged away by a good night.
    var capped = false;
    for (final p in [hrv, resting]) {
      if (p != null && p < redFlag && score > p + redFlagHeadroom) {
        score = p + redFlagHeadroom;
        capped = true;
      }
    }
    final n = prior.length;
    return Readiness(
      score: score.round().clamp(0, 100),
      phase: n >= calibratedNights
          ? ReadinessPhase.calibrated
          : n >= settledNights
          ? ReadinessPhase.scored
          : ReadinessPhase.learning,
      validNights: n,
      hrv: hrv,
      resting: resting,
      sleep: sleep,
      sleepBalance: balance,
      sleepDebtMinutes: debt,
      hrvWeek: hrvWeek,
      capped: capped,
    );
  }
}
