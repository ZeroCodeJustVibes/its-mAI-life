// its mAI life: heart health at a glance, from resting heart rate, HRV,
// blood oxygen, blood pressure, blood glucose and cardio fitness (VO2max).
//
// The VO2max estimate is the heart rate ratio method (Uth, Sørensen, Overgaard
// and Pedersen 2004): VO2max ≈ 15.3 × HRmax / HRrest, with your own maximum
// and resting heart rate (set by hand, or detected from workouts and nights;
// the maximum from age, Tanaka 208 − 0.7 × age, only without either). The
// strap's own value (from its workouts) is shown beside it, not mixed in. The fitness
// levels are rounded from the Cooper Institute's norms by age and sex.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/trackers/data/blood_pressure.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// How a value compares: from worse to better, or out of range.
enum HealthLevel { low, fair, good, excellent, superior }

/// A reading compared with the usual range: below, within or above it.
enum RangeLevel { low, normal, high }

@immutable
class VO2maxView {
  const VO2maxView({
    this.measured,
    this.measuredAt,
    this.estimate,
    this.level,
    this.fitnessAge,
    this.maxHr,
    this.restHr,
  });

  /// The maximum and resting heart rate the estimate used.
  final int? maxHr;
  final int? restHr;

  /// The strap's (or Health Connect's) latest value from a workout.
  final double? measured;
  final DateTime? measuredAt;

  /// From resting heart rate and age.
  final double? estimate;

  /// The estimate where there is one, else the device's value, by age and sex.
  final HealthLevel? level;

  /// The age at which the value would be average.
  final int? fitnessAge;

  /// The own estimate first: the strap's value comes from its workouts only
  /// and often stays put for months.
  double? get value => estimate ?? measured;
}

@immutable
class HeartHealth {
  const HeartHealth({
    this.resting,
    this.restingBefore,
    this.hrv,
    this.hrvBaseline,
    this.spo2,
    this.spo2Min,
    this.pressure,
    this.glucose,
    this.glucoseAt,
    this.vo2max = const VO2maxView(),
  });

  /// Mean resting heart rate of the last 7 days, and of the 30 before.
  final double? resting;
  final double? restingBefore;

  /// Mean HRV of the last 7 days, and the 60 days' median.
  final double? hrv;
  final double? hrvBaseline;

  /// The last night's blood oxygen.
  final double? spo2;
  final double? spo2Min;
  final BpReading? pressure;

  /// mmol/l.
  final double? glucose;
  final DateTime? glucoseAt;
  final VO2maxView vo2max;

  RangeLevel? get restingLevel => switch (resting) {
    null => null,
    final r when r < 50 => RangeLevel.low,
    final r when r > 80 => RangeLevel.high,
    _ => RangeLevel.normal,
  };

  /// HRV within ±15 % of the own baseline counts as usual.
  RangeLevel? get hrvLevel {
    final h = hrv;
    final b = hrvBaseline;
    if (h == null || b == null || b <= 0) return null;
    if (h < b * 0.85) return RangeLevel.low;
    if (h > b * 1.15) return RangeLevel.high;
    return RangeLevel.normal;
  }

  RangeLevel? get spo2Level => switch (spo2) {
    null => null,
    final s when s < 95 => RangeLevel.low,
    _ => RangeLevel.normal,
  };

  /// Fasting ranges: below 3.9 mmol/l (70 mg/dL) is low, from 5.6 (100) up
  /// is raised.
  RangeLevel? get glucoseLevel => switch (glucose) {
    null => null,
    final g when g < 3.9 => RangeLevel.low,
    final g when g >= 5.6 => RangeLevel.high,
    _ => RangeLevel.normal,
  };

  bool get isEmpty =>
      resting == null && hrv == null && spo2 == null && pressure == null && glucose == null && vo2max.value == null;

  static double? _mean(Iterable<double> v) => v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;

