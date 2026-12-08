// its mAI life: sleep, heart rate and workouts from Health Connect.
// SPDX-License-Identifier: GPL-3.0-only
//
// Health Connect collects data from watches and bands (Gadgetbridge, Fitbit,
// Garmin, Samsung Health, …). Each kind is asked for only when the user
// turns on a tracker that needs it.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/services/health_steps.dart';

enum HealthKind {
  steps,
  sleep,
  heart,
  exercise,

  /// Active energy, distance and floors.
  activity,

  /// Weight and body fat.
  body,

  /// Blood oxygen and breathing rate.
  vitals,

  /// VO2 max.
  fitness,
  temperature,
  glucose,
}

/// A point reading from Health Connect.
class HealthSample {
  const HealthSample(this.time, this.value, {this.meal = 0});

  final DateTime time;
  final double value;

  /// Blood glucose only: 1 general, 2 fasting, 3 before, 4 after a meal.
  final int meal;
}

/// One day's movement besides steps.
class ActivityDay {
  const ActivityDay({this.kcal, this.meters, this.floors});

  final double? kcal;
  final double? meters;
  final double? floors;

  bool get isEmpty => kcal == null && meters == null && floors == null;

  Map<String, num> toMap() => {
    if (kcal != null) 'kcal': kcal!,
    if (meters != null) 'm': meters!,
    if (floors != null) 'floors': floors!,
  };

  factory ActivityDay.fromMap(Map<dynamic, dynamic> m) => ActivityDay(
    kcal: (m['kcal'] as num?)?.toDouble(),
    meters: (m['m'] as num? ?? m['meters'] as num?)?.toDouble(),
    floors: (m['floors'] as num?)?.toDouble(),
  );
}

/// Health Connect sleep stage types.
class SleepStage {
  const SleepStage(this.start, this.end, this.type);

  final DateTime start;
  final DateTime end;
  final int type;

  static const awake = 1;
  static const sleeping = 2;
  static const outOfBed = 3;
  static const light = 4;
  static const deep = 5;
  static const rem = 6;
  static const awakeInBed = 7;

  bool get isAwake => type == awake || type == outOfBed || type == awakeInBed;
  Duration get duration => end.difference(start);
}

class SleepSession {
  const SleepSession({
    required this.start,
    required this.end,
    this.stages = const [],
    this.source = '',
  });

  final DateTime start;
  final DateTime end;
  final List<SleepStage> stages;
  final String source;

  Duration get inBed => end.difference(start);

  /// Time asleep: the stages minus awake time, or the whole session when
  /// the source records no stages.
  Duration get asleep {
    if (stages.isEmpty) return inBed;
    var total = Duration.zero;
    for (final s in stages) {
      if (!s.isAwake) total += s.duration;
    }
    return total;
  }

  Duration stage(int type) {
    var total = Duration.zero;
    for (final s in stages) {
      if (s.type == type) total += s.duration;
    }
    return total;
  }

  factory SleepSession.fromMap(Map<dynamic, dynamic> map) => SleepSession(
    start: _time(map['start']),
    end: _time(map['end']),
    source: '${map['source'] ?? ''}',
    stages: [
      for (final s in (map['stages'] as List? ?? const []))
        if (s is Map)
          SleepStage(
            _time(s['start']),
            _time(s['end']),
            (s['type'] as num?)?.toInt() ?? 0,
          ),
    ],
  );
}

class HeartSummary {
  const HeartSummary({this.avg, this.min, this.max, this.resting});

  final int? avg;
  final int? min;
  final int? max;
  final int? resting;

  bool get isEmpty => avg == null && resting == null;

  factory HeartSummary.fromMap(Map<dynamic, dynamic> map) => HeartSummary(
    avg: (map['avg'] as num?)?.toInt(),
    min: (map['min'] as num?)?.toInt(),
    max: (map['max'] as num?)?.toInt(),
    resting: (map['resting'] as num?)?.toInt(),
  );
}

/// A workout recorded by a watch, band or another app.
class ExerciseSession {
  const ExerciseSession({
    required this.id,
    required this.start,
    required this.end,
    required this.type,
    this.title = '',
    this.source = '',
    this.meters,
    this.kcal,
    this.steps,
    this.avgHr,
    this.maxHr,
    this.elevation,
    this.laps,
    this.route = const [],
    this.hasRoute = false,
  });

