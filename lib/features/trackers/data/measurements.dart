// its mAI life: readings for the measurement trackers (weight, body fat,
// blood glucose, temperature, VO2 max, symptoms, caffeine and alcohol),
// entered by hand or read from Health Connect, and day summaries for the
// night's vitals and the day's activity.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/services/health_connect.dart';

/// One reading.
class Measurement {
  const Measurement({
    required this.id,
    required this.at,
    required this.value,
    this.tag = '',
    this.note = '',
  });

  final String id;
  final DateTime at;
  final double value;

  /// What the reading belongs to: a glucose reading's meal relation, a
  /// symptom's name or a drink's kind.
  final String tag;
  final String note;

  /// Read from Health Connect rather than entered by hand.
  bool get fromHealth => id.startsWith('hc-');

  Map<String, Object> toMap() => {
    'id': id,
    'at': at.millisecondsSinceEpoch,
    'v': value,
    if (tag.isNotEmpty) 'tag': tag,
    if (note.isNotEmpty) 'note': note,
  };

  static Measurement? fromMap(Object? m) {
    if (m is! Map) return null;
    try {
      return Measurement(
        id: '${m['id']}',
        at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
        value: (m['v'] as num).toDouble(),
        tag: '${m['tag'] ?? ''}',
        note: '${m['note'] ?? ''}',
      );
    } catch (_) {
      return null;
    }
  }

  static String newId() =>
      DateTime.now().microsecondsSinceEpoch.toRadixString(36);
}

/// The kinds of readings, each stored under its own key.
enum MeasureType {
  weight,
  bodyFat,
  glucose,
  temperature,
  vo2max,
  symptom,
  drink,
  medication,
  meal,
  allergy;

  String get key => 'lifeMeasure_$name';
}

class Measurements {
  const Measurements._();

  static final revision = ValueNotifier(0);

  /// Readings of [type], oldest first.
  static List<Measurement> of(MeasureType type) {
    final raw = LocalStore.setting<List<dynamic>>(type.key, const []);
    return [for (final m in raw) ?Measurement.fromMap(m)]
      ..sort((a, b) => a.at.compareTo(b.at));
  }

  static Measurement? latest(MeasureType type) {
    final list = of(type);
    return list.isEmpty ? null : list.last;
  }

  static Future<void> _write(MeasureType type, List<Measurement> list) async {
    await LocalStore.writeSetting(type.key, [for (final m in list) m.toMap()]);
    revision.value++;
  }

  static Future<void> save(MeasureType type, Measurement m) => _write(type, [
    for (final o in of(type))
      if (o.id != m.id) o,
    m,
  ]);

  static Future<void> remove(MeasureType type, String id) => _write(type, [
    for (final o in of(type))
      if (o.id != id) o,
  ]);

  /// Replaces the Health Connect readings between [from] and now with
  /// [samples]; readings entered by hand stay.
  static Future<void> mergeHealth(
    MeasureType type,
    DateTime from,
    List<HealthSample> samples, {
    String Function(HealthSample)? tag,
  }) async {
    final kept = [
      for (final m in of(type))
        if (!m.fromHealth || m.at.isBefore(from)) m,
    ];
    await _write(type, [
      ...kept,
      for (final s in samples)
        Measurement(
          id: 'hc-${s.time.millisecondsSinceEpoch}',
          at: s.time,
          value: s.value,
          tag: tag?.call(s) ?? '',
        ),
    ]);
  }
}

/// Means per day, for charts: the readings of each day from [first].
List<double?> dailyMeans(List<Measurement> list, DateTime first, int days) {
  final sums = List<double>.filled(days, 0);
  final counts = List<int>.filled(days, 0);
  for (final m in list) {
    final i = m.at.atMidnight.difference(first).inDays;
    if (i < 0 || i >= days) continue;
    sums[i] += m.value;
    counts[i]++;
  }
  return [
    for (var i = 0; i < days; i++) counts[i] == 0 ? null : sums[i] / counts[i],
  ];
}

/// A trailing average over [window] days of the days that have a value.
List<double?> rollingMean(List<double?> values, int window) => [
  for (var i = 0; i < values.length; i++)
    () {
      final part = [
        for (var k = math.max(0, i - window + 1); k <= i; k++) ?values[k],
      ];
      return part.isEmpty || values[i] == null
          ? null
          : part.reduce((a, b) => a + b) / part.length;
    }(),
];

/// Change per week of the readings in the last [days] days (least-squares
/// slope), or null with fewer than three readings spanning a week.
double? weeklyChange(List<Measurement> list, {int days = 28}) {
  final since = DateTime.now().subtract(Duration(days: days));
  final recent = list.where((m) => m.at.isAfter(since)).toList();
  if (recent.length < 3) return null;
  if (recent.last.at.difference(recent.first.at).inDays < 7) return null;
  final x0 = recent.first.at.millisecondsSinceEpoch;
  final xs = [
    for (final m in recent) (m.at.millisecondsSinceEpoch - x0) / 86400000,
  ];
  final ys = [for (final m in recent) m.value];
  final mx = xs.reduce((a, b) => a + b) / xs.length;
  final my = ys.reduce((a, b) => a + b) / ys.length;
  var num = 0.0;
  var den = 0.0;
  for (var i = 0; i < xs.length; i++) {
    num += (xs[i] - mx) * (ys[i] - my);
    den += (xs[i] - mx) * (xs[i] - mx);
  }
  return den == 0 ? null : num / den * 7;
}

