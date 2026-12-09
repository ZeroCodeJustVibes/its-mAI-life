// its mAI life: a morning recovery score from last night's sleep, the
// heart rate variability and the resting heart rate, each against your
// own baseline of the 30 days before; alcohol and hard training the day
// before lower it.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/readiness.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/services/health_sync.dart';

enum RecoveryLevel { high, normal, low }

class Recovery {
  const Recovery({
    required this.score,
    this.sleep,
    this.hrv,
    this.hrvBase,
    this.resting,
    this.restingBase,
    this.sleepScore,
    this.alcohol = 0,
    this.training = 0,
    this.readiness,
  });

  /// unstrap's baseline method, once 7 earlier nights are valid; the parts
  /// and the score then come from it.
  final Readiness? readiness;

  /// Training load of the day before, plus half of the day before that.
  final double training;

  /// Points a hard day before costs: nothing for an easy session, up to
  /// 15 after a very hard one.
  static int trainingCost(double load) => ((load - 70) / 10).clamp(0, 15).round();

  final int score;

  /// Each part from 0 to 1, null without data.
  final double? sleep;
  final double? hrv;
  final double? resting;

  final int? sleepScore;
  final double? hrvBase;
  final double? restingBase;

  /// Standard drinks the evening before.
  final double alcohol;

  RecoveryLevel get level => score >= 70
      ? RecoveryLevel.high
      : score >= 40
      ? RecoveryLevel.normal
      : RecoveryLevel.low;

  static const window = 30;
  static const minBaseline = 5;

  /// The score of [day], or null without last night's sleep or heart data.
  static Recovery? on(
    DateTime day, {
    required Map<String, SleepNight> nights,
    required Map<String, HeartDay> heart,
    required SleepGoals goals,
    List<Measurement> drinks = const [],
    Map<String, double> training = const {},
  }) {
    double clamp01(double v) => v.clamp(0.0, 1.0).toDouble();
    double? mean(Iterable<double> v) {
      final l = v.toList();
      return l.length < minBaseline
          ? null
          : l.reduce((a, b) => a + b) / l.length;
    }

    final before = [
      for (var i = 1; i <= window; i++) heart[day.addDays(-i).dayKey],
    ];
    final night = nights[day.dayKey];
    final today = heart[day.dayKey];
    final sleepScore = night == null
        ? null
        : SleepQuality.of(night, goals).score;
    final hrvBase = mean([for (final h in before) ?h?.hrv]);
    final restingBase = mean([
      for (final h in before)
        if (h?.resting case final r?) r.toDouble(),
    ]);
    final hrv = today?.hrv == null || hrvBase == null
        ? null
        : clamp01(0.5 + (today!.hrv! / hrvBase - 1) * 2.5);
    final resting = today?.resting == null || restingBase == null
        ? null
        : clamp01(0.5 - (today!.resting! / restingBase - 1) * 5);
    final readiness = Readiness.on(day, nights: nights, heart: heart, needMinutes: goals.minutes);
    final sleep = sleepScore == null ? null : sleepScore / 100;
    final alcohol = drinksOn(drinks, day.addDays(-1)).alcohol;
    final strain =
        (training[day.addDays(-1).dayKey] ?? 0) +
        (training[day.addDays(-2).dayKey] ?? 0) / 2;
    if (readiness != null) {
      double? part(double? p) => p == null ? null : p / 100;
      return Recovery(
        score: (readiness.score - (alcohol * 5).clamp(0, 15) - trainingCost(strain)).round().clamp(0, 100),
        training: strain,
        sleep: part(readiness.sleep),
        hrv: part(readiness.hrv),
        resting: part(readiness.resting),
        sleepScore: readiness.sleep?.round(),
        hrvBase: hrvBase,
        restingBase: restingBase,
        alcohol: alcohol,
        readiness: readiness,
      );
    }
    final parts = [
      if (sleep != null) (sleep, 40.0),
      if (hrv != null) (hrv, 35.0),
      if (resting != null) (resting, 25.0),
    ];
    if (parts.isEmpty) return null;
    final weight = parts.fold(0.0, (a, p) => a + p.$2);
    final raw = parts.fold(0.0, (a, p) => a + p.$1 * p.$2) / weight * 100;
    return Recovery(
      score: (raw - (alcohol * 5).clamp(0, 15) - trainingCost(strain))
          .round()
          .clamp(0, 100),
      training: strain,
      sleep: sleep,
      hrv: hrv,
      resting: resting,
      sleepScore: sleepScore,
      hrvBase: hrvBase,
      restingBase: restingBase,
      alcohol: alcohol,
    );
  }
}
