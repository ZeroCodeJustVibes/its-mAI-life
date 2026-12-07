// its mAI life: the health database. Everything wearables, Health Connect
// and recordings measure is kept for good, in two stores of its own:
//
// * days: one small summary per stream and day (heart rate range, the
//   night's sleep, vitals, activity, steps). Held in memory, written one
//   day at a time, so a sync no longer rewrites years of history.
// * raw: dense data as compact binary records (heart rate minute by
//   minute, workout courses), read from disk only when shown, with a
//   small cache.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:its_mai_life/core/database/health_codec.dart';
import 'package:its_mai_life/core/database/local_store.dart';

class HealthDb {
  const HealthDb._();

  static const _daysBox = 'health_days';
  static const _rawBox = 'health_raw';

  /// Day streams kept in settings before the database, by their key.
  static const legacyDayKeys = [
    'lifeHeartDays',
    'lifeSleepNights',
    'lifeVitalsNights',
    'lifeActivityDays',
    'lifeStepDays',
  ];

  static Box? _days;
  static LazyBox? _raw;

  /// Bumps on every write.
  static final revision = ValueNotifier(0);

  static final _index = <String, Map<String, Map<dynamic, dynamic>>>{};
  static final _cache = <String, Uint8List>{};
  static const _cacheSize = 96;

  /// Changes whenever everything may have changed at once (opened,
  /// wiped, a backup taken in), so holders of decoded data start over.
  static int generation = 0;

  static bool get isOpen => _days?.isOpen == true && _raw?.isOpen == true;

  static Future<void> init() async {
    _days = await Hive.openBox(_daysBox);
    _raw = await Hive.openLazyBox(_rawBox);
    _index.clear();
    _cache.clear();
    generation++;
    await _migrate();
  }

  static Box get _d => _days!;
  static LazyBox get _r => _raw!;

  static String _dayKey(String stream, String day) => '$stream|$day';

  // ---- day summaries ----------------------------------------------------

  /// All days of [stream], by day key.
  static Map<String, Map<dynamic, dynamic>> days(String stream) {
    if (!isOpen) return const {};
    return _index[stream] ??= () {
      final prefix = '$stream|';
      final out = <String, Map<dynamic, dynamic>>{};
      for (final k in _d.keys) {
        if (k is! String || !k.startsWith(prefix)) continue;
        final v = _d.get(k);
        if (v is Map) out[k.substring(prefix.length)] = v;
      }
      return out;
    }();
  }

  static Map<dynamic, dynamic>? day(String stream, String day) =>
      days(stream)[day];

  /// Writes [values] (day key → summary), leaving the other days alone.
  static Future<void> putDays(
    String stream,
    Map<String, Map<String, Object>> values,
  ) async {
    if (values.isEmpty || !isOpen) return;
    await _d.putAll({
      for (final e in values.entries) _dayKey(stream, e.key): e.value,
    });
    final index = _index[stream];
    if (index != null) index.addAll(values);
    revision.value++;
  }

  static Future<void> removeDay(String stream, String day) async {
    if (!isOpen) return;
    await _d.delete(_dayKey(stream, day));
    _index[stream]?.remove(day);
    revision.value++;
  }

  // ---- dense records ----------------------------------------------------

  static Iterable<String> rawKeys(String prefix) =>
      isOpen ? _r.keys.whereType<String>().where((k) => k.startsWith(prefix)) : const [];

  static bool hasRaw(String key) => isOpen && _r.containsKey(key);

  /// The record under [key] if it was read or written lately.
  static Uint8List? cached(String key) {
    final v = _cache.remove(key);
    if (v != null) _cache[key] = v;
    return v;
  }

  static void _remember(String key, Uint8List v) {
    _cache.remove(key);
    _cache[key] = v;
    while (_cache.length > _cacheSize) {
      _cache.remove(_cache.keys.first);
    }
  }

  static Future<Uint8List?> raw(String key) async {
    if (cached(key) case final v?) return v;
    if (!isOpen) return null;
    final v = await _r.get(key);
    if (v is! Uint8List) return null;
    _remember(key, v);
    return v;
  }

  static Future<void> putRaw(String key, Uint8List value) async {
    if (!isOpen) return;
    await _r.put(key, value);
    _remember(key, value);
    revision.value++;
  }

  static Future<void> deleteRaw(String key) async {
    if (!isOpen) return;
    await _r.delete(key);
    _cache.remove(key);
    revision.value++;
  }

  // ---- size, backup -----------------------------------------------------

  /// How much is kept: day summaries, dense records and the bytes the
  /// database takes on disk.
  static Future<({int days, int records, int bytes})> size() async {
    if (!isOpen) return (days: 0, records: 0, bytes: 0);
    var bytes = 0;
    for (final path in [_d.path, _r.path]) {
      if (path == null) continue;
      try {
        bytes += await File(path).length();
      } on FileSystemException {
        continue;
      }
    }
    return (days: _d.length, records: _r.length, bytes: bytes);
  }

