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
    this.altitude = const [],
  });

  /// Height above sea level, m (barometer or GPS, smoothed).
  final List<Pt> altitude;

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
    'altitude',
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
    altitude,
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
    altitude: l[10],
  );

  /// Kinds missing here are taken from [other].
  WorkoutSeries merge(WorkoutSeries other) => _with([
    for (var i = 0; i < _keys.length; i++) _all[i].isNotEmpty ? _all[i] : other._all[i],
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
          if (raw[i] is num && raw[i + 1] is num) Pt((raw[i] as num).toDouble(), (raw[i + 1] as num).toDouble()),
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

    List<Pt> total(String key) => downsample(cumulative(raw[key] ?? const [], s, length));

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
  List<Pt> get speedCourse => speed.isNotEmpty ? smooth(speed, 30) : rate(distance, 60, perMinute: false);

  /// Minutes per km while moving (slower than 30 min/km counts as a stop).
  List<Pt> get paceCourse => [
    for (final p in speedCourse)
      if (p.v > 1000 / 60 / 30) Pt(p.t, 1000 / 60 / p.v),
  ];

  /// The fastest stretch of [meters], in seconds, from the distance over
  /// time. Null when the workout was shorter.
  double? bestEffort(double meters) {
    if (distance.length < 2 || distance.last.v - distance.first.v < meters) {
      return null;
    }
    double? best;
    var j = 0;
    for (var i = 1; i < distance.length; i++) {
      final end = distance[i];
      final from = end.v - meters;
      if (from < distance.first.v) continue;
      while (j + 1 < i && distance[j + 1].v <= from) {
        j++;
      }
      final a = distance[j];
      final b = distance[j + 1];
      // When the stretch started, between two points.
      final t = b.v > a.v ? a.t + (b.t - a.t) * (from - a.v) / (b.v - a.v) : b.t;
      final dt = end.t - t;
      if (dt > 0 && (best == null || dt < best)) best = dt;
    }
    return best;
  }

  /// Minutes per km of the fastest kilometre (400 m on shorter runs).
  /// Never slower than the average, which counts stops too.
  double? get bestPace {
    final total = totalMeters ?? 0;
    final stretch = total >= 1500 ? 1000.0 : 400.0;
    final s = bestEffort(stretch);
    return s == null ? null : s / 60 / (stretch / 1000);
  }

  /// Steps per minute: measured, or from the steps over a minute.
  List<Pt> get cadenceCourse {
    if (cadence.isNotEmpty) return cadence;
    final r = rate(steps, 60, perMinute: true);
    return r.length < 4
        ? const []
        : [
            for (final p in r)
              if (p.v > 0) p,
          ];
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

  /// Seconds below the zones (Z0) and in each of the five heart rate zones,
  /// as [zoneOf] counts them.
  List<double> zones(int maxHr, {int restHr = 0}) {
    final out = List<double>.filled(6, 0);
    for (var i = 0; i < hr.length; i++) {
      final dt = i + 1 < hr.length ? math.min(hr[i + 1].t - hr[i].t, 120.0) : 1.0;
      out[zoneOf(hr[i].v, maxHr, restHr: restHr)] += dt;
    }
    return out;
  }
}

/// The barometer's heights set to sea level: the barometer reads them from
/// the standard atmosphere, off by the day's weather by up to a few hundred
/// metres, while GPS heights are right on average but noisy. So the
/// barometer's course is shifted by the median difference to the GPS
/// heights (at least 20 of them); as it was without.
List<Pt> levelBaro(List<Pt> baro, List<Pt> gps) {
  if (baro.length < 2 || gps.length < 20) return baro;
  final diffs = <double>[];
  var j = 0;
  for (final g in gps) {
    while (j + 1 < baro.length && baro[j + 1].t <= g.t) {
      j++;
    }
    if (j + 1 >= baro.length || g.t < baro.first.t) continue;
    final a = baro[j];
    final b = baro[j + 1];
    final v = b.t == a.t ? a.v : a.v + (b.v - a.v) * (g.t - a.t) / (b.t - a.t);
    diffs.add(g.v - v);
  }
  if (diffs.length < 20) return baro;
  diffs.sort();
  final offset = diffs[diffs.length ~/ 2];
  return [for (final p in baro) Pt(p.t, p.v + offset)];
}

/// Metres climbed so far from an altitude course: smoothed over [window]
/// seconds, then counted with a dead band of [step] metres so noise up and
/// down adds nothing.
List<Pt> climbOf(List<Pt> altitude, {double step = 3, double window = 20}) {
  if (altitude.length < 2) return const [];
  final smooth = centered(altitude, window);
  final out = <Pt>[Pt(smooth.first.t, 0)];
  // Climbing until it drops [step] below the peak, then descending until
  // it rises [step] above the low: wobbles inside the band add nothing.
  var up = false;
  var turn = smooth.first.v;
  var sum = 0.0;
  for (final p in smooth.skip(1)) {
    if (up) {
      if (p.v > turn) {
        sum += p.v - turn;
        turn = p.v;
        out.add(Pt(p.t, sum));
      } else if (p.v < turn - step) {
        up = false;
        turn = p.v;
      }
    } else if (p.v < turn) {
      turn = p.v;
    } else if (p.v >= turn + step) {
      up = true;
      sum += p.v - turn;
      turn = p.v;
      out.add(Pt(p.t, sum));
    }
  }
  if (out.last.t < smooth.last.t) out.add(Pt(smooth.last.t, sum));
  return out;
}

/// A mean over [window] seconds centred on each point.
List<Pt> centered(List<Pt> list, double window) {
  final out = <Pt>[];
  var a = 0;
  var b = 0;
  var sum = 0.0;
  for (var i = 0; i < list.length; i++) {
    while (b < list.length && list[b].t <= list[i].t + window / 2) {
      sum += list[b].v;
      b++;
    }
    while (list[a].t < list[i].t - window / 2) {
      sum -= list[a].v;
      a++;
    }
    out.add(Pt(list[i].t, sum / (b - a)));
  }
  return out;
}

/// The route of a workout: positions by seconds since the start.
class GpsTrack {
  const GpsTrack(this.points);

  /// (seconds, latitude, longitude).
  final List<(double, double, double)> points;

  bool get isEmpty => points.length < 2;

  /// At most [max] points, evenly picked, first and last kept.
  GpsTrack thinned([int max = 3000]) {
    if (points.length <= max) return this;
    final step = points.length / max;
    return GpsTrack([
      for (var i = 0; i < max - 1; i++) points[(i * step).floor()],
      points.last,
    ]);
  }

  Map<String, List<num>> toMap() => {
    't': [for (final p in points) p.$1.roundToDouble()],
    'lat': [for (final p in points) p.$2],
    'lon': [for (final p in points) p.$3],
  };

  /// From Health Connect's flat [ms, latitude, longitude, …].
  factory GpsTrack.fromHealth(List<double> flat, DateTime start) {
    final from = start.millisecondsSinceEpoch;
    return GpsTrack([
      for (var i = 0; i + 2 < flat.length; i += 3)
        if (flat[i + 1].abs() <= 90 && flat[i + 2].abs() <= 180) ((flat[i] - from) / 1000, flat[i + 1], flat[i + 2]),
    ]);
  }

  factory GpsTrack.fromMap(Map<String, List<double>> map) {
    final t = map['t'] ?? const [];
    final lat = map['lat'] ?? const [];
    final lon = map['lon'] ?? const [];
    final n = math.min(t.length, math.min(lat.length, lon.length));
    return GpsTrack([for (var i = 0; i < n; i++) (t[i], lat[i], lon[i])]);
  }

  /// GPX 1.1 for map apps; [start] gives the times.
  String toGpx(DateTime start, {String name = 'Workout'}) {
    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<gpx version="1.1" creator="its mAI life" '
        'xmlns="http://www.topografix.com/GPX/1/1">',
      )
      ..writeln('<trk><name>${_xml(name)}</name><trkseg>');
    for (final (t, lat, lon) in points) {
      final at = start.add(Duration(milliseconds: (t * 1000).round()));
      b.writeln(
        '<trkpt lat="${lat.toStringAsFixed(6)}" lon="${lon.toStringAsFixed(6)}">'
        '<time>${at.toUtc().toIso8601String()}</time></trkpt>',
      );
    }
    b.writeln('</trkseg></trk></gpx>');
    return b.toString();
  }

  static String _xml(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}

/// What the phone recorded natively: the GPS fixes (6 values each: seconds,
/// latitude, longitude, altitude or NaN, metres so far, accuracy), the
/// barometric altitude and the steps (pairs of seconds and value).
({WorkoutSeries course, GpsTrack track, double? climb}) phoneCourse({
  List<double> track = const [],
  List<double> baro = const [],
  List<double> steps = const [],
}) {
  const f = 6;
  final distance = <Pt>[];
  final gpsAlt = <Pt>[];
  // Heights of fixes good enough to set the barometer's level by.
  final goodAlt = <Pt>[];
  final route = <(double, double, double)>[];
  for (var i = 0; i + f <= track.length; i += f) {
    final t = track[i];
    if (t < 0) continue;
    route.add((t, track[i + 1], track[i + 2]));
    distance.add(Pt(t, track[i + 4]));
    if (!track[i + 3].isNaN) {
      gpsAlt.add(Pt(t, track[i + 3]));
      if (track[i + 5] <= 20) goodAlt.add(Pt(t, track[i + 3]));
    }
  }
  if (distance.isNotEmpty && distance.first.t > 0) {
    distance.insert(0, const Pt(0, 0));
  }
  final rawBaro = [
    for (var i = 0; i + 2 <= baro.length; i += 2)
      if (baro[i] >= 0) Pt(baro[i], baro[i + 1]),
  ];
  final baroAlt = levelBaro(rawBaro, goodAlt);
  final stepPts = [
    for (var i = 0; i + 2 <= steps.length; i += 2)
      if (steps[i] >= 0) Pt(steps[i], steps[i + 1]),
  ];
  // The barometer when there is one: GPS altitude is off by many metres.
  final useBaro = baroAlt.length >= 10;
  final alt = useBaro ? baroAlt : gpsAlt;
  // As the live count does (WorkoutService.kt): the barometer feels every
  // step and gust, GPS heights wander by metres.
  final climb = useBaro ? climbOf(alt, step: 4, window: 30) : climbOf(alt, step: 10, window: 60);
  final moving = distance.isNotEmpty && distance.last.v > 0;
  return (
    course: WorkoutSeries(
      distance: moving ? downsample(distance) : const [],
      steps: stepPts.any((p) => p.v > 0) ? downsample(stepPts) : const [],
      altitude: alt.length >= 2 ? downsample(centered(alt, useBaro ? 30 : 60)) : const [],
      elevation: climb.isNotEmpty && climb.last.v > 0 ? downsample(climb) : const [],
    ),
    track: GpsTrack(route),
    climb: climb.isEmpty ? null : climb.last.v,
  );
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

/// How far a heart rate is between rest and the maximum (the heart rate
/// reserve, Karvonen), or the share of the maximum when the resting heart
/// rate is not known.
double zoneShare(double bpm, int maxHr, {int restHr = 0}) {
  if (restHr > 0 && maxHr > restHr + 20) return (bpm - restHr) / (maxHr - restHr);
  return bpm / maxHr;
}

/// The heart rate at share [p] of the reserve, the inverse of [zoneShare].
double zoneBpm(double p, int maxHr, {int restHr = 0}) {
  if (restHr > 0 && maxHr > restHr + 20) return restHr + p * (maxHr - restHr);
  return p * maxHr;
}

/// The heart rate zone: 1 to 5 for 50–60, 60–70, 70–80, 80–90 and 90+ % of
/// the reserve ([zoneShare]); 0 below, which is no training zone.
int zoneOf(double bpm, int maxHr, {int restHr = 0}) {
  final p = zoneShare(bpm, maxHr, restHr: restHr);
  return p >= 0.9
      ? 5
      : p >= 0.8
      ? 4
      : p >= 0.7
      ? 3
      : p >= 0.6
      ? 2
      : p >= 0.5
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

/// Training load: minutes weighted by heart rate zone (1–5, Edwards'
/// TRIMP), the zones taken from the heart rate reserve when the resting
/// heart rate [restHr] is known, else from the maximum. Below 50 % the
/// heart works little more than at rest: such minutes (the pauses between
/// boulders or sets) count nothing. Without a heart rate course the mean
/// heart rate stands in, and without any heart rate an estimate from the
/// sport and how it felt.
double workoutLoad(Workout w, WorkoutSeries? series, int maxHr, {int restHr = 0}) {
  final hr = series?.hr ?? const [];
  if (hr.length >= 5) {
    var load = 0.0;
    var covered = 0.0;
    for (var i = 0; i < hr.length; i++) {
      final dt = i + 1 < hr.length ? math.min(hr[i + 1].t - hr[i].t, 120.0) : 1.0;
      load += dt / 60 * hrLoadWeight(hr[i].v, maxHr, restHr);
      covered += dt;
    }
    // Stretches without heart rate count at the mean weight.
    final missing = w.duration.inSeconds - covered;
    if (missing > 60 && covered > 0) load += missing / 60 * (load / (covered / 60));
    return load;
  }
  final minutes = w.duration.inSeconds / 60;
  if (w.avgHr != null) {
    // A mean hides the hard minutes of stop-and-go sports: at least half a
    // zone, and never more than the sport's estimate would allow above it.
    return minutes * math.max(0.5, hrLoadWeight(w.avgHr!.toDouble(), maxHr, restHr));
  }
  return estimatedLoad(w.sport, minutes, w.effort);
}

/// The share of the heart rate reserve (0 at rest, 1 at the maximum), or
/// of the maximum without a resting heart rate.
double hrIntensity(double bpm, int maxHr, int restHr) {
  if (restHr > 0 && maxHr > restHr + 20) return (bpm - restHr) / (maxHr - restHr);
  return bpm / maxHr;
}

/// Edwards' weight of a heart rate: 0 under 50 %, then 1 to 5 per 10 %.
double hrLoadWeight(double bpm, int maxHr, int restHr) {
  final p = hrIntensity(bpm, maxHr, restHr);
  return p < 0.5
      ? 0
      : p < 0.6
      ? 1
      : p < 0.7
      ? 2
      : p < 0.8
      ? 3
      : p < 0.9
      ? 4
      : 5;
}

/// A sport's mean zone weight over a whole session (1 = zone 1 … 5 =
/// zone 5). Breaks between climbs, sets, rallies or poses count, so
/// stop-and-go sports sit well below how hard they are while moving.
double sportLoadWeight(Sport s) => switch (s) {
  Sport.running => 3.0,
  Sport.walking => 1.3,
  Sport.hiking => 2.0,
  Sport.cycling => 2.5,
  Sport.swimming => 2.6,
  Sport.climbing => 1.4,
  Sport.strength => 1.6,
  Sport.hiit => 3.2,
  Sport.yoga => 1.1,
  Sport.rowing => 2.8,
  Sport.skiing => 2.0,
  Sport.teamSport => 2.4,
  Sport.racket => 2.2,
  Sport.martialArts => 2.5,
  Sport.dancing => 1.8,
  Sport.other => 2.0,
};

/// The load of a workout without any heart rate: the sport's weight, made
/// lighter or harder by how it felt (1 easy, 2 medium, 3 hard), over its
/// minutes, of which those past the first hour count less: nobody keeps a
/// session's intensity up for hours, and long sessions are mostly pauses.
double estimatedLoad(Sport sport, double minutes, int? effort) {
  final feel = switch (effort) {
    1 => 0.7,
    3 => 1.35,
    _ => 1.0,
  };
  final weight = (sportLoadWeight(sport) * feel).clamp(1.0, 4.5);
  final counted = minutes <= 60 ? minutes : 60 + (minutes - 60) * 0.6;
  return counted * weight;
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
    await HealthDb.deleteRaw(trackKey(id));
  }

  static String trackKey(String id) => 'track|$id';

  /// Keeps the route of [id].
  static Future<void> saveTrack(String id, GpsTrack track) async {
    if (track.isEmpty) return;
    await HealthDb.putRaw(trackKey(id), SeriesCodec.encode(track.thinned().toMap()));
  }

  /// The route of [id], if GPS recorded one.
  static Future<GpsTrack?> track(String id) async {
    final bytes = await HealthDb.raw(trackKey(id));
    if (bytes == null) return null;
    final t = GpsTrack.fromMap(SeriesCodec.decode(bytes));
    return t.isEmpty ? null : t;
  }
}

/// Speed or pace suits the sport: pace on foot and in the water.
bool showsPace(Sport s) => s.has(SportMetric.pace) || s == Sport.walking || s == Sport.hiking;

enum LoadLevel { light, moderate, hard, veryHard }

LoadLevel loadLevelOf(double load) => load < 70
    ? LoadLevel.light
    : load < 140
    ? LoadLevel.moderate
    : load < 220
    ? LoadLevel.hard
    : LoadLevel.veryHard;