/// The night's blood oxygen and breathing rate, by the day you woke up.
class VitalsNight {
  const VitalsNight({this.spo2, this.spo2Min, this.breathing});

  /// Mean and lowest blood oxygen, %.
  final double? spo2;
  final double? spo2Min;

  /// Breaths per minute.
  final double? breathing;

  bool get isEmpty => spo2 == null && breathing == null;

  Map<String, num> toMap() => {
    if (spo2 != null) 'spo2': spo2!,
    if (spo2Min != null) 'spo2Min': spo2Min!,
    if (breathing != null) 'br': breathing!,
  };

  factory VitalsNight.fromMap(Map<dynamic, dynamic> m) => VitalsNight(
    spo2: (m['spo2'] as num?)?.toDouble(),
    spo2Min: (m['spo2Min'] as num?)?.toDouble(),
    breathing: (m['br'] as num?)?.toDouble(),
  );

  /// Summarises the readings taken between [start] and [end].
  static VitalsNight of(
    List<HealthSample> spo2,
    List<HealthSample> breathing,
    DateTime start,
    DateTime end,
  ) {
    List<double> inside(List<HealthSample> s) => [
      for (final x in s)
        if (!x.time.isBefore(start) && !x.time.isAfter(end)) x.value,
    ];
    double? mean(List<double> v) =>
        v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
    final o = inside(spo2);
    final b = inside(breathing);
    return VitalsNight(
      spo2: mean(o),
      spo2Min: o.isEmpty ? null : o.reduce(math.min),
      breathing: mean(b),
    );
  }
}

/// Day summaries kept on the phone for [keep] days, by day key.
class DayStore<T> {
  DayStore(this.key, this.toMap, this.fromMap);

  /// The stream's name in the health database.
  final String key;
  final Map<String, num> Function(T) toMap;
  final T Function(Map<dynamic, dynamic>) fromMap;

  Map<String, T> all() => {
    for (final e in HealthDb.days(key).entries) e.key: fromMap(e.value),
  };

  T? on(DateTime day) => switch (HealthDb.day(key, day.dayKey)) {
    final m? => fromMap(m),
    null => null,
  };

  /// Writes [days]; every day is kept.
  Future<void> save(Map<String, T> days) async {
    if (days.isEmpty) return;
    await HealthDb.putDays(key, {
      for (final e in days.entries) e.key: Map<String, Object>.from(toMap(e.value)),
    });
    Measurements.revision.value++;
  }
}

final vitalsNights = DayStore<VitalsNight>(
  'lifeVitalsNights',
  (v) => v.toMap(),
  VitalsNight.fromMap,
);

final activityDays = DayStore<ActivityDay>(
  'lifeActivityDays',
  (v) => v.toMap(),
  ActivityDay.fromMap,
);

/// Kinds of drinks for the caffeine and alcohol tracker, with what one
/// usually holds: mg caffeine or standard drinks (10 g alcohol).
enum DrinkKind {
  coffee(true, 80),
  espresso(true, 60),
  tea(true, 40),
  energy(true, 80),
  cola(true, 35),
  beer(false, 1.0),
  wine(false, 1.2),
  spirits(false, 1.0),
  cocktail(false, 1.5),
  mate(true, 100);

  const DrinkKind(this.caffeine, this.amount);

  /// Caffeine (amount in mg) or alcohol (amount in standard drinks).
  final bool caffeine;
  final double amount;

  static DrinkKind? byName(String name) => values.asNameMap()[name];
}

/// Caffeine (mg) and alcohol (standard drinks) of one day's drinks.
({double caffeine, double alcohol, DateTime? lastCaffeine}) drinksOn(
  List<Measurement> drinks,
  DateTime day,
) {
  var caffeine = 0.0;
  var alcohol = 0.0;
  DateTime? last;
  for (final d in drinks) {
    if (d.at.atMidnight != day) continue;
    final caffeinated = isCaffeineTag(d.tag);
    if (caffeinated == null) continue;
    if (caffeinated) {
      caffeine += d.value;
      if (last == null || d.at.isAfter(last)) last = d.at;
    } else {
      alcohol += d.value;
    }
  }
  return (caffeine: caffeine, alcohol: alcohol, lastCaffeine: last);
}

/// Whether a drink's tag is caffeine (true) or alcohol (false): a built-in
/// kind's name, or `caf:<id>` / `alc:<id>` for your own drinks.
bool? isCaffeineTag(String tag) {
  if (tag.startsWith('caf:')) return true;
  if (tag.startsWith('alc:')) return false;
  return DrinkKind.byName(tag)?.caffeine;
}

/// Glucose meal relations as Health Connect numbers them.
enum GlucoseContext {
  general,
  fasting,
  beforeMeal,
  afterMeal;

  static GlucoseContext fromHealth(int meal) => switch (meal) {
    2 => fasting,
    3 => beforeMeal,
    4 => afterMeal,
    _ => general,
  };

  static GlucoseContext byName(String name) =>
      values.asNameMap()[name] ?? general;

  /// The usual target range for people without diabetes, mmol/l.
  (double, double) get range => switch (this) {
    fasting || beforeMeal => (3.9, 5.5),
    afterMeal => (3.9, 7.8),
    general => (3.9, 7.8),
  };
}

/// mmol/l to mg/dL.
const glucoseMgPerMmol = 18.016;
