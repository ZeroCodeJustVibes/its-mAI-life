// its mAI life: fills the special Sleep and Resting-heart-rate habits from
// Health Connect.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';

class HealthSync {
  const HealthSync._();

  static const _days = 7;
  static Future<void>? _running;

  /// Reads the last [days] days of sleep and resting heart rate. With
  /// [history] a habit's start moves back to the oldest day found.
  static Future<void> sync(
    HabitsController habits, {
    int days = _days,
    bool history = false,
  }) => _running ??= _sync(
    habits,
    days,
    history,
  ).whenComplete(() => _running = null);

  static Future<void> _sync(
    HabitsController habits,
    int days,
    bool history,
  ) async {
    Future<void> log(Habit h, Map<DateTime, double> values) async {
      if (history && values.isNotEmpty) {
        final first = values.keys.reduce((a, b) => a.isBefore(b) ? a : b);
        await habits.extendStart(h.id, first);
      }
      await habits.logHealth(h.id, _since(habits.byId(h.id) ?? h, values));
    }

    final sleep = [
      for (final h in habits.habits)
        if (h.special == 'sleep' && h.kind == HabitKind.quantitative) h,
    ];
    final heart = [
      for (final h in habits.habits)
        if (h.special == 'heart' && h.kind == HabitKind.quantitative) h,
    ];
    final today = AppClock.today();
    if (sleep.isNotEmpty &&
        await HealthConnect.access([HealthKind.sleep]) ==
            HealthAccess.granted) {
      final sessions = await HealthConnect.sleep(
        today.addDays(-days).add(const Duration(hours: 12)),
        DateTime.now(),
      );
      if (sessions != null) {
        await SleepNights.save(SleepNights.fromSessions(sessions));
        final minutes = sleepByWakeDay(sessions);
        for (final h in sleep) {
          await log(h, minutes);
        }
      }
    }
    if (heart.isNotEmpty &&
        await HealthConnect.access([HealthKind.heart]) ==
            HealthAccess.granted) {
      final values = <DateTime, double>{};
      final heartDays = <String, HeartDay>{};
      for (var i = days - 1; i >= 0; i--) {
        final day = today.addDays(-i);
        final end = i == 0 ? DateTime.now() : day.addDays(1);
        final summary = await HealthConnect.heart(day, end);
        final hrv = await HealthConnect.hrv(day, end);
        final bpm = summary?.resting ?? summary?.min;
        if (bpm != null && bpm > 0) values[day] = bpm.toDouble();
        if ((summary != null && !summary.isEmpty) || hrv != null) {
          heartDays[day.dayKey] = HeartDay.of(
            summary ?? const HeartSummary(),
            hrv: hrv,
          );
        }
      }
      await HeartDays.save(heartDays);
      for (final h in heart) {
        await log(h, values);
      }
    }
  }

  static Map<DateTime, double> _since(
    Habit habit,
    Map<DateTime, double> values,
  ) {
    final floor = habit.createdAt.atMidnight;
    return {
      for (final e in values.entries)
        if (!e.key.isBefore(floor)) e.key: e.value,
    };
  }

  /// Minutes asleep per day, counted on the day you wake up. Naps on the
  /// same day add up.
  static Map<DateTime, double> sleepByWakeDay(List<SleepSession> sessions) {
    final out = <DateTime, double>{};
    for (final s in sessions) {
      final day = s.end
          .subtract(Duration(hours: AppClock.cutoffHour))
          .atMidnight;
      out[day] = (out[day] ?? 0) + s.asleep.inMinutes;
    }
    return out;
  }
}

/// One day's heart rate: lowest, mean and highest, and resting.
class HeartDay {
  const HeartDay({this.min, this.avg, this.max, this.resting, this.hrv});

  final int? min;
  final int? avg;
  final int? max;
  final int? resting;

  /// Mean heart rate variability (RMSSD) in ms.
  final double? hrv;

  bool get hasRange => min != null && max != null;

  factory HeartDay.of(HeartSummary s, {double? hrv}) => HeartDay(
        min: s.min,
        avg: s.avg,
        max: s.max,
        resting: s.resting,
        hrv: hrv,
      );

  Map<String, num> toMap() => {
        if (min != null) 'min': min!,
        if (avg != null) 'avg': avg!,
        if (max != null) 'max': max!,
        if (resting != null) 'resting': resting!,
        if (hrv != null) 'hrv': hrv!,
      };

  factory HeartDay.fromMap(Map<dynamic, dynamic> m) => HeartDay(
        min: (m['min'] as num?)?.toInt(),
        avg: (m['avg'] as num?)?.toInt(),
        max: (m['max'] as num?)?.toInt(),
        resting: (m['resting'] as num?)?.toInt(),
        hrv: (m['hrv'] as num?)?.toDouble(),
      );
}

/// Daily heart rate summaries kept on the phone, the last [keep] days.
class HeartDays {
  const HeartDays._();

  static const key = 'lifeHeartDays';
  static const keep = 400;

  static Map<String, HeartDay> all() {
    final raw = LocalStore.setting<Map<dynamic, dynamic>>(key, const {});
    return {
      for (final e in raw.entries)
        if (e.value is Map) '${e.key}': HeartDay.fromMap(e.value as Map),
    };
  }

  static HeartDay? on(DateTime day) => all()[day.dayKey];

  /// Merges [days] in and drops days older than [keep].
  static Future<void> save(Map<String, HeartDay> days) async {
    if (days.isEmpty) return;
    final floor = AppClock.today().addDays(-keep).epochDay;
    final merged = {...all(), ...days}
      ..removeWhere((k, _) => dayKeyEpoch(k) < floor);
    await LocalStore.writeSetting(key, {
      for (final e in merged.entries) e.key: e.value.toMap(),
    });
  }
}
