// its mAI life: the course of one workout (heart rate, pace, cadence,
// power, blood oxygen over time), its splits per kilometre, heart rate
// zones and training load.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:its_mai_life/core/database/health_codec.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';

/// A value [t] seconds after the start of the workout.
class Pt {
  const Pt(this.t, this.v);

  final double t;
  final double v;

  @override
  bool operator ==(Object other) => other is Pt && other.t == t && other.v == v;

  @override
  int get hashCode => Object.hash(t, v);

  @override
  String toString() => 'Pt($t, $v)';
}

/// One kilometre (or the rest at the end).
class KmSplit {
  const KmSplit({
    required this.index,
    required this.meters,
    required this.seconds,
    this.avgHr,
  });

  final int index;
  final double meters;
  final double seconds;
  final double? avgHr;

  double get paceMinPerKm => seconds / 60 / (meters / 1000);
  double get speedKmh => meters / 1000 / (seconds / 3600);
}

/// What we know about the course of a workout. Empty lists for kinds that
/// were not measured.
class WorkoutSeries {
  const WorkoutSeries({
    this.hr = const [],
    this.speed = const [],
    this.cadence = const [],
    this.bikeCadence = const [],
    this.power = const [],
    this.spo2 = const [],
    this.distance = const [],
    this.steps = const [],
    this.elevation = const [],
    this.rr = const [],
  });

  /// Time between heart beats, ms, from a chest or arm strap.
  final List<Pt> rr;

  /// Beats per minute.
  final List<Pt> hr;

  /// Metres per second.
  final List<Pt> speed;

  /// Steps per minute.
  final List<Pt> cadence;

  /// Pedal revolutions per minute.
  final List<Pt> bikeCadence;

  /// Watts.
  final List<Pt> power;

  /// Blood oxygen, %.
  final List<Pt> spo2;

  /// Metres, steps and metres climbed so far.
  final List<Pt> distance;
  final List<Pt> steps;
  final List<Pt> elevation;

  /// Longest list a kind keeps; longer ones are averaged down.
  static const maxPoints = 720;

  static const _keys = [
    'hr',
    'speed',
    'cadence',
    'bikeCadence',
    'power',
    'spo2',
    'distance',
    'steps',
    'elevation',
    'rr',
  ];

  List<List<Pt>> get _all => [
    hr,
    speed,
    cadence,
    bikeCadence,
    power,
    spo2,
    distance,
    steps,
    elevation,
    rr,
  ];

  bool get isEmpty => _all.every((l) => l.isEmpty);

  WorkoutSeries _with(List<List<Pt>> l) => WorkoutSeries(
    hr: l[0],
    speed: l[1],
    cadence: l[2],
    bikeCadence: l[3],
    power: l[4],
    spo2: l[5],
    distance: l[6],
    steps: l[7],
    elevation: l[8],
    rr: l[9],
  );

  /// Kinds missing here are taken from [other].
  WorkoutSeries merge(WorkoutSeries other) => _with([
    for (var i = 0; i < _keys.length; i++)
      _all[i].isNotEmpty ? _all[i] : other._all[i],
  ]);

  /// Flat [t, v, t, v…] lists, rounded, to keep the store small.
  Map<String, List<num>> toMap() => {
    for (var i = 0; i < _keys.length; i++)
      if (_all[i].isNotEmpty)
        _keys[i]: [
          for (final p in _all[i]) ...[
            p.t.round(),
            (p.v * 100).roundToDouble() / 100,
          ],
        ],
  };

  factory WorkoutSeries.fromMap(Map<dynamic, dynamic> map) {
    List<Pt> read(String key) {
      final raw = map[key];
      if (raw is! List) return const [];
      return [
        for (var i = 0; i + 1 < raw.length; i += 2)
          if (raw[i] is num && raw[i + 1] is num)
            Pt((raw[i] as num).toDouble(), (raw[i + 1] as num).toDouble()),
      ];
    }

    return const WorkoutSeries()._with([for (final k in _keys) read(k)]);
  }

