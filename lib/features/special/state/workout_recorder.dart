// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:its_mai_life/services/debug_export.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/features/special/data/run_modes.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_alerts.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Live numbers of a running recording.
class RecordingState {
  const RecordingState({
    this.running = false,
    this.paused = false,
    this.pauses = const [],
    this.elapsed = Duration.zero,
    this.meters = 0,
    this.elevation = 0,
    this.steps = 0,
    this.gpsFix = false,
    this.accuracy = 0,
    this.start,
    this.sensor,
    this.sensorSeries = const {},
    this.track = const [],
    this.baro = const [],
    this.stepLog = const [],
  });

  /// What the phone recorded natively; filled when the recording stops.
  /// See [phoneCourse].
  final List<double> track;
  final List<double> baro;
  final List<double> stepLog;

  /// The heart rate sensor, while one is paired for the recording.
  final SensorState? sensor;

  /// What the sensor recorded; filled when the recording stops.
  final Map<dynamic, dynamic> sensorSeries;

  final bool running;

  /// Paused: time, distance and steps stand still.
  final bool paused;

  /// The pauses as seconds since the start: from, to, from, to, ...;
  /// filled when the recording stops.
  final List<double> pauses;

  /// Time without the pauses.
  final Duration elapsed;
  final double meters;
  final double elevation;
  final int steps;
  final bool gpsFix;
  final double accuracy;
  final DateTime? start;

  factory RecordingState.fromMap(Map<dynamic, dynamic> map) {
    final start = (map['start'] as num?)?.toInt() ?? 0;
    return RecordingState(
      running: map['running'] == true,
      paused: map['paused'] == true,
      pauses: _doubles(map['pauses']),
      elapsed: Duration(seconds: (map['seconds'] as num?)?.toInt() ?? 0),
      meters: (map['meters'] as num?)?.toDouble() ?? 0,
      elevation: (map['elevation'] as num?)?.toDouble() ?? 0,
      steps: (map['steps'] as num?)?.toInt() ?? 0,
      gpsFix: map['fix'] == true,
      accuracy: (map['accuracy'] as num?)?.toDouble() ?? 0,
      start: start > 0 ? DateTime.fromMillisecondsSinceEpoch(start) : null,
      sensor: map['sensor'] is Map ? SensorState.fromMap(map['sensor'] as Map) : null,
      sensorSeries: map['sensorSeries'] is Map ? map['sensorSeries'] as Map : const {},
      track: _doubles(map['track']),
      baro: _doubles(map['baro']),
      stepLog: _doubles(map['stepLog']),
    );
  }

  static List<double> _doubles(Object? raw) => raw is List
      ? [
          for (final v in raw)
            if (v is num) v.toDouble(),
        ]
      : const [];
}

/// Takes the pauses ([from, to] pairs in seconds since the start, flat)
/// out of a time line: points inside a pause go, later ones move up by
/// the pause time before them.
double? withoutPauses(double t, List<double> pauses) {
  var shift = 0.0;
  for (var i = 0; i + 1 < pauses.length; i += 2) {
    final from = pauses[i];
    final to = pauses[i + 1];
    if (t < from) break;
    if (t < to) return null;
    shift += to - from;
  }
  return t - shift;
}

List<Pt> cutPauses(List<Pt> list, List<double> pauses) => pauses.isEmpty
    ? list
    : [
        for (final p in list)
          if (withoutPauses(p.t, pauses) case final t?) Pt(t, p.v),
      ];

/// [flat] holds records of [fields] values, the first the time.
List<double> cutPausesFlat(List<double> flat, int fields, List<double> pauses) {
  if (pauses.isEmpty) return flat;
  final out = <double>[];
  for (var i = 0; i + fields <= flat.length; i += fields) {
    final t = withoutPauses(flat[i], pauses);
    if (t == null) continue;
    out
      ..add(t)
      ..addAll(flat.sublist(i + 1, i + fields));
  }
  return out;
}