  static double? _median(List<double> v) {
    if (v.isEmpty) return null;
    final s = [...v]..sort();
    return s.length.isOdd ? s[s.length ~/ 2] : (s[s.length ~/ 2 - 1] + s[s.length ~/ 2]) / 2;
  }

  /// What is known on [today].
  static HeartHealth on(DateTime today, UserProfile profile) {
    final heart = HeartDays.all();
    List<double> values(int from, int to, double? Function(HeartDay) pick) => [
      for (var i = from; i < to; i++)
        if (heart[today.addDays(-i).dayKey] case final d?)
          if (pick(d) case final v? when v > 0) v,
    ];
    final resting = _mean(values(0, 7, (d) => d.resting?.toDouble()));
    final restingBefore = _mean(values(7, 37, (d) => d.resting?.toDouble()));
    final hrv = _mean(values(0, 7, (d) => d.hrv));
    final hrvAll = values(0, 60, (d) => d.hrv);
    final nights = vitalsNights.all();
    VitalsNight? night;
    for (var i = 0; i < 3 && night == null; i++) {
      night = nights[today.addDays(-i).dayKey];
    }
    final glucose = Measurements.latest(MeasureType.glucose);
    return HeartHealth(
      resting: resting,
      restingBefore: restingBefore,
      hrv: hrv,
      hrvBaseline: hrvAll.length >= 14 ? _median(hrvAll) : null,
      spo2: night?.spo2,
      spo2Min: night?.spo2Min,
      pressure: BloodPressure.latest,
      glucose: glucose?.value,
      glucoseAt: glucose?.at,
      vo2max: vo2maxOn(today, profile, resting: _median(values(0, 14, (d) => d.resting?.toDouble()))),
    );
  }

  /// The highest heart rate seen in the last half year.
  static int? _peak(DateTime today) {
    final from = dayKeyEpoch(today.addDays(-182).dayKey);
    var best = 0;
    for (final e in HeartDays.all().entries) {
      if (dayKeyEpoch(e.key) >= from) best = math.max(best, e.value.max ?? 0);
    }
    for (final e in strapDays.all().entries) {
      if (dayKeyEpoch(e.key) >= from) best = math.max(best, e.value.maxHr ?? 0);
    }
    return best >= 120 ? best : null;
  }

  /// The VO2max to show: the strap's latest from the last four months (what
  /// its app shows), else the latest from any source.
  static Measurement? latestVo2max([DateTime? today]) {
    final list = Measurements.of(MeasureType.vo2max);
    if (list.isEmpty) return null;
    Measurement newest(Iterable<Measurement> l) => l.reduce((a, b) => a.at.isAfter(b.at) ? a : b);
    final strap = list.where((m) => m.id.startsWith('helio-'));
    if (strap.isNotEmpty) {
      final s = newest(strap);
      if (s.at.isAfter((today ?? AppClock.today()).addDays(-120))) return s;
    }
    return newest(list);
  }

  static List<Workout> _workouts() => [
    for (final m in (LocalStore.settingMap(WorkoutsController.storeKey)['workouts'] as List? ?? const []))
      if (m is Map) Workout.fromMap(m),
  ];

  /// The maximum heart rate for the estimate: the heart profile's (by hand or
  /// from workouts), else from age, else the highest seen.
  static double? _maxHr(DateTime today, UserProfile profile) {
    final hp = heartProfileOf(profile, _workouts(), today);
    if (hp.maxSource != HrSource.fallback) return hp.maxHr.toDouble();
    return _peak(today)?.toDouble();
  }

  /// The resting heart rate for the estimate: set by hand, else the median of
  /// the 14 days up to [day].
  static double? _restHr(DateTime day, UserProfile profile) {
    if (profile.hrManual && profile.restingHeartRate > 0) return profile.restingHeartRate.toDouble();
    final heart = HeartDays.all();
    return _median([
      for (var i = 0; i < 14; i++)
        if (heart[day.addDays(-i).dayKey]?.resting case final r? when r >= 30 && r <= 110) r.toDouble(),
    ]);
  }

