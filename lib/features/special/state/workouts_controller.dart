// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';

/// Workouts and the Workout card's options. A logged workout checks off
/// every Workout habit on that day.
class WorkoutsController extends ChangeNotifier {
  WorkoutsController() {
    reload();
  }

  static const storeKey = 'lifeWorkouts';
  static const prefsKey = 'lifeWorkoutPrefs';
  static const _importDays = 14;

  List<Workout> _workouts = const [];
  WorkoutPrefs _prefs = const WorkoutPrefs();

  /// Newest first.
  List<Workout> get workouts => _workouts;
  WorkoutPrefs get prefs => _prefs;

  void reload() {
    final list = LocalStore.settingMap(storeKey)['workouts'] as List? ?? const [];
    _workouts = [
      for (final m in list)
        if (m is Map) Workout.fromMap(m),
    ]..sort((a, b) => b.start.compareTo(a.start));
    _prefs = WorkoutPrefs.fromMap(LocalStore.settingMap(prefsKey));
    notifyListeners();
    unawaited(_preload());
  }

  /// Reads the courses of the last five weeks, which the training load
  /// and the plan use.
  Future<void> _preload() async {
    final since = DateTime.now().subtract(const Duration(days: 36));
    final recent = [
      for (final w in _workouts)
        if (w.start.isAfter(since) && WorkoutSeriesStore.of(w.id) == null) w.id,
    ];
    if (recent.isEmpty) return;
    await WorkoutSeriesStore.preload(recent);
    notifyListeners();
  }

  static bool isWorkoutHabit(Habit h) => h.special == 'workout' && h.kind == HabitKind.positive && !h.isArchived;

  Map<Sport, int> get usage {
    final counts = <Sport, int>{};
    for (final w in _workouts) {
      counts[w.sport] = (counts[w.sport] ?? 0) + 1;
    }
    return counts;
  }

  /// Sports for the quick picker: most used first, hidden ones left out.
  List<Sport> get quickSports => [
    for (final s in Sport.byUse(usage))
      if (!_prefs.hidden.contains(s)) s,
  ];

  List<Workout> on(DateTime day) => [
    for (final w in _workouts)
      if (_dayOf(w).isSameDay(day)) w,
  ];

  /// Workouts in the week that contains [day].
  List<Workout> weekOf(DateTime day) {
    final start = day.atMidnight.addDays(
      -((day.weekday - Habit.weekStart) % 7),
    );
    final end = start.addDays(7);
    return [
      for (final w in _workouts)
        if (!_dayOf(w).isBefore(start) && _dayOf(w).isBefore(end)) w,
    ];
  }

  /// The course of [w]: what Health Connect has for its time (heart rate
  /// from a band works with a workout recorded elsewhere) and the minutes
  /// the strap kept, whichever covers more, with the phone's own distance
  /// and steps for recordings. Falls back to what was kept before. A
  /// workout logged afterwards takes its heart rate and steps from this.
  Future<WorkoutSeries?> loadSeries(Workout w) async {
    final kept = await WorkoutSeriesStore.load(w.id);
    // The Helio Strap's own workouts keep the strap's heart rate.
    if (w.id.startsWith('helio-') && kept != null) return kept;
    final raw = {...?await HealthConnect.workoutSeries(w.start, w.end)};
    final strap = await historyHeartRate(w.start, w.end);
    if (strap.length > (raw['hr']?.length ?? 0)) raw['hr'] = strap;
    var fresh = WorkoutSeries.fromHealth(raw, w.start, w.end);
    // A recording keeps what the phone and the strap measured; the history
    // only fills in the rest.
    final recorded = w.source == WorkoutSource.recorded;
    if (recorded && kept != null) fresh = kept.merge(fresh);
    if (fresh.isEmpty) return kept;
    await WorkoutSeriesStore.save(w.id, fresh, live: _workouts);
    // The heart rate and steps of that time, for a workout without its own.
    final hr = statsOf(fresh.hr);
    final steps = fresh.steps.lastOrNull?.v.round();
    final current = _workouts.where((x) => x.id == w.id).firstOrNull;
    if (current != null) {
      var next = current;
      if (hr.avg != null && (current.avgHr == null || !recorded)) {
        next = next.copyWith(avgHr: hr.avg!.round(), maxHr: hr.max!.round());
      }
      if (current.steps == null && steps != null && steps > 0 && w.sport.has(SportMetric.steps)) {
        next = next.copyWith(steps: steps);
      }
      if (!identical(next, current)) {
        _workouts = [for (final x in _workouts) x.id == w.id ? next : x];
        await _write();
      }
    }
    return fresh;
  }