  final String id;
  final DateTime start;
  final DateTime end;

  /// Health Connect exercise type (ExerciseSessionType constants).
  final int type;
  final String title;
  final String source;
  final double? meters;
  final double? kcal;
  final int? steps;
  final int? avgHr;
  final int? maxHr;
  final double? elevation;
  final int? laps;

  /// The route as flat [ms, latitude, longitude, …], when Health Connect
  /// let the app read it.
  final List<double> route;

  /// Whether the session has a route at all, readable or not.
  final bool hasRoute;

  Duration get duration => end.difference(start);

  factory ExerciseSession.fromMap(Map<dynamic, dynamic> map) {
    final total = (map['kcal'] as num?)?.toDouble();
    final active = (map['activeKcal'] as num?)?.toDouble();
    return ExerciseSession(
      id: '${map['id'] ?? ''}',
      start: _time(map['start']),
      end: _time(map['end']),
      type: (map['type'] as num?)?.toInt() ?? 0,
      title: '${map['title'] ?? ''}',
      source: '${map['source'] ?? ''}',
      meters: (map['meters'] as num?)?.toDouble(),
      kcal: (total != null && total > 0) ? total : active,
      steps: (map['steps'] as num?)?.toInt(),
      avgHr: (map['avgHr'] as num?)?.toInt(),
      maxHr: (map['maxHr'] as num?)?.toInt(),
      elevation: (map['elevation'] as num?)?.toDouble(),
      laps: (map['laps'] as num?)?.toInt(),
      route: [
        for (final v in (map['route'] as List? ?? const []))
          if (v is num) v.toDouble(),
      ],
      hasRoute: map['hasRoute'] == true,
    );
  }
}

DateTime _time(Object? v) =>
    DateTime.fromMillisecondsSinceEpoch((v as num?)?.toInt() ?? 0);

class HealthConnect {
  const HealthConnect._();

  static const _channel = MethodChannel('streak/health');

  static List<String> _names(Iterable<HealthKind> kinds) => [
    for (final k in kinds) k.name,
  ];

  /// Stands in for the platform's answer in tests.
  @visibleForTesting
  static HealthAccess? debugAccess;

  static const enabledKey = 'lifeHealthOn';

  /// Whether the app reads from Health Connect at all. Off, every read
  /// comes back empty and access reads as not allowed, whatever Health
  /// Connect itself still allows.
  static bool get enabled => LocalStore.setting<bool>(enabledKey, true);