  /// From Health Connect's raw points and intervals (epoch milliseconds).
  factory WorkoutSeries.fromHealth(
    Map<String, List<List<num>>> raw,
    DateTime start,
    DateTime end,
  ) {
    final s = start.millisecondsSinceEpoch;
    final length = end.difference(start).inMilliseconds / 1000;
    List<Pt> points(String key) {
      final list = [
        for (final p in raw[key] ?? const <List<num>>[])
          if (p.length >= 2) Pt((p[0] - s) / 1000, p[1].toDouble()),
      ]..sort((a, b) => a.t.compareTo(b.t));
      return downsample([
        for (final p in list)
          if (p.t >= 0 && p.t <= length) p,
      ]);
    }

    List<Pt> total(String key) =>
        downsample(cumulative(raw[key] ?? const [], s, length));

    return WorkoutSeries(
      hr: points('hr'),
      speed: points('speed'),
      cadence: points('cadence'),
      bikeCadence: points('bikeCadence'),
      power: points('power'),
      spo2: points('spo2'),
      distance: total('distance'),
      steps: total('steps'),
    );
  }

  // ---- derived -------------------------------------------------------

  double? get totalMeters => distance.isEmpty ? null : distance.last.v;

  /// Speed in m/s over time: measured, or from the distance over a minute.
  List<Pt> get speedCourse =>
      speed.isNotEmpty ? smooth(speed, 30) : rate(distance, 60, perMinute: false);

  /// Minutes per km while moving (slower than 30 min/km counts as a stop).
  List<Pt> get paceCourse => [
    for (final p in speedCourse)
      if (p.v > 1000 / 60 / 30) Pt(p.t, 1000 / 60 / p.v),
  ];

  /// Steps per minute: measured, or from the steps over a minute.
  List<Pt> get cadenceCourse {
    if (cadence.isNotEmpty) return cadence;
    final r = rate(steps, 60, perMinute: true);
    return r.length < 4 ? const [] : [for (final p in r) if (p.v > 0) p];
  }

  /// Heart rate variability (RMSSD, ms) of the whole workout.
  double? get rmssd => rmssdOf([for (final p in rr) p.v]);

  /// RMSSD over a trailing [window] seconds, every [every] seconds.
  List<Pt> hrvCourse({double window = 60, double every = 15}) {
    if (rr.length < 20) return const [];
    final out = <Pt>[];
    var j = 0;
    var next = rr.first.t + window;
    for (var i = 0; i < rr.length; i++) {
      if (rr[i].t < next) continue;
      while (rr[i].t - rr[j].t > window) {
        j++;
      }
      final v = rmssdOf([for (var k = j; k <= i; k++) rr[k].v]);
      if (v != null) out.add(Pt(rr[i].t, v));
      next = rr[i].t + every;
    }
    return out;
  }

  /// Time to cover each kilometre, from the distance over time.
  List<KmSplit> splits() {
    if (distance.length < 2) return const [];
    final out = <KmSplit>[];
    var lastT = 0.0;
    var lastD = 0.0;
    var k = 1;
    for (var i = 1; i < distance.length; i++) {
      final a = distance[i - 1];
      final b = distance[i];
      while (b.v >= k * 1000 && b.v > a.v) {
        final f = (k * 1000 - a.v) / (b.v - a.v);
        final t = a.t + (b.t - a.t) * f;
        out.add(
          KmSplit(
            index: k,
            meters: k * 1000 - lastD,
            seconds: t - lastT,
            avgHr: meanIn(hr, lastT, t),
          ),
        );
        lastT = t;
        lastD = k * 1000.0;
        k++;
      }
    }
    final rest = distance.last.v - lastD;
    final restT = distance.last.t - lastT;
    if (rest >= 100 && restT > 0) {
      out.add(
        KmSplit(
          index: k,
          meters: rest,
          seconds: restT,
          avgHr: meanIn(hr, lastT, distance.last.t),
        ),
      );
    }
    return out;
  }

  /// Seconds in each of the five heart rate zones (50–60, 60–70, 70–80,
  /// 80–90, 90+ % of [maxHr]; below 50 % counts to the first).
  List<double> zones(int maxHr) {
    final out = List<double>.filled(5, 0);
    for (var i = 0; i < hr.length; i++) {
      final dt = i + 1 < hr.length
          ? math.min(hr[i + 1].t - hr[i].t, 120.0)
          : 1.0;
      out[zoneOf(hr[i].v, maxHr)] += dt;
    }
    return out;
  }
}

