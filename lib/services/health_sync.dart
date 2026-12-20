// its mAI life: fills the smart trackers (sleep, heart rate, weight,
// glucose, temperature, vitals, activity) from Health Connect.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/services/health_steps.dart';

class HealthSync {
  const HealthSync._();

  static const _days = 7;
  static Future<void>? _running;

  /// Reads the last [days] days of sleep and resting heart rate. With
  /// [history] a habit's start moves back to the oldest day found. With
  /// [everything] all kinds that are allowed are kept, trackers or not, for
  /// the Wearables tab.
  static Future<void> sync(
    HabitsController habits, {
    int days = _days,
    bool history = false,
    bool everything = false,
  }) => _running ??= _sync(
    habits,
    days,
    history,
    everything,
  ).whenComplete(() => _running = null);

  static Future<void> _sync(
    HabitsController habits,
    int days,
    bool history,
    bool everything,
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
    if ((everything || sleep.isNotEmpty) &&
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
    if ((everything || heart.isNotEmpty) &&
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
        final own = await HrMinutes.summary(day);
        // What is kept stays where Health Connect has nothing: a strap's
        // HRV and resting heart rate were lost here on every sync.
        final kept = HeartDays.on(day);
        if ((summary != null && !summary.isEmpty) || hrv != null) {
          heartDays[day.dayKey] = HeartDay.of(
            summary ?? const HeartSummary(),
            hrv: hrv,
          ).fill(own).fill(kept);
        } else if (own != null) {
          heartDays[day.dayKey] = own.fill(kept);
        }
      }
      await HeartDays.save(heartDays);
      for (final h in heart) {
        await log(h, values);
      }
    }
    await _trackers(habits, days, log, everything);
  }

  /// Readings for the measurement trackers, the night's vitals and the
  /// day's activity, for the trackers you have.
  static Future<void> _trackers(
    HabitsController habits,
    int days,
    Future<void> Function(Habit, Map<DateTime, double>) log,
    bool everything,
  ) async {
    List<Habit> having(String special) => [
      for (final h in habits.habits)
        if (h.special == special && !h.isArchived) h,
    ];
    bool wanted(String special) => everything || having(special).isNotEmpty;
    final today = AppClock.today();
    final from = today.addDays(-days);
    final now = DateTime.now();
    Future<bool> allowed(HealthKind kind) async =>
        await HealthConnect.access([kind]) == HealthAccess.granted;

    /// The day's last reading on the tracker habit, for its calendar.
    Future<void> logLast(List<Habit> list, List<HealthSample> samples) async {
      final values = {for (final s in samples) s.time.atMidnight: s.value};
      for (final h in list) {
        await log(h, values);
      }
    }

    final weight = having('weight');
    if (wanted('weight') && await allowed(HealthKind.body)) {
      final w = await HealthConnect.samples('weight', from, now);
      if (w != null) {
        await Measurements.mergeHealth(MeasureType.weight, from, w);
        await logLast(weight, w);
      }
      final fat = await HealthConnect.samples('bodyFat', from, now);
      if (fat != null) {
        await Measurements.mergeHealth(MeasureType.bodyFat, from, fat);
      }
    }
    final glucose = having('glucose');
    if (wanted('glucose') && await allowed(HealthKind.glucose)) {
      final g = await HealthConnect.samples('glucose', from, now);
      if (g != null) {
        await Measurements.mergeHealth(
          MeasureType.glucose,
          from,
          g,
          tag: (s) => GlucoseContext.fromHealth(s.meal).name,
        );
        await logLast(glucose, g);
      }
    }
    final temp = having('temp');
    if (wanted('temp') && await allowed(HealthKind.temperature)) {
      final t = await HealthConnect.samples('temperature', from, now);
      if (t != null) {
        await Measurements.mergeHealth(MeasureType.temperature, from, t);
        await logLast(temp, t);
      }
    }
    if (wanted('heart') && await allowed(HealthKind.fitness)) {
      final v = await HealthConnect.samples('vo2max', from, now);
      if (v != null) {
        await Measurements.mergeHealth(MeasureType.vo2max, from, v);
      }
    }
    if (wanted('sleep') && await allowed(HealthKind.vitals)) {
      final start = from.subtract(const Duration(hours: 12));
      final spo2 = await HealthConnect.samples('spo2', start, now) ?? const [];
      final breathing =
          await HealthConnect.samples('respiration', start, now) ?? const [];
      final nights = SleepNights.all();
      final out = <String, VitalsNight>{};
      for (var i = days; i >= 0; i--) {
        final day = today.addDays(-i);
        final n = nights[day.dayKey];
        // The night's session, or the usual night hours without one.
        final v = VitalsNight.of(
          spo2,
          breathing,
          n?.start.subtract(const Duration(minutes: 30)) ??
              day.subtract(const Duration(hours: 3)),
          n?.end.add(const Duration(minutes: 30)) ??
              day.add(const Duration(hours: 9)),
        );
        if (!v.isEmpty) out[day.dayKey] = v;
      }
      await vitalsNights.save(out);
    }
    if (wanted('steps') && await allowed(HealthKind.activity)) {
      final list = await HealthConnect.activity(from, days + 1);
      if (list != null) {
        await activityDays.save({
          for (final (i, a) in list.indexed)
            if (!a.isEmpty) from.addDays(i).dayKey: a,
        });
      }
    }
  }

  /// Logs a strap's or band's own readings into the heart and sleep
  /// trackers, as Health Connect's would be: resting heart rate per day
  /// and minutes asleep per wake day.
  static Future<void> logTrackers(
    HabitsController habits, {
    Map<DateTime, double> heart = const {},
    Map<DateTime, double> sleep = const {},
    Map<DateTime, double> steps = const {},
  }) async {
    for (final h in [...habits.habits]) {
      if (h.isArchived || h.kind != HabitKind.quantitative) continue;
      final values = switch (h.special) {
        'heart' => heart,
        'sleep' => sleep,
        // Steps rise to the higher count: a phone in the pocket may know more.
        'steps' => steps,
        _ => const <DateTime, double>{},
      };
      if (values.isNotEmpty) await habits.logHealth(h.id, _since(h, values));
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

  /// What this day lacks, taken from [other] (the strap's own minutes);
  /// the range covers both.
  HeartDay fill(HeartDay? other) {
    if (other == null) return this;
    int? lower(int? a, int? b) => a == null ? b : (b == null ? a : (a < b ? a : b));
    int? higher(int? a, int? b) => a == null ? b : (b == null ? a : (a > b ? a : b));
    return HeartDay(
      min: lower(min, other.min),
      avg: avg ?? other.avg,
      max: higher(max, other.max),
      resting: resting ?? other.resting,
      hrv: hrv ?? other.hrv,
    );
  }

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

  static Map<String, HeartDay> all() => {
    for (final e in HealthDb.days(key).entries) e.key: HeartDay.fromMap(e.value),
  };

  static HeartDay? on(DateTime day) => switch (HealthDb.day(key, day.dayKey)) {
    final m? => HeartDay.fromMap(m),
    null => null,
  };

  /// Writes [days]; every day is kept.
  static Future<void> save(Map<String, HeartDay> days) => HealthDb.putDays(key, {
    for (final e in days.entries) e.key: e.value.toMap(),
  });
}