  /// Turns reading on or off. Off with [revoke] also gives the permissions
  /// back to Health Connect; Android takes them once the app is closed.
  static Future<void> setEnabled(bool on, {bool revoke = false}) async {
    await LocalStore.writeSetting(enabledKey, on);
    if (!on && revoke && Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('revoke');
      } on PlatformException {
        return;
      } on MissingPluginException {
        return;
      }
    }
  }

  /// Opens Health Connect's page for this app.
  static Future<bool> openSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openSettings') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<HealthAccess> access(Iterable<HealthKind> kinds) async {
    if (!enabled) return HealthAccess.denied;
    return allowed(kinds);
  }

  /// What Health Connect itself allows, even while the app's switch is off.
  static Future<HealthAccess> allowed(Iterable<HealthKind> kinds) async {
    if (debugAccess case final access?) return access;
    if (!Platform.isAndroid) return HealthAccess.unsupported;
    try {
      final status = await _channel.invokeMethod<String>('status', {
        'kinds': _names(kinds),
      });
      return HealthAccess.values.asNameMap()[status] ??
          HealthAccess.unsupported;
    } on PlatformException {
      return HealthAccess.unsupported;
    } on MissingPluginException {
      return HealthAccess.unsupported;
    }
  }

  /// Asks for [kinds]; asking turns reading back on.
  static Future<bool> request(Iterable<HealthKind> kinds) async {
    if (!enabled) await setEnabled(true);
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('request', {
            'kinds': _names(kinds),
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<T?> _read<T>(
    String method,
    DateTime start,
    DateTime end,
  ) async {
    if (!Platform.isAndroid || !enabled) return null;
    try {
      return await _channel.invokeMethod<T>(method, {
        'start': start.millisecondsSinceEpoch,
        'end': end.millisecondsSinceEpoch,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<List<SleepSession>?> sleep(DateTime start, DateTime end) async {
    final list = await _read<List<dynamic>>('readSleep', start, end);
    if (list == null) return null;
    return [
      for (final m in list)
        if (m is Map) SleepSession.fromMap(m),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  static Future<HeartSummary?> heart(DateTime start, DateTime end) async {
    final map = await _read<Map<dynamic, dynamic>>('readHeart', start, end);
    return map == null ? null : HeartSummary.fromMap(map);
  }

  /// Every heart rate sample in the range as a flat [time ms, bpm, ...]
  /// list; null without access.
  static Future<List<num>?> heartSamples(DateTime start, DateTime end) async {
    final list = await _read<List<dynamic>>('readHeartSamples', start, end);
    return list?.whereType<num>().toList();
  }

  /// Mean heart rate variability (RMSSD, ms) of the readings in the range,
  /// or null without any.
  static Future<double?> hrv(DateTime start, DateTime end) async {
    final list = await _read<List<dynamic>>('readHrv', start, end);
    final values = [
      for (final m in list ?? const [])
        if (m is Map && m['ms'] is num && (m['ms'] as num) > 0)
          (m['ms'] as num).toDouble(),
    ];
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  static Future<List<ExerciseSession>?> exercise(
    DateTime start,
    DateTime end,
  ) async {
    final list = await _read<List<dynamic>>('readExercise', start, end);
    if (list == null) return null;
    return [
      for (final m in list)
        if (m is Map) ExerciseSession.fromMap(m),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  /// One workout's route, asking the user first when another app wrote
  /// it: flat [ms, latitude, longitude, …], or null.
  static Future<List<double>?> route(String sessionId) async {
    if (!Platform.isAndroid || !enabled) return null;
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('requestRoute', {'id': sessionId});
      return [
        for (final v in list ?? const [])
          if (v is num) v.toDouble(),
      ];
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Point readings of one type: weight, bodyFat, spo2, respiration,
  /// vo2max, temperature or glucose. Null without access.
  static Future<List<HealthSample>?> samples(
    String type,
    DateTime start,
    DateTime end,
  ) async {
    if (!Platform.isAndroid || !enabled) return null;
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('readSamples', {
        'type': type,
        'start': start.millisecondsSinceEpoch,
        'end': end.millisecondsSinceEpoch,
      });
      if (list == null) return null;
      return [
        for (final m in list)
          if (m is Map && m['value'] is num)
            HealthSample(
              _time(m['time']),
              (m['value'] as num).toDouble(),
              meal: (m['meal'] as num?)?.toInt() ?? 0,
            ),
      ]..sort((a, b) => a.time.compareTo(b.time));
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Active energy, distance and floors for each day from [first].
  /// The course of a workout: raw [time, value] points and [start, end,
  /// value] intervals by kind (hr, speed, cadence, bikeCadence, power, spo2,
  /// steps, distance). Null without Health Connect.
  static Future<Map<String, List<List<num>>>?> workoutSeries(
    DateTime start,
    DateTime end,
  ) async {
    if (!Platform.isAndroid || !enabled) return null;
    try {
      final map = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'readWorkoutSeries',
        {
          'start': start.millisecondsSinceEpoch,
          'end': end.millisecondsSinceEpoch,
        },
      );
      if (map == null) return null;
      return {
        for (final e in map.entries)
          if (e.value is List)
            '${e.key}': [
              for (final p in e.value as List)
                if (p is List && p.every((x) => x is num)) p.cast<num>(),
            ],
      };
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<List<ActivityDay>?> activity(DateTime first, int days) async {
    if (!Platform.isAndroid || !enabled) return null;
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('readActivity', {
        'ranges': [
          for (var i = 0; i < days; i++)
            [
              DateTime(
                first.year,
                first.month,
                first.day + i,
              ).millisecondsSinceEpoch,
              DateTime(
                first.year,
                first.month,
                first.day + i + 1,
              ).millisecondsSinceEpoch,
            ],
        ],
      });
      if (list == null) return null;
      return [
        for (final m in list)
          m is Map ? ActivityDay.fromMap(m) : const ActivityDay(),
      ];
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