  /// The heart rate the strap (and Health Connect, as far as it was read)
  /// kept for a time, minute by minute, as [time ms, bpm] points.
  static Future<List<List<num>>> historyHeartRate(DateTime start, DateTime end) async {
    final out = <List<num>>[];
    for (var d = start.atMidnight; !d.isAfter(end); d = d.addDays(1)) {
      await HrMinutes.load(d);
      for (final m in HrMinutes.course(d)) {
        final t = d.add(Duration(minutes: m.minute, seconds: 30));
        if (m.avg > 0 && !t.isBefore(start) && !t.isAfter(end)) {
          out.add([t.millisecondsSinceEpoch, m.avg]);
        }
      }
    }
    return out;
  }

  /// Heart rate for workouts recorded on the phone or typed in without a
  /// strap: what a watch or band wrote to Health Connect for their time.
  /// Returns how many got one.
  Future<int> fillHeartRate({int days = _importDays}) async {
    final since = DateTime.now().subtract(Duration(days: days));
    var n = 0;
    for (final w in [..._workouts]) {
      if (w.source == WorkoutSource.health ||
          w.avgHr != null ||
          w.start.isBefore(since) ||
          w.end.isAfter(DateTime.now())) {
        continue;
      }
      await loadSeries(w);
      if (_workouts.any((x) => x.id == w.id && x.avgHr != null)) n++;
    }
    return n;
  }

  static DateTime _dayOf(Workout w) => w.start.subtract(Duration(hours: AppClock.cutoffHour)).atMidnight;

  Future<void> setPrefs(WorkoutPrefs prefs) async {
    _prefs = prefs;
    notifyListeners();
    await LocalStore.writeSetting(prefsKey, prefs.toMap());
  }

  Future<void> save(Workout workout, HabitsController habits) async {
    final before = [
      for (final w in _workouts)
        if (w.id == workout.id) w,
    ];
    // A workout moved in time loses the course and heart rate found for the
    // old time; [loadSeries] looks again.
    final old = before.firstOrNull;
    if (old != null &&
        workout.source == WorkoutSource.manual &&
        (old.start != workout.start || old.duration != workout.duration) &&
        WorkoutSeriesStore.ids().contains(workout.id)) {
      await WorkoutSeriesStore.remove(workout.id);
      workout = Workout.fromMap(
        {...workout.toMap()}
          ..remove('avgHr')
          ..remove('maxHr'),
      );
    }
    _workouts = [
      for (final w in _workouts)
        if (w.id != workout.id) w,
      workout.fitted(),
    ]..sort((a, b) => b.start.compareTo(a.start));
    if (_prefs.lastSport != workout.sport) {
      _prefs = _prefs.copyWith(lastSport: workout.sport);
      await LocalStore.writeSetting(prefsKey, _prefs.toMap());
    }
    await _write();
    for (final old in before) {
      await _uncheck(habits, _dayOf(old));
    }
    await _check(habits, _dayOf(workout));
  }

