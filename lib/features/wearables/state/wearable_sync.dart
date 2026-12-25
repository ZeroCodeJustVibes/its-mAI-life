// its mAI life: brings the wearables' data in: the minutes of the app's own
// all-day monitoring, and from Health Connect heart rate through the day,
// steps, sleep, vitals and body readings.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:its_mai_life/features/experimental/data/rest_stress.dart';
import 'package:its_mai_life/features/wearables/data/day_figures.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/wearables/state/band_sync.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// Steps per day, by day key.
final stepDays = DayStore<int>(
  'lifeStepDays',
  (v) => {'n': v},
  (m) => (m['n'] as num?)?.toInt() ?? 0,
);

class WearableSync {
  const WearableSync._();

  /// Whether all-day monitoring is wanted; the service is started again
  /// with the app if the system stopped it.
  static const monitorKey = 'lifeMonitor';

  static bool get monitoring => LocalStore.setting<bool>(monitorKey, false);

  static Future<void> setMonitoring(bool on) => LocalStore.writeSetting(monitorKey, on);

  static final busy = ValueNotifier(false);

  /// When Health Connect's heart rate minutes were last read, by day key;
  /// the days before yesterday do not change much once read.
  static const _readKey = 'lifeHrRead';

  /// Takes in what the monitoring service collected and adds it to the
  /// heart rate days.
  static Future<void> take() async {
    final rows = await HrSensor.monitorTake();
    if (rows.isEmpty) return;
    await heartDaysOf(await HrMinutes.addOwn(rows));
  }

  /// Sums the own minutes of [days] up into the heart tracker's days.
  static Future<void> heartDaysOf(Iterable<DateTime> days) async {
    final out = <String, HeartDay>{};
    for (final day in days) {
      if (await HrMinutes.summary(day) case final own?) {
        out[day.dayKey] = (HeartDays.on(day) ?? own).fill(own);
      }
    }
    await HeartDays.save(out);
  }

  /// Everything, for the last [days] days.
  static Future<void> refresh(
    HabitsController habits, {
    int days = 7,
    WorkoutsController? workouts,
  }) async {
    if (busy.value) return;
    busy.value = true;
    try {
      await take();
      if (BandSync.address case final band?) {
        // Only the days since the last read, and today again.
        final last = BandSync.lastSync;
        final since = last == null ? days : AppClock.today().difference(last.atMidnight).inDays + 1;
        await BandSync.sync(band, days: since.clamp(1, days));
      }
      await HealthSync.sync(habits, days: days, everything: true);
      await _heartMinutes(days);
      await _steps(14);
      // The Helio Strap last, so its own nights and steps stand.
      if (Helio.paired && Helio.auto) {
        try {
          await HelioSync.sync(habits: habits, workouts: workouts);
        } on PlatformException {
          // Out of reach: the next refresh tries again.
        }
      }
      // Days that lost the strap's HRV get it back from its readings.
      await DayFigures.migrate();
      await RestStress.refreshDaily();
      await restoreStrapHrv();
    } finally {
      busy.value = false;
    }
  }

  static Future<void> _heartMinutes(int days) async {
    if (await HealthConnect.access([HealthKind.heart]) != HealthAccess.granted) {
      return;
    }
    final today = AppClock.today();
    final read = LocalStore.setting<Map<dynamic, dynamic>>(_readKey, const {});
    final done = <String, int>{
      for (final e in read.entries)
        if (e.value is num) '${e.key}': (e.value as num).toInt(),
    };
    for (var i = days - 1; i >= 0; i--) {
      final day = today.addDays(-i);
      // Older days are read once, after they ended.
      if (i >= 2 && done.containsKey(day.dayKey)) continue;
      final samples = await HealthConnect.heartSamples(day, day.addDays(1));
      if (samples == null) return;
      await HrMinutes.setHealth(day, minutesOfSamples(samples, day));
      done[day.dayKey] = DateTime.now().millisecondsSinceEpoch;
    }
    // Only the last weeks matter for this; the minutes themselves stay.
    final floor = today.addDays(-60).epochDay;
    done.removeWhere((k, _) => dayKeyEpoch(k) < floor);
    await LocalStore.writeSetting(_readKey, done);
  }

  static Future<void> _steps(int count) async {
    final today = AppClock.today();
    final days = [for (var i = count - 1; i >= 0; i--) today.addDays(-i)];
    final counts = await HealthSteps.counts(days);
    if (counts == null) return;
    await stepDays.save({
      for (var i = 0; i < days.length; i++)
        if (counts[i] > 0) days[i].dayKey: counts[i],
    });
  }
}
