// its mAI life: the course of each day's heart rate, minute by minute, from
// the app's own all-day monitoring of a Bluetooth strap or band and from
// Health Connect (watches and bands of other apps).
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/health_codec.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// One minute of heart rate: mean, lowest and highest beat, and HRV
/// (RMSSD, ms) where the sensor sends beat intervals.
@immutable
class HrMinute {
  const HrMinute(this.minute, this.avg, {int? low, int? high, this.hrv})
    : low = low ?? 0,
      high = high ?? 0;

  /// Minutes after midnight, 0..1439.
  final int minute;
  final double avg;
  final int low;
  final int high;
  final double? hrv;

  @override
  bool operator ==(Object other) =>
      other is HrMinute &&
      other.minute == minute &&
      other.avg == avg &&
      other.low == low &&
      other.high == high &&
      other.hrv == hrv;

  @override
  int get hashCode => Object.hash(minute, avg, low, high, hrv);

  @override
  String toString() => 'HrMinute($minute, $avg)';
}

/// What a day's minutes add up to.
class HrDayStats {
  const HrDayStats({
    required this.min,
    required this.avg,
    required this.max,
    this.resting,
    this.hrv,
    required this.minutes,
    required this.ownMinutes,
  });

  final int min;
  final int avg;
  final int max;
  final int? resting;
  final double? hrv;

  /// Minutes with a heart rate, and of them from the app's own sensor.
  final int minutes;
  final int ownMinutes;

  HeartDay toHeartDay() =>
      HeartDay(min: min, avg: avg, max: max, resting: resting, hrv: hrv);
}

/// Resting heart rate of a day: the lowest mean over ten readings in a row
/// that lie within 20 minutes, so a single low reading does not count.
int? restingOf(List<HrMinute> course) {
  const n = 10;
  if (course.length < n) return null;
  double? best;
  var sum = 0.0;
  for (var i = 0; i < course.length; i++) {
    sum += course[i].avg;
    if (i >= n) sum -= course[i - n].avg;
    if (i < n - 1) continue;
    if (course[i].minute - course[i - n + 1].minute > 20) continue;
    final mean = sum / n;
    if (best == null || mean < best) best = mean;
  }
  return best?.round();
}

/// Health Connect samples ([time ms, bpm] pairs, flat) become per-minute
/// means of the day starting at [day].
List<HrMinute> minutesOfSamples(List<num> flat, DateTime day) {
  final start = day.millisecondsSinceEpoch;
  final sums = <int, (double, int, int, int)>{};
  for (var i = 0; i + 1 < flat.length; i += 2) {
    final m = ((flat[i].toInt() - start) / 60000).floor();
    final bpm = flat[i + 1].toInt();
    if (m < 0 || m >= 1440 || bpm <= 0) continue;
    final (s, c, lo, hi) = sums[m] ?? (0.0, 0, 999, 0);
    sums[m] = (s + bpm, c + 1, math.min(lo, bpm), math.max(hi, bpm));
  }
  return [
    for (final e in sums.entries)
      HrMinute(
        e.key,
        e.value.$1 / e.value.$2,
        low: e.value.$3,
        high: e.value.$4,
      ),
  ]..sort((a, b) => a.minute.compareTo(b.minute));
}

/// The app's own minutes win; Health Connect fills the rest.
List<HrMinute> mergeMinutes(List<HrMinute> own, List<HrMinute> other) {
  final byMinute = {for (final m in other) m.minute: m, for (final m in own) m.minute: m};
  return byMinute.values.toList()..sort((a, b) => a.minute.compareTo(b.minute));
}

HrDayStats? statsOfMinutes(List<HrMinute> course, {int own = 0}) {
  if (course.isEmpty) return null;
  var lo = 999;
  var hi = 0;
  var sum = 0.0;
  final hrv = <double>[];
  for (final m in course) {
    lo = math.min(lo, m.low > 0 ? m.low : m.avg.round());
    hi = math.max(hi, m.high > 0 ? m.high : m.avg.round());
    sum += m.avg;
    if (m.hrv != null) hrv.add(m.hrv!);
  }
  return HrDayStats(
    min: lo,
    avg: (sum / course.length).round(),
    max: hi,
    resting: restingOf(course),
    hrv: hrv.isEmpty ? null : hrv.reduce((a, b) => a + b) / hrv.length,
    minutes: course.length,
    ownMinutes: own,
  );
}

/// Minute courses in the health database, kept for good: the app's own
/// (minute, mean, low, high, HRV) and Health Connect's (minute, mean), one
/// compact record per day each. Reading is async; what was read is held,
/// so the screens can draw it at once.
class HrMinutes {
  const HrMinutes._();

