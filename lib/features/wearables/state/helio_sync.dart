// its mAI life: takes the Helio Strap's history in: heart rate minutes,
// steps, sleep with its stages, blood oxygen, breathing, HRV, resting heart
// rate, skin temperature, stress, PAI, readiness and the strap's workouts
// with their heart rate.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/data/day_figures.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// What the strap adds up to on a day beyond the app's other day streams:
/// stress, PAI, the strap's readiness and sleep score, skin temperature.
@immutable
class StrapDay {
  const StrapDay({
    this.stress,
    this.stressMax,
    this.pai,
    this.paiTotal,
    this.readiness,
    this.readinessHrv,
    this.readinessResting,
    this.sleepScore,
    this.skin,
    this.maxHr,
  });

  final int? stress;
  final int? stressMax;
  final double? pai;
  final double? paiTotal;
  final int? readiness;
  final int? readinessHrv;
  final int? readinessResting;
  final int? sleepScore;

  /// Mean skin temperature through the night, °C.
  final double? skin;
  final int? maxHr;

  Map<String, num> toMap() => {
    'stress': ?stress,
    'stressMax': ?stressMax,
    'pai': ?pai,
    'paiTotal': ?paiTotal,
    'ready': ?readiness,
    'readyHrv': ?readinessHrv,
    'readyRhr': ?readinessResting,
    'sleepScore': ?sleepScore,
    'skin': ?skin,
    'maxHr': ?maxHr,
  };

  factory StrapDay.fromMap(Map<dynamic, dynamic> m) => StrapDay(
    stress: (m['stress'] as num?)?.toInt(),
    stressMax: (m['stressMax'] as num?)?.toInt(),
    pai: (m['pai'] as num?)?.toDouble(),
    paiTotal: (m['paiTotal'] as num?)?.toDouble(),
    readiness: (m['ready'] as num?)?.toInt(),
    readinessHrv: (m['readyHrv'] as num?)?.toInt(),
    readinessResting: (m['readyRhr'] as num?)?.toInt(),
    sleepScore: (m['sleepScore'] as num?)?.toInt(),
    skin: (m['skin'] as num?)?.toDouble(),
    maxHr: (m['maxHr'] as num?)?.toInt(),
  );

  /// This day with what [other] knows on top.
  StrapDay merge(StrapDay other) => StrapDay(
    stress: other.stress ?? stress,
    stressMax: other.stressMax ?? stressMax,
    pai: other.pai ?? pai,
    paiTotal: other.paiTotal ?? paiTotal,
    readiness: other.readiness ?? readiness,
    readinessHrv: other.readinessHrv ?? readinessHrv,
    readinessResting: other.readinessResting ?? readinessResting,
    sleepScore: other.sleepScore ?? sleepScore,
    skin: other.skin ?? skin,
    maxHr: other.maxHr ?? maxHr,
  );
}

final strapDays = DayStore<StrapDay>('lifeStrapDays', (v) => v.toMap(), StrapDay.fromMap);

/// What one sync brought, for the card.
typedef HelioResult = ({int minutes, int nights, int workouts, int? battery, int failed});

class HelioSync {
  const HelioSync._();

  static final busy = ValueNotifier(false);

  /// Pulls the strap's history and stores it; null when it failed.
  static Future<HelioResult?> sync({HabitsController? habits, WorkoutsController? workouts}) async {
    if (!Helio.paired || busy.value) return null;
    busy.value = true;
    try {
      await _storeQueued(habits: habits, workouts: workouts);
      final data = await Helio.pull();
      if (data == null) return null;
      final result = await store(data, habits: habits, workouts: workouts);
      await Helio.commit();
      await Helio.noteSynced(result.battery);
      return result;
    } finally {
      busy.value = false;
    }
  }

  /// Stores what the stay-connected service pulled while the app was closed,
  /// oldest first; each pull goes from the queue once it is stored.
  static Future<void> _storeQueued({HabitsController? habits, WorkoutsController? workouts}) async {
    for (final q in await Helio.queued()) {
      final Object? data;
      try {
        data = jsonDecode(q.json);
      } on FormatException {
        await Helio.dropQueued([q.name]);
        continue;
      }
      if (data is Map) await store(data, habits: habits, workouts: workouts);
      await Helio.dropQueued([q.name]);
    }
  }

  static List<List<num>> _rows(Object? raw) => [
    for (final r in (raw as List? ?? const []))
      if (r is List) [for (final v in r) v as num],
  ];

