// its mAI life: Energy, a body battery from 0 to 100, simulated minute by
// minute the way unstrap's ChargeModel does (github.com/sayed0am/unstrap,
// MIT, docs/algorithms/recovery.md "Energy"): sleep recharges by stage and
// how calm the heart is, effort drains by heart rate reserve (TRIMP), being
// awake drains a little in proportion to the charge, short dropouts hold,
// longer off-wrist stretches drift and very long ones leave a gap until the
// strap is back on. Without per-minute steps and stress the movement gate
// and the stress states are left out: effort counts only when it lasts.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

/// One night: when, its stages (minutes from [start], type as
/// SleepStage), and its HRV points from readiness (0–100), if known.
typedef EnergyNight = ({DateTime start, DateTime end, List<({int from, int to, int type})> stages, double? hrvScore});

class EnergyDay {
  const EnergyDay({
    required this.course,
    this.atWake,
    this.now,
    this.recharged = 0,
    this.drainedEffort = 0,
    this.drainedAwake = 0,
    this.restarted = false,
  });

  /// The day's values by minute of the day; null where there is no value.
  final List<double?> course;
  final double? atWake;
  final double? now;
  final double recharged;
  final double drainedEffort;
  final double drainedAwake;

  /// The strap was off overnight: the day started from your usual wake value.
  final bool restarted;
}

class EnergyModel {
  const EnergyModel._();

  static const sleepK = 0.0060;
  static const baseDrain = 0.04;
  static const restDrain = 0.0005;
  static const noWearHigh = -0.0482;
  static const noWearLow = -0.0349;
  static const noWearLimit = 384;
  static const noWearGap = 10;
  static const defaultWake = 80.0;
  static const wakeHistory = 7;
  static const exerciseHrr = 0.30;
  static const activityHrr = 0.20;
  static const sustainedEffort = 10;
  static const sustainedActivity = 3;
  static const drainPerTrimp = 0.32;
  static const start = 50.0;

  /// Stage weights: deep 1.0, light 0.8, REM 0.65, awake in bed 0.1.
  static double stageWeight(int type) => switch (type) {
    5 => 1.0,
    6 => 0.65,
    1 || 3 || 7 => 0.1,
    _ => 0.8,
  };

  /// Banister's TRIMP for one minute at heart rate reserve [hrr].
  static double trimp(double hrr) => hrr * 0.64 * math.exp(1.92 * hrr);

  /// Runs the model from [from] to [to] (epoch minutes) over [hr] (epoch
  /// minute → bpm) and returns the values of the [day] that starts at
  /// [dayStart] (epoch minute), up to [to].
  static EnergyDay simulate({
    required int from,
    required int to,
    required int dayStart,
    required Map<int, double> hr,
    required List<EnergyNight> nights,
    required double rest,
    required double maxHr,
  }) {
    final reserve = math.max(20.0, maxHr - rest);
    double hrrAt(int m) => hr[m] == null ? 0 : (hr[m]! - rest) / reserve;

    // Minutes in a run of sustained effort.
    Set<int> runs(double level, int length) {
      final out = <int>{};
      var runStart = -1;
      for (var m = from; m <= to + 1; m++) {
        final on = m <= to && hrrAt(m) >= level;
        if (on && runStart < 0) runStart = m;
        if (!on && runStart >= 0) {
          if (m - runStart >= length) {
            for (var k = runStart; k < m; k++) {
              out.add(k);
            }
          }
          runStart = -1;
        }
      }
      return out;
    }

    final exercise = runs(exerciseHrr, sustainedEffort);
    final activity = runs(activityHrr, sustainedActivity);

    // Asleep minutes: the stage weight, the night's calm heart rate and HRV factor.
    final asleep = <int, (double weight, double nightRest, double hrvFactor, bool last)>{};
    for (final n in nights) {
      final s = n.start.millisecondsSinceEpoch ~/ 60000;
      final e = n.end.millisecondsSinceEpoch ~/ 60000;
      if (e < from || s > to) continue;
      final night = [for (var m = s; m < e; m++) ?hr[m]];
      var low = rest - 5;
      if (night.length >= 30) {
        var sum = night.take(30).fold(0.0, (a, b) => a + b);
        low = sum / 30;
        for (var i = 30; i < night.length; i++) {
          sum += night[i] - night[i - 30];
          low = math.min(low, sum / 30);
        }
      }
      final factor = n.hrvScore == null ? 1.0 : (0.6 + 0.5 * n.hrvScore! / 100).clamp(0.6, 1.1).toDouble();
      final weights = List<double>.filled(e - s, 0.8);
      for (final st in n.stages) {
        for (var k = math.max(0, st.from); k < math.min(e - s, st.to); k++) {
          weights[k] = stageWeight(st.type);
        }
      }
      for (var m = s; m < e; m++) {
        asleep[m] = (weights[m - s], low, factor, m == e - 1);
      }
    }

    final wakes = <double>[];
    double restartValue() {
      if (wakes.isEmpty) return defaultWake;
      final w = [...wakes.skip(math.max(0, wakes.length - wakeHistory))]..sort();
      return w[w.length ~/ 2];
    }

    // Past the last data the value holds: those minutes aren't synced yet.
    var lastData = from;
    for (final m in hr.keys) {
      if (m > lastData && m <= to) lastData = m;
    }
    for (final m in asleep.keys) {
      if (m > lastData && m <= to) lastData = m;
    }
    final end = lastData;

    var c = start;
    var invalid = false;
    var gap = 0;
    var offSinceWake = 0;
    var restarted = false;
    double? atWake;
    var recharged = 0.0, effort = 0.0, awake = 0.0;
    final course = <double?>[];
    for (var m = from; m <= end; m++) {
      final inDay = m >= dayStart;
      final bpm = hr[m];
      final sleep = asleep[m];
      if (sleep != null) {
        gap = 0;
        if (!invalid) {
          final relax = bpm == null ? 1.0 : (1.2 - 0.04 * (bpm - sleep.$2)).clamp(0.5, 1.2);
          final gain = sleepK * sleep.$1 * relax * sleep.$3 * (100 - c);
          c += gain;
          if (inDay) recharged += gain;
        }
        if (sleep.$4) {
          // The end of a night: the wake value, and a fresh count of time off the wrist.
          if (invalid) {
            c = restartValue();
            invalid = false;
            if (inDay) restarted = true;
          }
          wakes.add(c);
          if (inDay && atWake == null) atWake = c;
          offSinceWake = 0;
        }
      } else if (bpm != null) {
        gap = 0;
        if (invalid) {
          c = restartValue();
          invalid = false;
          if (inDay) restarted = true;
        }
        final hrr = hrrAt(m);
        if (exercise.contains(m) || activity.contains(m)) {
          final d = baseDrain + drainPerTrimp * trimp(hrr);
          c -= d;
          if (inDay) effort += d;
        } else {
          final d = restDrain * c;
          c -= d;
          if (inDay) awake += d;
        }
      } else {
        gap++;
        if (gap >= noWearGap && !invalid) {
          offSinceWake++;
          if (offSinceWake > noWearLimit) {
            invalid = true;
          } else {
            final d = c >= 50 ? noWearHigh : noWearLow;
            c += d;
            if (inDay) awake -= d;
          }
        }
      }
      c = c.clamp(0, 100).toDouble();
      if (inDay) course.add(invalid ? null : c);
    }
    final now = course.lastWhere((v) => v != null, orElse: () => null);
    return EnergyDay(
      course: course,
      atWake: atWake,
      now: now,
      recharged: recharged,
      drainedEffort: effort,
      drainedAwake: awake,
      restarted: restarted,
    );
  }
}