  static final revision = ValueNotifier(0);
  static final _decodedMap = <String, List<HrMinute>>{};
  static int _generation = -1;

  static Map<String, List<HrMinute>> get _decoded {
    if (_generation != HealthDb.generation) {
      _decodedMap.clear();
      _generation = HealthDb.generation;
    }
    return _decodedMap;
  }

  static List<HrMinute> _decode(Uint8List? bytes, RowCodec codec) {
    if (bytes == null) return const [];
    return [
      for (final r in codec.decode(bytes))
        if (r[0] != null && r[1] != null)
          HrMinute(
            r[0]!.round(),
            r[1]!,
            low: r.length > 2 ? r[2]?.round() : null,
            high: r.length > 3 ? r[3]?.round() : null,
            hrv: r.length > 4 ? r[4] : null,
          ),
    ];
  }

  static List<HrMinute> _held(String key, RowCodec codec) =>
      _decoded[key] ??= _decode(HealthDb.cached(key), codec);

  static Future<List<HrMinute>> _read(String key, RowCodec codec) async {
    if (_decoded[key] case final held? when held.isNotEmpty || !HealthDb.hasRaw(key)) {
      return held;
    }
    final list = _decode(await HealthDb.raw(key), codec);
    if (_decoded.length > 120) _decoded.clear();
    return _decoded[key] = list;
  }

  /// Reads [day] from the database, so [course] and [stats] have it.
  static Future<void> load(DateTime day) async {
    await _read(HealthDb.hrOwnKey(day.dayKey), HealthDb.hrOwn);
    await _read(HealthDb.hrHealthKey(day.dayKey), HealthDb.hrHealth);
  }

  /// The day keys with any minutes kept.
  static Set<String> dayKeys() => {
    for (final k in HealthDb.rawKeys('hr.')) k.substring(k.indexOf('|') + 1),
  };

  static List<HrMinute> own(DateTime day) =>
      _held(HealthDb.hrOwnKey(day.dayKey), HealthDb.hrOwn);

  static List<HrMinute> health(DateTime day) =>
      _held(HealthDb.hrHealthKey(day.dayKey), HealthDb.hrHealth);

  /// The day's merged course, sorted by minute, as far as it was loaded.
  static List<HrMinute> course(DateTime day) =>
      mergeMinutes(own(day), health(day));

  static HrDayStats? stats(DateTime day) {
    final o = own(day);
    return statsOfMinutes(mergeMinutes(o, health(day)), own: o.length);
  }

  /// The strap's own minutes summed up as a heart day, for the heart
  /// tracker; null without any.
  static Future<HeartDay?> summary(DateTime day) async => statsOfMinutes(
    await _read(HealthDb.hrOwnKey(day.dayKey), HealthDb.hrOwn),
  )?.toHeartDay();

  static Future<void> _write(String key, RowCodec codec, List<HrMinute> list) async {
    final sorted = list.toList()..sort((a, b) => a.minute.compareTo(b.minute));
    await HealthDb.putRaw(
      key,
      codec.encode([
        for (final x in sorted) [x.minute, x.avg, x.low, x.high, x.hrv],
      ]),
    );
    _decoded[key] = _decode(HealthDb.cached(key), codec);
    revision.value++;
  }

  /// Takes in the minutes of the all-day monitoring: rows of [epoch minute,
  /// mean, low, high, rmssd or -1]. A minute seen again replaces the old.
  static Future<Set<DateTime>> addOwn(List<List<num>> rows) async {
    final byDay = <DateTime, Map<int, HrMinute>>{};
    for (final r in rows) {
      if (r.length < 4) continue;
      final t = DateTime.fromMillisecondsSinceEpoch(r[0].toInt() * 60000);
      final day = t.atMidnight;
      final m = t.hour * 60 + t.minute;
      final hrv = r.length > 4 && r[4] >= 0 ? r[4].toDouble() : null;
      final held = byDay[day] ??= {
        for (final x in await _read(HealthDb.hrOwnKey(day.dayKey), HealthDb.hrOwn))
          x.minute: x,
      };
      held[m] = HrMinute(m, r[1].toDouble(), low: r[2].toInt(), high: r[3].toInt(), hrv: hrv);
    }
    for (final e in byDay.entries) {
      await _write(HealthDb.hrOwnKey(e.key.dayKey), HealthDb.hrOwn, e.value.values.toList());
    }
    return byDay.keys.toSet();
  }

  /// Keeps Health Connect's minutes of [day].
  static Future<void> setHealth(DateTime day, List<HrMinute> minutes) =>
      _write(HealthDb.hrHealthKey(day.dayKey), HealthDb.hrHealth, minutes);
}