  /// Everything, for a backup: summaries as they are, records in base64.
  static Future<Map<String, Object>> export() async {
    if (!isOpen) return const {};
    final raw = <String, String>{};
    for (final k in _r.keys) {
      final v = await _r.get(k);
      if (v is Uint8List) raw['$k'] = base64Encode(v);
    }
    return {
      'days': {
        for (final k in _d.keys)
          if (_d.get(k) is Map) '$k': _d.get(k) as Map,
      },
      'raw': raw,
    };
  }

  /// Takes a backup's health data in; what the backup has replaces the
  /// same days and records here, the rest stays.
  static Future<void> import(Object? data) async {
    if (data is! Map || !isOpen) return;
    final days = data['days'];
    if (days is Map) {
      await _d.putAll({
        for (final e in days.entries)
          if (e.value is Map) '${e.key}': e.value,
      });
    }
    final raw = data['raw'];
    if (raw is Map) {
      for (final e in raw.entries) {
        if (e.value is! String) continue;
        try {
          await _r.put('${e.key}', base64Decode(e.value as String));
        } on FormatException {
          continue;
        }
      }
    }
    _index.clear();
    _cache.clear();
    generation++;
    revision.value++;
  }

  // ---- record kinds ----------------------------------------------------

  /// The strap's own minutes of a day: minute, mean, low, high, HRV.
  static const hrOwn = RowCodec([1, 10, 1, 1, 10]);

  /// Health Connect's minutes of a day: minute, mean.
  static const hrHealth = RowCodec([1, 10]);

  static String hrOwnKey(String day) => 'hr.own|$day';
  static String hrHealthKey(String day) => 'hr.hc|$day';
  static String workoutKey(String id) => 'workout|$id';

  // ---- moving over ------------------------------------------------------

  /// Moves what was kept in settings before the database in, once.
  static Future<void> _migrate() async {
    for (final key in legacyDayKeys) {
      final old = LocalStore.setting<Object?>(key, null);
      if (old is! Map) continue;
      await _putLegacyDays(key, old);
      await LocalStore.removeSetting(key);
    }
    final minutes = LocalStore.setting<Object?>('lifeHrMinutes', null);
    if (minutes is Map) {
      await _putLegacyMinutes(minutes);
      await LocalStore.removeSetting('lifeHrMinutes');
    }
    final series = LocalStore.setting<Object?>('lifeWorkoutSeries', null);
    if (series is Map) {
      await _putLegacySeries(series);
      await LocalStore.removeSetting('lifeWorkoutSeries');
    }
  }

  static Future<void> _putLegacyDays(String key, Map<dynamic, dynamic> old) =>
      putDays(key, {
        for (final e in old.entries)
          if (e.value is Map) '${e.key}': Map<String, Object>.from(e.value as Map),
      });

  static List<List<num>> _rows(Object? flat, int width) {
    if (flat is! List) return const [];
    return [
      for (var i = 0; i + width - 1 < flat.length; i += width)
        [for (var c = 0; c < width; c++) (flat[i + c] as num? ?? 0)],
    ];
  }

  static Future<void> _putLegacyMinutes(Map<dynamic, dynamic> old) async {
    for (final e in old.entries) {
      if (e.value is! Map) continue;
      final day = '${e.key}';
      final v = e.value as Map;
      final own = _rows(v['own'], 5);
      if (own.isNotEmpty) {
        await putRaw(hrOwnKey(day), hrOwn.encode([
          for (final r in own) [r[0], r[1], r[2], r[3], r[4] < 0 ? null : r[4]],
        ]));
      }
      final hc = _rows(v['hc'], 2);
      if (hc.isNotEmpty) await putRaw(hrHealthKey(day), hrHealth.encode(hc));
    }
  }

  static Future<void> _putLegacySeries(Map<dynamic, dynamic> old) async {
    for (final e in old.entries) {
      if (e.value is! Map) continue;
      await putRaw(workoutKey('${e.key}'), SeriesCodec.encode({
        for (final k in (e.value as Map).entries)
          if (k.value is List) '${k.key}': (k.value as List).whereType<num>().toList(),
      }));
    }
  }

  /// Forgets everything kept.
  static Future<void> wipe() async {
    if (!isOpen) return;
    await _d.clear();
    await _r.clear();
    _index.clear();
    _cache.clear();
    generation++;
    revision.value++;
  }

  /// Settings a backup made before the database may still carry.
  static Future<void> importLegacy(Map<String, Object?> settings) async {
    for (final key in legacyDayKeys) {
      if (settings[key] case final Map old) await _putLegacyDays(key, old);
    }
    if (settings['lifeHrMinutes'] case final Map old) await _putLegacyMinutes(old);
    if (settings['lifeWorkoutSeries'] case final Map old) await _putLegacySeries(old);
  }
}