  Future<void> remove(String id, HabitsController habits) async {
    final gone = [
      for (final w in _workouts)
        if (w.id == id) w,
    ];
    if (gone.isEmpty) return;
    _workouts = [
      for (final w in _workouts)
        if (w.id != id) w,
    ];
    await _write();
    await WorkoutSeriesStore.remove(id);
    await _uncheck(habits, _dayOf(gone.single));
  }

  Future<void> _check(HabitsController habits, DateTime day) async {
    for (final h in habits.habits.where(isWorkoutHabit)) {
      if (day.isBefore(h.createdAt.atMidnight)) continue;
      if (!h.completions.containsKey(day.dayKey)) {
        await habits.toggle(h.id, day);
      }
    }
  }

  Future<void> _uncheck(HabitsController habits, DateTime day) async {
    if (on(day).isNotEmpty) return;
    for (final h in habits.habits.where(isWorkoutHabit)) {
      if (h.completions.containsKey(day.dayKey)) {
        await habits.toggle(h.id, day);
      }
    }
  }

  /// Checks off Workout habits on days that already have workouts (for a
  /// habit created after the workouts were logged).
  Future<void> backfill(HabitsController habits) async {
    final days = {for (final w in _workouts) _dayOf(w)};
    for (final day in days) {
      await _check(habits, day);
    }
  }

  Future<void> _write() async {
    notifyListeners();
    await LocalStore.writeSetting(storeKey, {
      'workouts': [for (final w in _workouts) w.toMap()],
    });
  }

  Future<void>? _importing;

  /// Brings in new workouts from Health Connect.
  /// Imports Health Connect workouts of the last [days] days (14 by
  /// default). [force] imports even with automatic import turned off.
  Future<int> importFromHealth(
    HabitsController habits, {
    int days = _importDays,
    bool force = false,
  }) => (_importing ??= _import(
    habits,
    days,
    force,
  ).whenComplete(() => _importing = null)).then((_) => _lastImported);

  int _lastImported = 0;

  Future<void> _import(HabitsController habits, int days, bool force) async {
    _lastImported = 0;
    if (!force && !_prefs.autoImport) return;
    if (await HealthConnect.access([HealthKind.exercise]) != HealthAccess.granted) {
      return;
    }
    final now = DateTime.now();
    final sessions = await HealthConnect.exercise(
      AppClock.today().addDays(-days),
      now,
    );
    if (sessions == null) return;
    if (force && sessions.isNotEmpty) {
      // A history import: let the workout habits start at the oldest one.
      final first = sessions.map((s) => s.start).reduce((a, b) => a.isBefore(b) ? a : b);
      for (final h in habits.habits.where(isWorkoutHabit).toList()) {
        await habits.extendStart(h.id, first.atMidnight);
      }
    }
    final known = {
      for (final w in _workouts)
        if (w.healthId.isNotEmpty) w.healthId: w,
    };
    for (final s in sessions) {
      if (s.id.isEmpty) continue;
      if (known[s.id] case final old?) {
        // Watches often write the session first and its distance and heart
        // rate later: fill in what was missing on the first import.
        final filled = enrichFromHealth(old, s);
        if (filled != null) await save(filled, habits);
        await _keepRoute(old.id, s);
        continue;
      }
      if (_overlapsOwn(s)) continue;
      // The same activity written by two apps, e.g. the watch's own app
      // and Strava: keep the first, fill in what it lacks from the other.
      if (duplicateOf(_workouts, s) case final twin?) {
        final filled = enrichFromHealth(twin, s);
        if (filled != null) await save(filled, habits);
        await _keepRoute(twin.id, s);
        continue;
      }
      final sport = Sport.fromHealthType(s.type);
      await save(
        Workout(
          id: 'hc-${s.id}',
          sport: sport,
          start: s.start,
          duration: s.duration,
          source: WorkoutSource.health,
          healthId: s.id,
          app: s.source,
          title: s.title,
          meters: s.meters != null && s.meters! > 0 ? s.meters : null,
          steps: s.steps != null && s.steps! > 0 ? s.steps : null,
          kcal: s.kcal != null && s.kcal! > 0 ? s.kcal : null,
          avgHr: s.avgHr,
          maxHr: s.maxHr,
          elevation: _positive(s.elevation),
          laps: s.laps != null && s.laps! > 0 ? s.laps : null,
        ),
        habits,
      );
      await _keepRoute('hc-${s.id}', s);
      _lastImported++;
    }
    if (force) await backfill(habits);
  }

