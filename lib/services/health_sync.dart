// its mAI life: fills the special Sleep and Resting-heart-rate habits from
// Health Connect.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';

class HealthSync {
  const HealthSync._();

  static const _days = 7;
  static Future<void>? _running;

  static Future<void> sync(HabitsController habits) =>
      _running ??= _sync(habits).whenComplete(() => _running = null);

  static Future<void> _sync(HabitsController habits) async {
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
        today.addDays(-_days).add(const Duration(hours: 12)),
        DateTime.now(),
      );
      if (sessions != null) {
        final minutes = sleepByWakeDay(sessions);
        for (final h in sleep) {
          await habits.logHealth(h.id, _since(h, minutes));
        }
      }
    }
    if (heart.isNotEmpty &&
        await HealthConnect.access([HealthKind.heart]) ==
            HealthAccess.granted) {
      final values = <DateTime, double>{};
      for (var i = _days - 1; i >= 0; i--) {
        final day = today.addDays(-i);
        final end = i == 0 ? DateTime.now() : day.addDays(1);
        final summary = await HealthConnect.heart(day, end);
        final bpm = summary?.resting ?? summary?.min;
        if (bpm != null && bpm > 0) values[day] = bpm.toDouble();
      }
      for (final h in heart) {
        await habits.logHealth(h.id, _since(h, values));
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