/// RMSSD of beat intervals in ms; beats outside 300–2000 ms or more than
/// 25 % off the one before are artefacts and left out.
double? rmssdOf(List<double> rr) {
  var sum = 0.0;
  var n = 0;
  for (var k = 1; k < rr.length; k++) {
    final a = rr[k - 1];
    final b = rr[k];
    if (a < 300 || a > 2000 || b < 300 || b > 2000) continue;
    if ((b - a).abs() > a * 0.25) continue;
    sum += (b - a) * (b - a);
    n++;
  }
  return n < 5 ? null : math.sqrt(sum / n);
}

/// Zone index 0–4 of a heart rate.
int zoneOf(double bpm, int maxHr) {
  final p = bpm / maxHr;
  return p >= 0.9
      ? 4
      : p >= 0.8
      ? 3
      : p >= 0.7
      ? 2
      : p >= 0.6
      ? 1
      : 0;
}

/// Mean of the values between [from] and [to] seconds.
double? meanIn(List<Pt> list, double from, double to) {
  var sum = 0.0;
  var n = 0;
  for (final p in list) {
    if (p.t < from || p.t > to) continue;
    sum += p.v;
    n++;
  }
  return n == 0 ? null : sum / n;
}

({double? avg, double? max, double? min}) statsOf(List<Pt> list) {
  if (list.isEmpty) return (avg: null, max: null, min: null);
  var sum = 0.0;
  var hi = list.first.v;
  var lo = list.first.v;
  for (final p in list) {
    sum += p.v;
    hi = math.max(hi, p.v);
    lo = math.min(lo, p.v);
  }
  return (avg: sum / list.length, max: hi, min: lo);
}

/// Running totals from [start, end, value] intervals in epoch ms. Where two
/// apps wrote the same stretch, the interval that starts inside one already
/// counted is skipped, so nothing is counted twice.
List<Pt> cumulative(List<List<num>> intervals, int startMs, double length) {
  final list = [
    for (final i in intervals)
      if (i.length >= 3) i,
  ]..sort((a, b) => a[0].compareTo(b[0]));
  final out = <Pt>[];
  var sum = 0.0;
  var covered = -1.0;
  for (final i in list) {
    final a = (i[0] - startMs) / 1000;
    final b = (i[1] - startMs) / 1000;
    if (b < 0 || a > length || a < covered) continue;
    if (out.isEmpty || a > out.last.t) out.add(Pt(math.max(0, a), sum));
    sum += i[2].toDouble();
    out.add(Pt(math.min(b, length), sum));
    covered = b;
  }
  return out;
}

/// Change per second of a running total over [window] seconds (per minute
/// with [perMinute]).
List<Pt> rate(List<Pt> totals, double window, {required bool perMinute}) {
  if (totals.length < 2) return const [];
  final out = <Pt>[];
  var j = 0;
  for (var i = 1; i < totals.length; i++) {
    while (j < i - 1 && totals[i].t - totals[j + 1].t >= window) {
      j++;
    }
    final dt = totals[i].t - totals[j].t;
    if (dt <= 0) continue;
    final v = (totals[i].v - totals[j].v) / dt;
    out.add(Pt(totals[i].t, perMinute ? v * 60 : v));
  }
  return out;
}

/// A trailing mean over [window] seconds.
List<Pt> smooth(List<Pt> list, double window) {
  final out = <Pt>[];
  var j = 0;
  var sum = 0.0;
  for (var i = 0; i < list.length; i++) {
    sum += list[i].v;
    while (list[i].t - list[j].t > window) {
      sum -= list[j].v;
      j++;
    }
    out.add(Pt(list[i].t, sum / (i - j + 1)));
  }
  return out;
}

/// Averages [list] down to at most [max] points in equal time buckets.
List<Pt> downsample(List<Pt> list, [int max = WorkoutSeries.maxPoints]) {
  if (list.length <= max) return list;
  final t0 = list.first.t;
  final span = list.last.t - t0;
  if (span <= 0) return [list.first];
  final out = <Pt>[];
  var b = 0;
  var st = 0.0;
  var sv = 0.0;
  var n = 0;
  for (final p in list) {
    final k = math.min(max - 1, ((p.t - t0) / span * max).floor());
    if (k != b && n > 0) {
      out.add(Pt(st / n, sv / n));
      st = sv = 0;
      n = 0;
    }
    b = k;
    st += p.t;
    sv += p.v;
    n++;
  }
  if (n > 0) out.add(Pt(st / n, sv / n));
  return out;
}

