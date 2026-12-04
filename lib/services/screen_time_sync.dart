// its mAI life: fills the Screen time smart habit from Android's usage
// stats (what Digital Wellbeing shows), in minutes per day.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/services/life_bridge.dart';

bool isScreenHabit(Habit h) =>
    h.special == 'screen' && h.kind == HabitKind.quantitative && !h.isArchived;

class ScreenTimeSync {
  const ScreenTimeSync._();

  static const daysKey = 'lifeScreenDays';
  static const keep = 14;
  static Future<void>? _running;

  static Future<void> sync(HabitsController habits, {int days = 7}) =>
      _running ??= _sync(habits, days).whenComplete(() => _running = null);

  static Future<void> _sync(HabitsController habits, int days) async {
    final screen = habits.habits.where(isScreenHabit).toList();
    if (screen.isEmpty || !await LifeBridge.hasScreenAccess()) return;
    final today = AppClock.today();
    final minutes = <DateTime, double>{};
    final stored = <String, Object>{};
    for (var i = days - 1; i >= 0; i--) {
      final day = today.addDays(-i);
      final end = i == 0 ? DateTime.now() : day.addDays(1);
      final usage = await LifeBridge.screenTime(day, end);
      if (usage == null) continue;
      minutes[day] = usage.total.inMinutes.toDouble();
      stored[day.dayKey] = {
        'ms': usage.total.inMilliseconds,
        'unlocks': usage.unlocks,
        'apps': [
          for (final a in usage.apps)
            {'package': a.package, 'label': a.label, 'ms': a.time.inMilliseconds},
        ],
      };
    }
    await _save(stored);
    for (final h in screen) {
      final floor = h.createdAt.atMidnight;
      await habits.logHealth(h.id, {
        for (final e in minutes.entries)
          if (!e.key.isBefore(floor)) e.key: e.value,
      });
    }
  }

  static Map<String, ScreenTime> all() {
    final raw = LocalStore.setting<Map<dynamic, dynamic>>(daysKey, const {});
    return {
      for (final e in raw.entries)
        if (e.value is Map) '${e.key}': ScreenTime.fromMap(e.value as Map),
    };
  }

  static Future<void> _save(Map<String, Object> days) async {
    if (days.isEmpty) return;
    final floor = AppClock.today().addDays(-keep).epochDay;
    final raw = {
      ...LocalStore.setting<Map<dynamic, dynamic>>(daysKey, const {}),
      ...days,
    }..removeWhere((k, _) => dayKeyEpoch('$k') < floor);
    await LocalStore.writeSetting(daysKey, raw);
  }
}
