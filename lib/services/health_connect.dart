// its mAI life: sleep, heart rate and workouts from Health Connect.
// SPDX-License-Identifier: GPL-3.0-only
//
// Health Connect collects data from watches and bands (Gadgetbridge, Fitbit,
// Garmin, Samsung Health, …). Each kind is asked for only when the user
// turns on a tracker that needs it.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:its_mai_life/services/health_steps.dart';

enum HealthKind { steps, sleep, heart, exercise }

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
    );
  }
}

DateTime _time(Object? v) =>
    DateTime.fromMillisecondsSinceEpoch((v as num?)?.toInt() ?? 0);

class HealthConnect {
  const HealthConnect._();

  static const _channel = MethodChannel('streak/health');

  static List<String> _names(Iterable<HealthKind> kinds) =>
      [for (final k in kinds) k.name];

  /// Stands in for the platform's answer in tests.
  @visibleForTesting
  static HealthAccess? debugAccess;

  static Future<HealthAccess> access(Iterable<HealthKind> kinds) async {
    if (debugAccess case final access?) return access;
    if (!Platform.isAndroid) return HealthAccess.unsupported;
    try {
      final status = await _channel
          .invokeMethod<String>('status', {'kinds': _names(kinds)});
      return HealthAccess.values.asNameMap()[status] ??
          HealthAccess.unsupported;
    } on PlatformException {
      return HealthAccess.unsupported;
    } on MissingPluginException {
      return HealthAccess.unsupported;
    }
  }

  static Future<bool> request(Iterable<HealthKind> kinds) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel
              .invokeMethod<bool>('request', {'kinds': _names(kinds)}) ??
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
    if (!Platform.isAndroid) return null;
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
}