/// Training load: minutes weighted by heart rate zone (1–5, as in Edwards'
/// TRIMP). Without a heart rate course the mean heart rate or the sport's
/// intensity stands in.
double workoutLoad(Workout w, WorkoutSeries? series, int maxHr) {
  final hr = series?.hr ?? const [];
  if (hr.length >= 5) {
    final z = series!.zones(maxHr);
    var load = 0.0;
    for (var i = 0; i < 5; i++) {
      load += z[i] / 60 * (i + 1);
    }
    // Stretches without heart rate count at the mean zone.
    final covered = z.fold(0.0, (a, b) => a + b);
    final missing = w.duration.inSeconds - covered;
    if (missing > 60 && covered > 0) load += missing / 60 * (load / (covered / 60));
    return load;
  }
  final minutes = w.duration.inSeconds / 60;
  if (w.avgHr != null) return minutes * (zoneOf(w.avgHr!.toDouble(), maxHr) + 1);
  return minutes * (w.sport.met / 3.5).clamp(1.0, 3.0);
}

/// Courses of workouts on the phone, by workout id, for the newest
/// [keep] workouts.
/// Workout courses in the health database, one compact record each, kept
/// for as long as the workout exists. Reading is async; what was read is
/// held for the screens.
class WorkoutSeriesStore {
  const WorkoutSeriesStore._();

  static final _heldMap = <String, WorkoutSeries>{};
  static int _generation = -1;

  static Map<String, WorkoutSeries> get _held {
    if (_generation != HealthDb.generation) {
      _heldMap.clear();
      _generation = HealthDb.generation;
    }
    return _heldMap;
  }

  static WorkoutSeries? _decode(Uint8List? bytes) {
    if (bytes == null) return null;
    return WorkoutSeries.fromMap({
      for (final e in SeriesCodec.decode(bytes).entries)
        // Back from 32-bit floats to the two decimals they were kept with.
        e.key: [for (final v in e.value) (v * 100).roundToDouble() / 100],
    });
  }

  /// The course of [id] if it was read or written lately.
  static WorkoutSeries? of(String id) {
    if (_held[id] case final s?) return s;
    final s = _decode(HealthDb.cached(HealthDb.workoutKey(id)));
    if (s != null) _held[id] = s;
    return s;
  }

  /// Reads the course of [id].
  static Future<WorkoutSeries?> load(String id) async {
    if (_held[id] case final s?) return s;
    final s = _decode(await HealthDb.raw(HealthDb.workoutKey(id)));
    if (s != null) _held[id] = s;
    return s;
  }

  /// Reads the courses of [ids], for the load of the last weeks.
  static Future<void> preload(Iterable<String> ids) async {
    for (final id in ids) {
      await load(id);
    }
  }

  /// The courses read so far, by workout id.
  static Map<String, WorkoutSeries> all() => Map.unmodifiable(_held);

  /// The ids of all kept courses.
  static Set<String> ids() => {
    for (final k in HealthDb.rawKeys('workout|')) k.substring('workout|'.length),
  };

  /// Saves [series] for [id]; [live] are the workouts that exist, the
  /// courses of deleted ones go.
  static Future<void> save(
    String id,
    WorkoutSeries series, {
    Iterable<Workout>? live,
  }) async {
    await HealthDb.putRaw(HealthDb.workoutKey(id), SeriesCodec.encode(series.toMap()));
    _held[id] = series;
    if (live != null) {
      final keep = {for (final w in live) w.id, id};
      for (final old in ids()) {
        if (!keep.contains(old)) await remove(old);
      }
    }
  }

  static Future<void> remove(String id) async {
    _held.remove(id);
    await HealthDb.deleteRaw(HealthDb.workoutKey(id));
  }
}

/// Speed or pace suits the sport: pace on foot and in the water.
bool showsPace(Sport s) =>
    s.has(SportMetric.pace) || s == Sport.walking || s == Sport.hiking;

enum LoadLevel { light, moderate, hard, veryHard }

LoadLevel loadLevelOf(double load) => load < 70
    ? LoadLevel.light
    : load < 140
    ? LoadLevel.moderate
    : load < 220
    ? LoadLevel.hard
    : LoadLevel.veryHard;

/// Max heart rate: from the age, else the highest seen, else 190.
int maxHrFor(int? fromAge, Iterable<Workout> workouts) {
  if (fromAge != null) return fromAge;
  final seen = [for (final w in workouts) ?w.maxHr];
  return seen.isEmpty ? 190 : math.max(seen.reduce(math.max), 160);
}