  /// Keeps the session's route for the map, unless the workout has one.
  Future<void> _keepRoute(String id, ExerciseSession s) async {
    if (s.route.isEmpty) return;
    final track = GpsTrack.fromHealth(s.route, s.start);
    if (track.isEmpty || await WorkoutSeriesStore.track(id) != null) return;
    await WorkoutSeriesStore.saveTrack(id, track);
  }

  static double? _positive(double? v) => v != null && v > 0 ? v : null;

  /// [old], an imported workout, with what [s] now knows and it lacked: the
  /// sport, title, distance, energy, steps, heart rate, climb and laps. Null
  /// when nothing changes. What the user typed in stays.
  static Workout? enrichFromHealth(Workout old, ExerciseSession s) {
    if (old.source != WorkoutSource.health) return null;
    final sport = Sport.fromHealthType(s.type);
    final next = old.copyWith(
      sport: old.sport == Sport.other ? sport : null,
      app: old.app.isEmpty && old.healthId == s.id && s.source.isNotEmpty ? s.source : null,
      title: old.title.isEmpty && s.title.isNotEmpty ? s.title : null,
      duration: old.duration == Duration.zero && s.duration > Duration.zero ? s.duration : null,
      meters: old.meters == null ? _positive(s.meters) : null,
      kcal: old.kcal == null ? _positive(s.kcal) : null,
      steps: old.steps == null && (s.steps ?? 0) > 0 ? s.steps : null,
      avgHr: old.avgHr ?? s.avgHr,
      maxHr: old.maxHr ?? s.maxHr,
      elevation: old.elevation == null ? _positive(s.elevation) : null,
      laps: old.laps == null && (s.laps ?? 0) > 0 ? s.laps : null,
    );
    return next.sport == old.sport &&
            next.app == old.app &&
            next.title == old.title &&
            next.duration == old.duration &&
            next.meters == old.meters &&
            next.kcal == old.kcal &&
            next.steps == old.steps &&
            next.avgHr == old.avgHr &&
            next.maxHr == old.maxHr &&
            next.elevation == old.elevation &&
            next.laps == old.laps
        ? null
        : next;
  }

  /// An imported workout from another app that is the same activity as
  /// [s]: the sports agree and the two overlap for most of the shorter one.
  static Workout? duplicateOf(Iterable<Workout> workouts, ExerciseSession s) {
    final sport = Sport.fromHealthType(s.type);
    for (final w in workouts) {
      if (w.source != WorkoutSource.health || w.healthId == s.id) continue;
      if (w.sport != sport && w.sport != Sport.other && sport != Sport.other) {
        continue;
      }
      final from = w.start.isAfter(s.start) ? w.start : s.start;
      final to = w.end.isBefore(s.end) ? w.end : s.end;
      final shared = to.difference(from);
      final shorter = w.duration < s.duration ? w.duration : s.duration;
      if (shorter <= Duration.zero || shared <= Duration.zero) continue;
      if (shared.inSeconds >= shorter.inSeconds * 0.6) return w;
    }
    return null;
  }

  /// A workout recorded in the app that the watch also recorded: keep ours.
  bool _overlapsOwn(ExerciseSession s) => _workouts.any(
    (w) =>
        w.source != WorkoutSource.health &&
        w.start.isBefore(s.end) &&
        s.start.isBefore(w.end) &&
        Sport.fromHealthType(s.type) == w.sport,
  );
}
