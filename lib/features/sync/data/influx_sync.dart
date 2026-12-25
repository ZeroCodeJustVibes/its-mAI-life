// its mAI life: a continuous sync of everything into InfluxDB (2.x, or 3.x
// through its v2 write API): habits per day, every logged measurement (smart
// trackers, drinks, meals, medication, symptoms, weight…), the health days,
// nights and vitals, the strap's day figures and its readings by the minute,
// heart rate by the minute, steps and workouts. Line protocol over
// /api/v2/write; points are keyed by measurement, tags and time, so sending a
// day again overwrites it and nothing doubles. While the app runs, changes go
// out after a short pause and every few minutes; with the app closed the
// strap service writes its readings itself (HelioInflux on the native side).
// The token is device-local: never part of a backup.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';
import 'package:its_mai_life/services/health_sync.dart';

@immutable
class InfluxConfig {
  const InfluxConfig({this.url = '', this.org = '', this.bucket = '', this.token = '', this.on = false});

  final String url;
  final String org;
  final String bucket;
  final String token;
  final bool on;

  bool get ready => url.isNotEmpty && bucket.isNotEmpty && token.isNotEmpty;

  /// https only: Android blocks plain http, and the token would travel in
  /// the clear (a reverse proxy with TLS in front of InfluxDB does it).
  bool get urlOk {
    final u = Uri.tryParse(url);
    return u != null && u.scheme == 'https' && u.host.isNotEmpty;
  }

  Uri writeUri() {
    final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    return Uri.parse('$base/api/v2/write').replace(
      queryParameters: {if (org.isNotEmpty) 'org': org, 'bucket': bucket, 'precision': 's'},
    );
  }

  Map<String, Object> toMap() => {'url': url, 'org': org, 'bucket': bucket, 'token': token, 'on': on};

  factory InfluxConfig.fromMap(Map<dynamic, dynamic> m) => InfluxConfig(
    url: '${m['url'] ?? ''}'.trim(),
    org: '${m['org'] ?? ''}'.trim(),
    bucket: '${m['bucket'] ?? ''}'.trim(),
    token: '${m['token'] ?? ''}'.trim(),
    on: m['on'] == true,
  );
}

/// Line protocol: one point per line.
abstract final class LineProtocol {
  static String _escKey(String s) =>
      s.replaceAll('\\', '\\\\').replaceAll(',', '\\,').replaceAll('=', '\\=').replaceAll(' ', '\\ ');

  static String _escMeasurement(String s) => s.replaceAll('\\', '\\\\').replaceAll(',', '\\,').replaceAll(' ', '\\ ');