  static DateTime _sec(num t) => DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000);
  static DateTime _ms(num t) => DateTime.fromMillisecondsSinceEpoch(t.toInt());

  /// The day a night belongs to: the day you woke up.
  static String _nightOf(DateTime t) => t.subtract(Duration(hours: AppClock.cutoffHour)).atMidnight.dayKey;

  /// Zepp's sport type ids, as the app's sports.
  static Sport sportOf(int type) => switch (type) {
    1 || 2 || 11 => Sport.running,
    3 || 40 || 215 => Sport.walking,
    15 || 224 || 225 => Sport.hiking,
    4 || 8 || 143 => Sport.cycling,
    6 || 7 => Sport.swimming,
    23 => Sport.rowing,
    24 || 50 || 52 || 222 || 226 => Sport.strength,
    _ => Sport.other,
  };

  @visibleForTesting
  static Future<HelioResult> store(
    Map<dynamic, dynamic> data, {
    HabitsController? habits,
    WorkoutsController? workouts,
  }) async {
    // Heart rate: the strap's per-second readings summed per minute, and
    // the per-minute activity samples where no second came.
    final hr = <int, List<num>>{};
    for (final r in _rows(data['minutes'])) {
      if (r.length >= 3 && r[2] > 0) {
        final m = r[0].toInt() ~/ 60;
        hr[m] = [m, r[2], r[2], r[2], -1];
      }
    }
    for (final r in _rows(data['hrMinutes'])) {
      if (r.length >= 4) hr[r[0].toInt()] = [r[0], r[1], r[2], r[3], -1];
    }
    for (final r in _rows(data['spot'])) {
      if (r.length >= 2) {
        final m = r[0].toInt() ~/ 60;
        hr.putIfAbsent(m, () => [m, r[1], r[1], r[1], -1]);
      }
    }
    if (hr.isNotEmpty) {
      await WearableSync.heartDaysOf(await HrMinutes.addOwn(hr.values.toList()));
    }

    // Steps, calories, distance and floors come per minute: kept by minute,
    // so a minute read again is not counted twice, and summed per day.
    final perMinute = <String, Map<int, List<num>>>{};
    void minute(DateTime t, int field, num v) {
      if (v <= 0) return;
      final m = perMinute
          .putIfAbsent(t.atMidnight.dayKey, () => {})
          .putIfAbsent(t.hour * 60 + t.minute, () => [0, 0, 0, 0]);
      m[field] = v;
    }

    for (final r in _rows(data['minutes'])) {
      if (r.length >= 2) minute(_sec(r[0]), StrapActivity.steps, r[1]);
    }
    for (final r in _rows(data['extended'])) {
      if (r.length < 5) continue;
      final t = _sec(r[0]);
      minute(t, StrapActivity.kcal, r[2]);
      minute(t, StrapActivity.cm, r[3]);
      minute(t, StrapActivity.floors, r[4]);
    }
    await StrapActivity.add(perMinute);
    // The day's steps: the higher of the strap's and what was kept (a phone
    // in the pocket may have counted more).
    final steps = <String, int>{
      for (final day in perMinute.keys)
        if (StrapActivity.on(day)?.steps case final n? when n > 0) day: n,
    };
    if (steps.isNotEmpty) {
      final kept = stepDays.all();
      await stepDays.save({
        for (final e in steps.entries)
          if (e.value > (kept[e.key] ?? 0)) e.key: e.value,
      });
    }

    // Sleep, with the strap's stages. Naps are kept apart from the night,
    // as Zepp shows them.
    final sessions = <SleepSession>[];
    final series = <String, StrapSeries>{};
    void add(String day, StrapSeries s) => series[day] = (series[day] ?? const StrapSeries()).merge(s);
    final scores = <String, int>{};
    for (final s in (data['sleep'] as List? ?? const [])) {
      if (s is! Map) continue;
      List<SleepStage> stages(Object? raw) => [
        for (final r in _rows(raw))
          if (r.length >= 3) SleepStage(_ms(r[0]), _ms(r[1]), r[2].toInt()),
      ];
      if (s['main'] == true) {
        final start = _ms(s['start'] as num);
        final end = _ms(s['end'] as num);
        if (end.isAfter(start)) {
          sessions.add(SleepSession(start: start, end: end, stages: stages(s['stages']), source: 'Helio Strap'));
          if (s['score'] case final num score) scores[_nightOf(end)] = score.toInt();
        }
      }
      final napStages = stages(s['napStages']);
      for (final n in _rows(s['naps'])) {
        if (n.length >= 2 && n[1] > n[0]) {
          final start = _ms(n[0]);
          final end = _ms(n[1]);
          // A stretch of the main sleep the strap also lists as a nap.
          if (sessions.any((m) => start.isBefore(m.end) && end.isAfter(m.start))) continue;
          add(
            start.atMidnight.dayKey,
            StrapSeries(
              naps: [
                Nap(start, end, [
                  for (final st in napStages)
                    if (!st.start.isBefore(start) && !st.end.isAfter(end))
                      (start: st.start, end: st.end, type: st.type),
                ]),
              ],
            ),
          );
        }
      }
    }
    final nights = SleepNights.fromSessions(sessions);
    await SleepNights.save(nights);

    // Blood oxygen and breathing through each night.
    final spo2 = [
      for (final r in _rows(data['spo2']))
        if (r.length >= 2) HealthSample(_sec(r[0]), r[1].toDouble()),
    ];
    final breath = [
      for (final r in _rows(data['breath']))
        if (r.length >= 2) HealthSample(_sec(r[0]), r[1].toDouble()),
    ];
    final mains = [
      for (final s in sessions)
        if (s.stages.isNotEmpty || s.inBed >= const Duration(hours: 3)) s,
    ];
    final vitals = <String, VitalsNight>{};
    for (final s in mains) {
      final v = VitalsNight.of(spo2, breath, s.start, s.end);
      if (!v.isEmpty) vitals[_nightOf(s.end)] = v;
    }
    await vitalsNights.save(vitals);

    // HRV (RMSSD; SDNN comes negative and only stands in where there is no
    // RMSSD) and resting heart rate, per day.
    final rmssd = <String, List<double>>{};
    final sdnn = <String, List<double>>{};
    for (final r in _rows(data['hrv'])) {
      if (r.length < 2) continue;
      final day = _nightOf(_sec(r[0]));
      final v = r[1].toDouble();
      (v >= 0 ? rmssd : sdnn).putIfAbsent(day, () => []).add(v.abs());
    }
    final resting = <String, int>{};
    for (final r in _rows(data['resting'])) {
      if (r.length >= 2) resting[_sec(r[0]).atMidnight.dayKey] = r[1].toInt();
    }
    double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;
    final heartDays = <String, HeartDay>{};
    final oldDays = HeartDays.all();
    for (final day in {...rmssd.keys, ...sdnn.keys, ...resting.keys}) {
      final hrv = rmssd[day] != null ? mean(rmssd[day]!) : (sdnn[day] != null ? mean(sdnn[day]!) : null);
      final old = oldDays[day];
      heartDays[day] = HeartDay(
        min: old?.min,
        avg: old?.avg,
        max: old?.max,
        resting: resting[day] ?? old?.resting,
        hrv: hrv ?? old?.hrv,
      );
    }
    await HeartDays.save(heartDays);

    // Stress, PAI, readiness, the strap's sleep score, skin temperature.
    final days = <String, StrapDay>{};
    final keptDays = strapDays.all();
    void put(String day, StrapDay d) => days[day] = (days[day] ?? keptDays[day] ?? const StrapDay()).merge(d);
    for (final r in _rows(data['pai'])) {
      if (r.length >= 3) put(_sec(r[0]).atMidnight.dayKey, StrapDay(pai: r[1].toDouble(), paiTotal: r[2].toDouble()));
    }
    for (final m in (data['readiness'] as List? ?? const [])) {
      if (m is! Map || m['score'] is! num) continue;
      put(
        _sec(m['day'] as num).atMidnight.dayKey,
        StrapDay(
          readiness: (m['score'] as num).toInt(),
          readinessHrv: (m['hrv'] as num?)?.toInt(),
          readinessResting: (m['resting'] as num?)?.toInt(),
        ),
      );
    }
    for (final e in scores.entries) {
      put(e.key, StrapDay(sleepScore: e.value));
    }
    final temps = [
      for (final r in _rows(data['temp']))
        if (r.length >= 2) (t: _sec(r[0]), v: r[1].toDouble()),
    ];
    for (final s in mains) {
      final inside = [
        for (final t in temps)
          if (!t.t.isBefore(s.start) && !t.t.isAfter(s.end)) t.v,
      ];
      if (inside.isNotEmpty) put(_nightOf(s.end), StrapDay(skin: mean(inside)));
    }
    for (final r in _rows(data['maxHr'])) {
      if (r.length >= 2) put(_sec(r[0]).atMidnight.dayKey, StrapDay(maxHr: r[1].toInt()));
    }
    await strapDays.save(days);

    // Every reading as it came, per day, for the day charts.
    int minuteOf(DateTime t) => t.hour * 60 + t.minute;
    void points(Object? raw, StrapSeries Function(DayPoint p) make, {bool abs = false}) {
      for (final r in _rows(raw)) {
        if (r.length < 2) continue;
        final t = _sec(r[0]);
        final v = r[1].toDouble();
        add(t.atMidnight.dayKey, make((minute: minuteOf(t), value: abs ? v.abs() : v)));
      }
    }

    points(data['stress'], (p) => StrapSeries(stress: [p]));
    points(data['hrv'], (p) => StrapSeries(hrv: [p]), abs: true);
    points(data['temp'], (p) => StrapSeries(skin: [p]));
    points(data['breath'], (p) => StrapSeries(breath: [p]));
    for (final r in _rows(data['spo2'])) {
      if (r.length < 2) continue;
      final t = _sec(r[0]);
      add(
        t.atMidnight.dayKey,
        StrapSeries(oxygen: [(minute: minuteOf(t), value: r[1].toDouble(), kind: r.length > 2 ? r[2].toInt() : 1)]),
      );
    }
    for (final r in _rows(data['osa'])) {
      if (r.length < 3) continue;
      // The valid time reads as seconds; a night is between half an hour and 16 hours.
      final hours = r[2] / 3600;
      // The night's figure goes with the day you woke up, as every night figure.
      final at = _sec(r[0]);
      add(
        (at.hour >= 12 ? at.addDays(1) : at).atMidnight.dayKey,
        StrapSeries(
          disturbances: (
            events: r[1].toInt(),
            perHour: hours >= 0.5 && hours <= 16 ? r[1] / hours : null,
            score: r.length > 3 && r[3] > 0 ? r[3].toInt() : null,
          ),
        ),
      );
    }
    await StrapSeriesStore.add(series);

    // HRV, blood oxygen, breathing and stress of every day these readings
    // touch, from all readings kept, not only this sync's: a sync often
    // brings just the last hours, and a re-read brings old nights.
    await DayFigures.store(series.keys);

    // The heart and sleep trackers, as Health Connect would fill them.
    if (habits != null) {
      await HealthSync.logTrackers(
        habits,
        heart: {
          for (final e in resting.entries)
            if (e.value > 0) epochDayDate(dayKeyEpoch(e.key)): e.value.toDouble(),
        },
        sleep: HealthSync.sleepByWakeDay(sessions),
        steps: {
          for (final e in steps.entries)
            if (e.value > 0) epochDayDate(dayKeyEpoch(e.key)): math.max(e.value, stepDays.all()[e.key] ?? 0).toDouble(),
        },
      );
    }

    // VO2max from the strap's workout results.
    for (final e in (data['effects'] as List? ?? const [])) {
      if (e is! Map) continue;
      final v = (e['vo2max'] as num?)?.toDouble();
      if (v == null || v < 15 || v > 90) continue;
      final at = _sec(e['t'] as num);
      await Measurements.save(
        MeasureType.vo2max,
        Measurement(id: 'helio-${at.millisecondsSinceEpoch}', at: at, value: v),
      );
    }

    // The strap's own workouts.
    var added = 0;
    if (workouts != null && habits != null) {
      added = await _workouts(data['workouts'] as List? ?? const [], habits, workouts);
    }

    return (
      minutes: hr.length,
      nights: nights.length,
      workouts: added,
      battery: (data['battery'] as num?)?.toInt(),
      failed: (data['failed'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<int> _workouts(
    List<dynamic> raw,
    HabitsController habits,
    WorkoutsController controller,
  ) async {
    var added = 0;
    for (final m in raw) {
      if (m is! Map) continue;
      final start = _sec(m['start'] as num);
      final seconds = ((m['total'] ?? m['exercise']) as num?)?.toInt() ?? 0;
      if (seconds < 60) continue;
      final end = start.add(Duration(seconds: seconds));
      final id = 'helio-${start.millisecondsSinceEpoch ~/ 1000}';
      final hr = _rows(m['hr']);
      final avg = (m['avgHr'] as num?)?.toInt();
      final max = (m['maxHr'] as num?)?.toInt();
      // A workout recorded on the phone at the same time is the same one:
      // it only gets the strap's heart rate where it had none.
      final twin = controller.workouts.where(
        (w) => w.id != id && w.start.isBefore(end) && start.isBefore(w.end),
      );
      if (twin.isNotEmpty) {
        final w = twin.first;
        if (w.avgHr == null && avg != null) {
          await controller.save(w.copyWith(avgHr: avg, maxHr: max), habits);
        }
        continue;
      }
      final known = controller.workouts.any((w) => w.id == id);
      final kcal = (m['kcal'] as num?)?.toDouble();
      final steps = (m['steps'] as num?)?.toInt();
      await controller.save(
        Workout(
          id: id,
          sport: sportOf((m['sport'] as num?)?.toInt() ?? 0),
          start: start,
          duration: Duration(seconds: seconds),
          source: WorkoutSource.health,
          healthId: id,
          app: 'Helio Strap',
          kcal: kcal != null && kcal > 0 ? kcal : null,
          steps: steps != null && steps > 0 ? steps : null,
          avgHr: avg != null && avg > 0 ? avg : null,
          maxHr: max != null && max > 0 ? max : null,
        ),
        habits,
      );
      if (hr.isNotEmpty) {
        final series = WorkoutSeries.fromHealth({'hr': hr}, start, end);
        if (!series.isEmpty) await WorkoutSeriesStore.save(id, series);
      }
      if (!known) added++;
    }
    return added;
  }
}