  static VO2maxView vo2maxOn(DateTime today, UserProfile profile, {double? resting}) {
    final latest = latestVo2max(today);
    final age = profile.ageOn(today);
    final maxHr = _maxHr(today, profile);
    final rest = _restHr(today, profile) ?? resting;
    final estimate = estimateVo2max(maxHr: maxHr, resting: rest);
    final value = estimate ?? latest?.value;
    return VO2maxView(
      measured: latest?.value,
      measuredAt: latest?.at,
      estimate: estimate,
      maxHr: maxHr?.round(),
      restHr: rest?.round(),
      level: value == null || age == null ? null : fitnessLevel(value, age, profile.sex),
      fitnessAge: value == null ? null : fitnessAge(value, profile.sex),
    );
  }

  /// The estimate week by week over [weeks], by the day each week ends:
  /// the maximum as it is now, the resting heart rate of those weeks.
  static Map<String, double> vo2maxHistory(UserProfile profile, {int weeks = 52, DateTime? today}) {
    final end = today ?? AppClock.today();
    final maxHr = _maxHr(end, profile);
    return {
      for (var w = 0; w < weeks; w++)
        if (estimateVo2max(maxHr: maxHr, resting: _restHr(end.addDays(-7 * w), profile)) case final v?)
          end.addDays(-7 * w).dayKey: v,
    };
  }

  /// 15.3 × HRmax / HRrest; null where either is missing or the result is
  /// beyond what people reach.
  static double? estimateVo2max({double? maxHr, double? resting}) {
    if (maxHr == null || resting == null || resting < 30 || resting > 110) return null;
    final v = 15.3 * maxHr / resting;
    return v < 15 || v > 90 ? null : v;
  }

  // Fair, good, excellent and superior thresholds per age group: 20s, 30s,
  // 40s, 50s, 60 and over.
  static const _men = [
    [38.0, 42.0, 46.0, 52.0],
    [36.0, 40.0, 44.0, 50.0],
    [34.0, 38.0, 42.0, 48.0],
    [31.0, 35.0, 39.0, 45.0],
    [28.0, 32.0, 36.0, 42.0],
  ];
  static const _women = [
    [32.0, 36.0, 40.0, 45.0],
    [30.0, 34.0, 38.0, 43.0],
    [28.0, 32.0, 36.0, 41.0],
    [25.0, 29.0, 33.0, 38.0],
    [22.0, 26.0, 30.0, 35.0],
  ];

  static List<double> _limits(int age, ProfileSex sex) {
    final i = ((age - 20) ~/ 10).clamp(0, 4);
    return switch (sex) {
      ProfileSex.male => _men[i],
      ProfileSex.female => _women[i],
      _ => [for (var k = 0; k < 4; k++) (_men[i][k] + _women[i][k]) / 2],
    };
  }

  static HealthLevel fitnessLevel(double vo2max, int age, ProfileSex sex) {
    final t = _limits(age, sex);
    var level = 0;
    for (final limit in t) {
      if (vo2max >= limit) level++;
    }
    return HealthLevel.values[level];
  }

  /// The age whose average (the middle of "good") matches [vo2max], 20 to
  /// 80: the averages of the age groups, taken at 25, 35, 45, 55 and 65,
  /// joined by straight lines.
  static int fitnessAge(double vo2max, ProfileSex sex) {
    final points = [
      for (var i = 0; i < 5; i++) (25 + i * 10, (_limits(25 + i * 10, sex)[1] + _limits(25 + i * 10, sex)[2]) / 2),
    ];
    for (var i = 0; i + 1 < points.length; i++) {
      final (a1, v1) = points[i];
      final (a2, v2) = points[i + 1];
      if (vo2max >= v2 || i + 2 == points.length) {
        final age = a1 + (v1 - vo2max) / (v1 - v2) * (a2 - a1);
        return age.round().clamp(20, 80);
      }
    }
    return 80;
  }
}