  static String _field(Object v) => switch (v) {
    final bool b => b ? 'true' : 'false',
    final int i => '${i}i',
    final double d => d.isFinite ? '$d' : '0',
    _ => '"${'$v'.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\n', ' ')}"',
  };

  /// A point; null without fields. Empty tags are left out.
  static String? point(String measurement, Map<String, String> tags, Map<String, Object?> fields, DateTime at) {
    final f = [
      for (final e in fields.entries)
        if (e.value != null && !(e.value is String && (e.value as String).isEmpty))
          '${_escKey(e.key)}=${_field(e.value!)}',
    ];
    if (f.isEmpty) return null;
    final t = [
      for (final e in (tags.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
        if (e.value.isNotEmpty) ',${_escKey(e.key)}=${_escKey(e.value)}',
    ].join();
    return '${_escMeasurement(measurement)}$t ${f.join(',')} ${at.millisecondsSinceEpoch ~/ 1000}';
  }
}

/// Builds the points of [from] to [to] (whole days, local time).
class InfluxBatch {
  InfluxBatch(this.from, this.to);

  final DateTime from;
  final DateTime to;
  final lines = <String>[];

  bool _inSpan(DateTime t) => !t.isBefore(from) && t.isBefore(to.addDays(1));

  Iterable<DateTime> get _days sync* {
    for (var d = from.atMidnight; !d.isAfter(to); d = d.addDays(1)) {
      yield d;
    }
  }

  void _add(String m, Map<String, String> tags, Map<String, Object?> fields, DateTime at) {
    if (LineProtocol.point(m, tags, fields, at) case final p?) lines.add(p);
  }

  void habits(List<Habit> habits) {
    for (final h in habits) {
      final tags = {'habit': h.name, 'id': h.id, 'special': h.special, 'kind': h.kind.name};
      for (final d in _days) {
        if (d.isBefore(h.startedAt.atMidnight) || d.isAfter(AppClock.today())) continue;
        final amount = h.amountOn(d);
        final done = h.isSatisfiedOn(d);
        final expected = h.isExpectedOn(d);
        if (amount == null && !done && !expected) continue;
        _add('habit', tags, {'value': amount, 'done': done, 'due': expected}, d);
      }
    }
  }

  void measurements() {
    for (final type in MeasureType.values) {
      for (final m in Measurements.of(type)) {
        if (!_inSpan(m.at)) continue;
        _add('m_${type.name}', {'tag': m.tag}, {'value': m.value, 'note': m.note}, m.at);
      }
    }
  }

  void healthDays() {
    final heart = HeartDays.all();
    final strap = strapDays.all();
    final vitals = vitalsNights.all();
    final steps = stepDays.all();
    final nights = SleepNights.all();
    for (final d in _days) {
      final k = d.dayKey;
      if (heart[k] case final h?) {
        _add('heart_day', const {}, {
          'resting': h.resting?.toDouble(),
          'min': h.min?.toDouble(),
          'avg': h.avg?.toDouble(),
          'max': h.max?.toDouble(),
          'hrv': h.hrv,
        }, d);
      }
      if (strap[k] case final s?) {
        _add('strap_day', const {}, {
          'readiness': s.readiness?.toDouble(),
          'sleep_score': s.sleepScore?.toDouble(),
          'stress': s.stress?.toDouble(),
          'stress_max': s.stressMax?.toDouble(),
          'pai': s.pai,
          'pai_total': s.paiTotal,
          'skin': s.skin,
          'max_hr': s.maxHr?.toDouble(),
        }, d);
      }
      if (vitals[k] case final v?) {
        _add('vitals_night', const {}, {'spo2': v.spo2, 'spo2_min': v.spo2Min, 'breathing': v.breathing}, d);
      }
      if (steps[k] case final s? when s > 0) _add('steps_day', const {}, {'steps': s.toDouble()}, d);
      if (activityOn(d) case final a?) {
        _add('activity_day', const {}, {'kcal': a.kcal, 'meters': a.meters, 'floors': a.floors}, d);
      }
      if (nights[k] case final n?) {
        _add(
          'sleep',
          {'source': n.manual ? 'manual' : 'device'},
          {
            'asleep_min': n.asleepMinutes.toDouble(),
            'awake_min': n.awakeMinutes.toDouble(),
            'light_min': n.lightMinutes.toDouble(),
            'deep_min': n.deepMinutes.toDouble(),
            'rem_min': n.remMinutes.toDouble(),
            'efficiency': n.efficiency,
            'bed': n.start.millisecondsSinceEpoch ~/ 1000,
            'wake': n.end.millisecondsSinceEpoch ~/ 1000,
          },
          n.end,
        );
      }
    }
  }

  /// The strap's readings and activity by the minute, and heart rate by the
  /// minute (loaded per day).
  Future<void> minutes() async {
    for (final d in _days) {
      if (StrapSeriesStore.on(d) case final s?) {
        void each(String field, List<DayPoint> pts) {
          for (final p in pts) {
            _add('strap', const {}, {field: p.value}, d.add(Duration(minutes: p.minute)));
          }
        }

        each('stress', s.stress);
        each('hrv', s.hrv);
        each('breathing', s.breath);
        each('skin', s.skin);
        for (final o in s.oxygen) {
          _add('strap', {'spo2_kind': '${o.kind}'}, {'spo2': o.value}, d.add(Duration(minutes: o.minute)));
        }
        for (final n in s.naps) {
          _add('nap', const {}, {
            'minutes': n.length.inMinutes.toDouble(),
            'end': n.end.millisecondsSinceEpoch ~/ 1000,
          }, n.start);
        }
        if (s.disturbances case final o?) {
          _add('breathing_disturbances', const {}, {
            'events': o.events.toDouble(),
            'per_hour': o.perHour,
            'score': o.score?.toDouble(),
          }, d);
        }
      }
      for (final e in StrapActivity.minutes(d.dayKey).entries) {
        final v = e.value;
        _add('activity', const {}, {
          'kcal': v[StrapActivity.kcal].toDouble(),
          'meters': v[StrapActivity.cm] / 100,
          'floors': v[StrapActivity.floors].toDouble(),
          'steps': v[StrapActivity.steps].toDouble(),
        }, d.add(Duration(minutes: e.key)));
      }
      await HrMinutes.load(d);
      for (final m in HrMinutes.course(d)) {
        _add('heart_rate', const {}, {
          'avg': m.avg,
          'low': m.low > 0 ? m.low.toDouble() : null,
          'high': m.high > 0 ? m.high.toDouble() : null,
          'hrv': m.hrv,
        }, d.add(Duration(minutes: m.minute)));
      }
    }
  }

  void workouts(List<Workout> workouts) {
    for (final w in workouts) {
      if (!_inSpan(w.start)) continue;
      _add(
        'workout',
        {'sport': w.sport.name, 'source': w.source.name, 'id': w.id},
        {
          'duration_s': w.duration.inSeconds,
          'meters': w.meters,
          'elevation': w.elevation,
          'steps': w.steps?.toDouble(),
          'kcal': w.kcal,
          'avg_hr': w.avgHr?.toDouble(),
          'max_hr': w.maxHr?.toDouble(),
          'title': w.title,
        },
        w.start,
      );
    }
  }
}

enum InfluxState { idle, sending, ok, failed }

class InfluxSync {
  const InfluxSync._();

  /// Device-local: never part of a backup, so the token stays here.
  static const storeKey = 'lifeInflux';
  static const _stateKey = 'lifeInfluxState';

  static const _channel = MethodChannel('itsmai/helio');

  /// Points per request.
  static const chunk = 5000;

  /// Days sent again each time (late strap readings, edits).
  static const overlapDays = 2;

  static final status = ValueNotifier<(InfluxState, String)>((InfluxState.idle, ''));

  /// Test hook: posts a body, returns the status code.
  @visibleForTesting
  static Future<int> Function(InfluxConfig c, String body)? send;

  static InfluxConfig get config => InfluxConfig.fromMap(LocalStore.settingMap(storeKey));
  static bool get isOn => config.on && config.ready;

  static Map<String, dynamic> get _state => LocalStore.settingMap(_stateKey);

  /// The last day sent in full, and when.
  static String? get lastDay => _state['day'] as String?;
  static int get lastAt => (_state['at'] as num?)?.toInt() ?? 0;
  static int get lastPoints => (_state['points'] as num?)?.toInt() ?? 0;

  static Future<void> save(InfluxConfig c) async {
    await LocalStore.writeSetting(storeKey, c.toMap());
    await _tellNative(c);
    restart();
  }

  /// The strap service writes its readings itself while the app is closed.
  static Future<void> _tellNative(InfluxConfig c) async {
    try {
      await _channel.invokeMethod<Object?>('influx', c.on && c.ready ? c.toMap() : const <String, Object>{});
    } on MissingPluginException {
      // Tests.
    } on PlatformException {
      // No strap side on this platform.
    }
  }

  static Future<int> _post(InfluxConfig c, String body) async {
    if (send case final s?) return s(c, body);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(c.writeUri());
      req.headers
        ..set(HttpHeaders.authorizationHeader, 'Token ${c.token}')
        ..set(HttpHeaders.contentTypeHeader, 'text/plain; charset=utf-8')
        ..set(HttpHeaders.contentEncodingHeader, 'gzip');
      req.add(gzip.encode(utf8.encode(body)));
      final res = await req.close().timeout(const Duration(seconds: 60));
      await res.drain<void>();
      return res.statusCode;
    } finally {
      client.close(force: true);
    }
  }

  /// Sends a test point; null when it went through, else the reason.
  static Future<String?> test(InfluxConfig c) async {
    if (!c.ready || !c.urlOk) return 'config';
    try {
      final code = await _post(c, LineProtocol.point('its_mai_life', const {}, {'test': 1.0}, DateTime.now())!);
      return code >= 200 && code < 300 ? null : 'HTTP $code';
    } catch (e) {
      return '$e';
    }
  }

  static bool _busy = false;

  /// Sends [from] to today (by default from the last day sent, a couple of
  /// days back, or the last 30 days the first time). True when it all went.
  static Future<bool> run({DateTime? from, List<Habit>? habits, List<Workout>? workouts}) async {
    // One at a time: a run asked for while one is going waits for it.
    for (var r = _running; r != null; r = _running) {
      await r;
    }
    final done = Completer<void>();
    _running = done.future;
    try {
      return await _run(from: from, habits: habits, workouts: workouts);
    } finally {
      _running = null;
      done.complete();
    }
  }

  static Future<void>? _running;

  static Future<bool> _run({DateTime? from, List<Habit>? habits, List<Workout>? workouts}) async {
    final c = config;
    if (!c.on || !c.ready || !c.urlOk || _busy) return false;
    _busy = true;
    status.value = (InfluxState.sending, '');
    try {
      final today = AppClock.today();
      final start =
          from ??
          switch (lastDay) {
            final String k => parseDayKey(k).addDays(-overlapDays),
            null => today.addDays(-30),
          };
      final batch = InfluxBatch(start, today)
        ..habits(habits ?? LocalStore.readHabits().values.toList())
        ..measurements()
        ..healthDays()
        ..workouts(workouts ?? _workouts());
      await batch.minutes();
      for (var i = 0; i < batch.lines.length; i += chunk) {
        final body = batch.lines.sublist(i, (i + chunk).clamp(0, batch.lines.length)).join('\n');
        final code = await _post(c, body);
        if (code < 200 || code >= 300) throw HttpException('HTTP $code');
      }
      await LocalStore.writeSetting(_stateKey, {
        'day': today.dayKey,
        'at': DateTime.now().millisecondsSinceEpoch,
        'points': batch.lines.length,
      });
      status.value = (InfluxState.ok, '${batch.lines.length}');
      return true;
    } catch (e) {
      status.value = (InfluxState.failed, '$e');
      return false;
    } finally {
      _busy = false;
    }
  }

  static List<Workout> _workouts() => [
    for (final m in (LocalStore.settingMap(WorkoutsController.storeKey)['workouts'] as List? ?? const []))
      if (m is Map) Workout.fromMap(m),
  ];

  /// Everything from the first day anything was kept.
  static Future<bool> backfill() {
    final first = [
      for (final h in LocalStore.readHabits().values) h.startedAt.atMidnight,
      for (final k in HealthDb.days(HeartDays.key).keys) parseDayKey(k),
      for (final k in HealthDb.days(SleepNights.key).keys) parseDayKey(k),
      for (final k in HealthDb.days(StrapSeriesStore.key).keys) parseDayKey(k),
    ];
    final from = first.isEmpty ? AppClock.today().addDays(-30) : first.reduce((a, b) => a.isBefore(b) ? a : b);
    return run(from: from);
  }

  // ---- Continuous: changes after a pause, and every few minutes ----

  static const _settle = Duration(seconds: 30);
  static const _every = Duration(minutes: 5);
  static Timer? _soon;
  static Timer? _ticker;
  static bool _listening = false;
  static Listenable? _habits;

  static void _changed() {
    if (!isOn) return;
    _soon?.cancel();
    _soon = Timer(_settle, () => unawaited(run()));
  }

  /// Starts the continuous sync (app start, resume, settings changed);
  /// [habits] tells when a habit changed.
  static void restart({Listenable? habits}) {
    if (!_listening) {
      _listening = true;
      HealthDb.revision.addListener(_changed);
      Measurements.revision.addListener(_changed);
      SleepNights.revision.addListener(_changed);
    }
    if (habits != null && !identical(habits, _habits)) {
      _habits?.removeListener(_changed);
      _habits = habits..addListener(_changed);
    }
    _ticker?.cancel();
    _ticker = null;
    if (!isOn) return;
    _ticker = Timer.periodic(_every, (_) => unawaited(run()));
    unawaited(_tellNative(config));
    unawaited(run());
  }

  /// Stops the timers (tests, sign-out).
  @visibleForTesting
  static void stop() {
    _ticker?.cancel();
    _ticker = null;
    _soon?.cancel();
  }

  static void pause() {
    _ticker?.cancel();
    _ticker = null;
    _soon?.cancel();
    if (isOn) unawaited(run());
  }
}
