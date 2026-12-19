// its mAI life: an early warning for getting ill. In studies with wearables
// an infection shows one to three days before symptoms as a resting heart
// rate above one's own normal, a lower HRV, a warmer skin at night and a
// faster breathing in sleep, sometimes a lower blood oxygen. Each of last
// night's values is set against the person's own last four weeks (median
// and spread); the more of them are well off, the more likely. Alcohol the
// evening before and a hard workout push the heart the same way, so they
// count against a warning that rests on the heart alone. Not a diagnosis.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/services/health_sync.dart';

enum IllnessSignal { restingHr, hrv, skin, breathing, spo2 }

enum IllnessLevel { clear, watch, likely }

/// A signal of a night against its baseline; [z] is how far, in spreads,
/// toward being ill (positive) or away from it.
typedef SignalReading = ({IllnessSignal signal, double value, double baseline, double z});

class IllnessOutlook {
  const IllnessOutlook({
    required this.level,
    required this.score,
    required this.readings,
    this.days = 0,
    this.alcohol = false,
    this.hardWorkout = false,
  });

  final IllnessLevel level;

  /// The sum of the signals' leaning toward illness, each capped at 3.
  final double score;
  final List<SignalReading> readings;

  /// Days in a row, up to the one asked about, at watch or above.
  final int days;

  /// Whether alcohol or a hard workout the day before may explain the heart.
  final bool alcohol;
  final bool hardWorkout;

  /// The signals well off their normal, toward being ill.
  List<SignalReading> get flagged => [
    for (final r in readings)
      if (r.z >= IllnessWatch.flagAt) r,
  ];
}

class IllnessWatch {
  const IllnessWatch._();

  /// Spreads off the normal for a signal to count.
  static const flagAt = 1.5;

  /// Days before the night that make its normal; the two right before are
  /// left out, so a cold that starts slowly does not hide in its own baseline.
  static const baselineDays = 28;
  static const minBaseline = 7;

  /// The smallest spread a signal is given, so a very steady normal does not
  /// make a tiny change look large.
  static double _floor(IllnessSignal s, double median) => switch (s) {
    IllnessSignal.restingHr => 1.5,
    IllnessSignal.hrv => math.max(3, median * 0.1),
    IllnessSignal.skin => 0.15,
    IllnessSignal.breathing => 0.4,
    IllnessSignal.spo2 => 0.6,
  };

  /// +1 when a higher value leans toward illness.
  static int _direction(IllnessSignal s) => switch (s) {
    IllnessSignal.hrv || IllnessSignal.spo2 => -1,
    _ => 1,
  };

  static double? _median(List<double> v) {
    if (v.isEmpty) return null;
    final l = [...v]..sort();
    final m = l.length ~/ 2;
    return l.length.isOdd ? l[m] : (l[m - 1] + l[m]) / 2;
  }

  /// Each signal's value by day key.
  static Map<IllnessSignal, Map<String, double>> _series() {
    final heart = HeartDays.all();
    final vitals = vitalsNights.all();
    final strap = strapDays.all();
    return {
      IllnessSignal.restingHr: {
        for (final e in heart.entries)
          if (e.value.resting case final r? when r > 30 && r < 120) e.key: r.toDouble(),
      },
      IllnessSignal.hrv: {
        for (final e in heart.entries)
          if (e.value.hrv case final v? when v > 5 && v < 250) e.key: v,
      },
      IllnessSignal.skin: {
        for (final e in strap.entries)
          if (e.value.skin case final t? when t > 25 && t < 40) e.key: t,
      },
      IllnessSignal.breathing: {
        for (final e in vitals.entries)
          if (e.value.breathing case final b? when b > 5 && b < 40) e.key: b,
      },
      IllnessSignal.spo2: {
        for (final e in vitals.entries)
          if (e.value.spo2 case final o? when o > 80 && o <= 100) e.key: o,
      },
    };
  }

  /// The outlook for the night that ended on [day]; null without enough of a
  /// normal to compare to or without any of that night's values.
  /// [alcoholBefore] is the standard drinks of the evening before (null to
  /// read them), [loadBefore] the training load of the day before.
  static IllnessOutlook? on(DateTime day, {double? alcoholBefore, double loadBefore = 0}) =>
      _on(day.atMidnight, _series(), alcoholBefore: alcoholBefore, loadBefore: loadBefore, follow: true);

  static IllnessOutlook? _on(
    DateTime day,
    Map<IllnessSignal, Map<String, double>> series, {
    double? alcoholBefore,
    double loadBefore = 0,
    bool follow = false,
  }) {
    final readings = <SignalReading>[];
    for (final e in series.entries) {
      final value = e.value[day.dayKey];
      if (value == null) continue;
      final base = [
        for (var i = 3; i < 3 + baselineDays; i++) ?e.value[day.addDays(-i).dayKey],
      ];
      if (base.length < minBaseline) continue;
      final median = _median(base)!;
      final mad = _median([for (final v in base) (v - median).abs()])! * 1.4826;
      final spread = math.max(mad, _floor(e.key, median));
      readings.add((signal: e.key, value: value, baseline: median, z: _direction(e.key) * (value - median) / spread));
    }
    if (readings.isEmpty) return null;

    final drinks = alcoholBefore ?? _alcohol(day.addDays(-1));
    final alcohol = drinks >= 2;
    final hard = loadBefore >= 140;
    final flagged = [
      for (final r in readings)
        if (r.z >= flagAt) r.signal,
    ];
    final score = readings.fold(0.0, (a, r) => a + r.z.clamp(0, 3));
    // Resting heart rate and HRV move together, so the two alone make one
    // sign; it takes a further one (skin, breathing, oxygen) to be likely.
    final beyondHeart = flagged.where((f) => f != IllnessSignal.restingHr && f != IllnessSignal.hrv).length;
    var level = flagged.length >= 3 || (flagged.length >= 2 && beyondHeart >= 1 && score >= 5)
        ? IllnessLevel.likely
        : flagged.length >= 2 || score >= 3.5
        ? IllnessLevel.watch
        : IllnessLevel.clear;
    // The heart alone after a night of drinks or a hard day says little.
    final heartOnly = flagged.every((s) => s == IllnessSignal.restingHr || s == IllnessSignal.hrv);
    if ((alcohol || hard) && heartOnly && level != IllnessLevel.clear) {
      level = IllnessLevel.values[level.index - 1];
    }
    var days = level == IllnessLevel.clear ? 0 : 1;
    if (follow && days > 0) {
      for (var i = 1; i < 5; i++) {
        final before = _on(day.addDays(-i), series, alcoholBefore: 0);
        if (before == null || before.level == IllnessLevel.clear) break;
        days++;
      }
      // One night off can be anything; a second in a row makes it likely.
      if (level == IllnessLevel.watch && days >= 2 && flagged.length >= 2) level = IllnessLevel.likely;
    }
    return IllnessOutlook(
      level: level,
      score: score,
      readings: readings,
      days: days,
      alcohol: alcohol,
      hardWorkout: hard,
    );
  }

  /// Standard drinks of alcohol logged on [day].
  static double _alcohol(DateTime day) => Measurements.of(
    MeasureType.drink,
  ).where((m) => m.at.atMidnight == day && isCaffeineTag(m.tag) == false).fold(0.0, (a, m) => a + m.value);
}