WorkoutSeries cutSeriesPauses(WorkoutSeries s, List<double> pauses) => pauses.isEmpty
    ? s
    : WorkoutSeries(
        hr: cutPauses(s.hr, pauses),
        rr: cutPauses(s.rr, pauses),
        speed: cutPauses(s.speed, pauses),
        cadence: cutPauses(s.cadence, pauses),
        bikeCadence: cutPauses(s.bikeCadence, pauses),
        power: cutPauses(s.power, pauses),
        spo2: cutPauses(s.spo2, pauses),
        distance: cutPauses(s.distance, pauses),
        steps: cutPauses(s.steps, pauses),
        elevation: cutPauses(s.elevation, pauses),
        altitude: cutPauses(s.altitude, pauses),
      );

/// The sensor's recording as a course: heart rate, beat intervals, speed
/// and cadence, by seconds since the start.
WorkoutSeries sensorCourse(Map<dynamic, dynamic> raw) {
  List<Pt> read(String key, {bool keepAll = false}) {
    final list = raw[key];
    if (list is! List) return const [];
    final pts = [
      for (final p in list)
        if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
          Pt((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    ];
    if (keepAll) return pts.length > 20000 ? pts.sublist(pts.length - 20000) : pts;
    return downsample(pts);
  }

  return WorkoutSeries(
    hr: read('hr').where((p) => p.v > 0).toList(),
    rr: read('rr', keepAll: true),
    speed: read('speed').where((p) => p.v >= 0).toList(),
    cadence: read('cadence').where((p) => p.v > 0).toList(),
    bikeCadence: read('bikeCadence').where((p) => p.v > 0).toList(),
  );
}

/// Starts and stops a recording in the native WorkoutService. Without the
/// native side (desktop, tests) it falls back to a plain timer.
class WorkoutRecorder extends ChangeNotifier {
  WorkoutRecorder() {
    unawaited(_restore());
  }

  static const _channel = MethodChannel('itsmai/workout');
  static const _storeKey = 'lifeWorkoutRecording';

  Sport? _sport;
  RecordingState _state = const RecordingState();
  Timer? _ticker;
  DateTime? _fallbackStart;
  bool _native = Platform.isAndroid;

  /// The course so far: distance, steps and climb every few seconds.
  final _distance = <Pt>[];
  final _steps = <Pt>[];
  final _climb = <Pt>[];
  double _lastSample = -1;
  double _lastSaved = 0;

  Sport? get sport => _sport;
  RecordingState get state => _state;
  bool get isRecording => _sport != null;
  bool get isPaused => _state.paused;

  /// The guided run being followed, with the heart rates it counts from.
  ({RunMode mode, List<RunPhase> plan, int maxHr, int restHr, String title})? _coach;
  ({RunMode mode, List<RunPhase> plan, int maxHr, int restHr, String title})? get coach => _coach;
  int _coachOption = 0;

  /// Without the native side: when the pause began, the pauses so far
  /// and their total.
  DateTime? _pausedAt;
  final _pauses = <double>[];
  Duration _pausedTotal = Duration.zero;

  /// Stops the clock, distance and steps until [resume].
  static const _alertsKey = 'lifeWorkoutAlerts';
  WorkoutAlerts _alerts = const WorkoutAlerts();

  /// The alerts of this workout.
  WorkoutAlerts get alerts => _alerts;

  /// The alerts last chosen, values and all, to start the sheet from.
  WorkoutAlerts get lastAlerts => WorkoutAlerts.fromMap(LocalStore.settingMap(_alertsKey));

  /// Sets the alerts of the running workout; the phone checks them with the
  /// screen off.
  Future<void> setAlerts(WorkoutAlerts a) async {
    _alerts = a;
    notifyListeners();
    if (_native) {
      try {
        await _channel.invokeMethod<bool>('alerts', a.toNative());
      } on MissingPluginException {
        // Not on this platform.
      } on PlatformException {
        // The workout goes on without.
      }
    }
    await LocalStore.writeSetting(_alertsKey, a.toMap());
    if (isRecording) {
      await LocalStore.writeSetting(_storeKey, {...LocalStore.settingMap(_storeKey), 'alerts': a.toMap()});
    }
  }

  Future<void> pause() => _setPaused(true);

  Future<void> resume() => _setPaused(false);

  Future<void> _setPaused(bool on) async {
    if (!isRecording || isPaused == on) return;
    if (_native) {
      try {
        final map = await _channel.invokeMethod<Map<dynamic, dynamic>>(on ? 'pause' : 'resume');
        if (map != null) {
          _state = RecordingState.fromMap(map);
          notifyListeners();
          return;
        }
      } on MissingPluginException {
        _native = false;
      } on PlatformException {
        return;
      }
    }
    final start = _fallbackStart;
    if (start == null) return;
    final now = DateTime.now();
    if (on) {
      _pausedAt = now;
    } else if (_pausedAt case final at?) {
      _pauses
        ..add(at.difference(start).inMilliseconds / 1000)
        ..add(now.difference(start).inMilliseconds / 1000);
      _pausedTotal += now.difference(at);
      _pausedAt = null;
    }
    await _poll();
  }

  Map<String, Object> get _coachMap => switch (_coach) {
    final c? => {
      'mode': c.mode.name,
      'option': _coachOption,
      'maxHr': c.maxHr,
      'restHr': c.restHr,
      'modeTitle': c.title,
    },
    null => const {},
  };

  Future<void> _restore() async {
    final map = LocalStore.settingMap(_storeKey);
    final name = map['sport'] as String?;
    if (name == null) return;
    _sport = Sport.byName(name);
    final mode = RunMode.values.asNameMap()[map['mode']];
    if (mode != null && mode != RunMode.free) {
      _coach = (
        mode: mode,
        plan: phasesOf(mode, _coachOption = (map['option'] as num?)?.toInt() ?? defaultOption(mode)),
        maxHr: (map['maxHr'] as num?)?.toInt() ?? 190,
        restHr: (map['restHr'] as num?)?.toInt() ?? 0,
        title: '${map['modeTitle'] ?? ''}',
      );
    }
    _fallbackStart = DateTime.tryParse('${map['start'] ?? ''}');
    if (map['alerts'] case final Map<dynamic, dynamic> a) _alerts = WorkoutAlerts.fromMap(a);
    if (map['series'] case final Map<dynamic, dynamic> saved) {
      final s = WorkoutSeries.fromMap(saved);
      _distance.addAll(s.distance);
      _steps.addAll(s.steps);
      _climb.addAll(s.elevation);
      if (_distance.isNotEmpty) _lastSample = _distance.last.t;
    }
    await _poll();
    if (_native && !_state.running) {
      // The phone restarted or the service was killed: keep what we know.
      _native = false;
    }
    _tick();
  }

  Future<bool> askPermissions({required bool gps, required bool steps}) async {
    if (!_native) return true;
    try {
      return await _channel.invokeMethod<bool>(
            'permissions',
            {'gps': gps, 'steps': steps},
          ) ??
          false;
    } on MissingPluginException {
      _native = false;
      return true;
    } on PlatformException {
      return false;
    }
  }

  Future<void> start(
    Sport sport, {
    required String title,
    required bool gps,
    required bool steps,
    bool keepScreenOn = false,
    String? sensor,
    ({String address, String key})? helio,
    ({RunMode mode, int option, int maxHr, int restHr, String title})? guide,
  }) async {
    if (isRecording) return;
    _sport = sport;
    _coachOption = guide?.option ?? 0;
    _alerts = const WorkoutAlerts();
    final plan = guide == null ? const <RunPhase>[] : phasesOf(guide.mode, guide.option);
    _coach = guide == null || guide.mode == RunMode.free
        ? null
        : (mode: guide.mode, plan: plan, maxHr: guide.maxHr, restHr: guide.restHr, title: guide.title);
    _fallbackStart = DateTime.now();
    _resetCourse();
    await LocalStore.writeSetting(_storeKey, {
      'sport': sport.name,
      'start': _fallbackStart!.toIso8601String(),
      ..._coachMap,
    });
    if (_native) {
      try {
        final ok = await _channel.invokeMethod<bool>('start', {
          'title': title,
          'gps': gps && sport.gps,
          'steps': steps && sport.has(SportMetric.steps),
          'sensor': ?sensor,
          'helioAddress': ?helio?.address,
          'helioKey': ?helio?.key,
          // The strap runs a workout of its own alongside.
          if (helio != null) 'helioSport': helioSportOf(sport),
          if (_coach case final c?) 'coach': coachPlan(c.plan, c.maxHr, c.restHr),
        });
        if (ok != true) _native = false;
      } on MissingPluginException {
        _native = false;
      } on PlatformException {
        _native = false;
      }
    }
    if (keepScreenOn) unawaited(_wake(true));
    _tick();
    notifyListeners();
  }

  /// Stops and returns a workout prefilled with the recorded numbers.
  Future<Workout?> stop() async {
    final sport = _sport;
    if (sport == null) return null;
    var state = _state;
    if (_native) {
      try {
        final map = await _channel.invokeMethod<Map<dynamic, dynamic>>('stop');
        if (map != null) state = RecordingState.fromMap(map);
      } on MissingPluginException {
        // Fallback timer below.
      } on PlatformException {
        // Keep the last state.
      }
    }
    if (!_native && _pausedAt != null) await _setPaused(false);
    final start = state.start ?? _fallbackStart ?? DateTime.now();
    final pauses = state.pauses.isNotEmpty ? state.pauses : List<double>.of(_pauses);
    final elapsed = state.elapsed > Duration.zero ? state.elapsed : DateTime.now().difference(start) - _pausedTotal;
    _sample(state, force: true);
    unawaited(
      DebugExport.keepRecording(start, {
        'sport': sport.name,
        'elapsedS': elapsed.inSeconds,
        'pauses': pauses,
        'elevationLive': state.elevation,
        'track': [for (final v in state.track) v.isNaN ? null : v],
        'trackFields': 't,lat,lon,alt,m,acc',
        'baro': state.baro,
        'steps': state.stepLog,
        'sensor': {for (final e in state.sensorSeries.entries) '${e.key}': e.value},
      }),
    );
    final phone = phoneCourse(
      track: cutPausesFlat(state.track, 6, pauses),
      baro: cutPausesFlat(state.baro, 2, pauses),
      steps: cutPausesFlat(state.stepLog, 2, pauses),
    );
    final gps = phone.course.distance.isNotEmpty;
    var fromSensor = cutSeriesPauses(sensorCourse(state.sensorSeries), pauses);
    if (gps) {
      // GPS distance beats a strap's estimated running speed.
      fromSensor = WorkoutSeries(
        hr: fromSensor.hr,
        rr: fromSensor.rr,
        cadence: fromSensor.cadence,
        bikeCadence: fromSensor.bikeCadence,
      );
    }
    // The sensor's heart rate, beats and cadence with the phone's distance,
    // steps and climb: the native track, else what the app sampled.
    final course = fromSensor.merge(phone.course).merge(_course);
    final hrStats = statsOf(fromSensor.hr);
    final energy = (state.sensorSeries['energyKj'] as num?)?.toDouble();
    final rscMeters = (state.sensorSeries['rscMeters'] as num?)?.toDouble();
    final meters = state.meters > 0
        ? state.meters
        : rscMeters != null && rscMeters > 0
        ? rscMeters
        : null;
    final coachTitle = _coach?.title ?? '';
    _coach = null;
    _resetCourse();
    _pauses.clear();
    _pausedAt = null;
    _pausedTotal = Duration.zero;
    _ticker?.cancel();
    _ticker = null;
    _sport = null;
    _state = const RecordingState();
    _alerts = const WorkoutAlerts();
    _native = Platform.isAndroid;
    await LocalStore.writeSetting(_storeKey, <String, dynamic>{});
    unawaited(_wake(false));
    notifyListeners();
    final workout = Workout(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      sport: sport,
      start: start,
      duration: elapsed,
      source: WorkoutSource.recorded,
      title: coachTitle,
      meters: meters,
      elevation: (phone.climb ?? state.elevation) > 0 ? phone.climb ?? state.elevation : null,
      steps: state.steps > 0 ? state.steps : null,
      avgHr: hrStats.avg?.round(),
      maxHr: hrStats.max?.round(),
      // Energy the strap measured, kJ to kcal.
      kcal: energy != null && energy > 0 ? energy / 4.184 : null,
    );
    if (!course.isEmpty) await WorkoutSeriesStore.save(workout.id, course);
    await WorkoutSeriesStore.saveTrack(workout.id, phone.track);
    return workout;
  }

  WorkoutSeries get _course => WorkoutSeries(
    distance: _distance.any((p) => p.v > 0) ? downsample(_distance) : const [],
    steps: _steps.any((p) => p.v > 0) ? downsample(_steps) : const [],
    elevation: _climb.any((p) => p.v > 0) ? downsample(_climb) : const [],
  );

  void _resetCourse() {
    _distance.clear();
    _steps.clear();
    _climb.clear();
    _lastSample = -1;
    _lastSaved = 0;
  }

  /// Notes the numbers every five seconds and keeps them every half
  /// minute, so a restart of the app loses little.
  void _sample(RecordingState state, {bool force = false}) {
    if (!state.running && !force) return;
    final t = state.elapsed.inSeconds.toDouble();
    if (!force && t - _lastSample < 5) return;
    if (t <= _lastSample) return;
    _lastSample = t;
    _distance.add(Pt(t, state.meters));
    _steps.add(Pt(t, state.steps.toDouble()));
    _climb.add(Pt(t, state.elevation));
    if (force || t - _lastSaved < 30 || _sport == null) return;
    _lastSaved = t;
    unawaited(
      LocalStore.writeSetting(_storeKey, {
        'sport': _sport!.name,
        'start': _fallbackStart?.toIso8601String(),
        'series': _course.toMap(),
        ..._coachMap,
      }),
    );
  }

  /// Throws the recording away.
  Future<void> discard() async {
    await stop();
  }

  void _tick() {
    _ticker?.cancel();
    if (!isRecording) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  Future<void> _poll() async {
    if (_native) {
      try {
        final map = await _channel.invokeMethod<Map<dynamic, dynamic>>('state');
        if (map != null) {
          _state = RecordingState.fromMap(map);
          _sample(_state);
          notifyListeners();
          return;
        }
      } on MissingPluginException {
        _native = false;
      } on PlatformException {
        // Fall through to the timer.
      }
    }
    final start = _fallbackStart;
    if (start == null) return;
    final now = DateTime.now();
    _state = RecordingState(
      running: true,
      paused: _pausedAt != null,
      elapsed: now.difference(start) - _pausedTotal - (_pausedAt == null ? Duration.zero : now.difference(_pausedAt!)),
      start: start,
    );
    notifyListeners();
  }

  Future<void> _wake(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (_) {}
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}

/// The Helio Strap's sport id (Zepp's) for [sport], as unstrap's SportTypes lists them.
int helioSportOf(Sport sport) => switch (sport) {
  Sport.running => 1,
  Sport.walking => 3,
  Sport.cycling => 4,
  Sport.swimming => 6,
  Sport.hiking => 15,
  Sport.rowing => 23,
  Sport.strength => 52,
  _ => 24,
};
