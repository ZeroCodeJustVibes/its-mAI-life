// its mAI life: everything the Helio Strap measured through a day, kept in
// full rather than as day averages: stress, blood oxygen, HRV, skin
// temperature and breathing as they came, the naps with their stages, and
// the breathing disturbances of the night.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';

/// One reading at [minute] of its day (0..1439).
typedef DayPoint = ({int minute, double value});

/// A blood oxygen reading; [kind] 0 by hand, 1 automatic, 2 asleep.
typedef OxygenPoint = ({int minute, double value, int kind});

/// A nap and its stages (Health Connect stage codes).
@immutable
class Nap {
  const Nap(this.start, this.end, [this.stages = const []]);

  final DateTime start;
  final DateTime end;
  final List<({DateTime start, DateTime end, int type})> stages;

  Duration get length => end.difference(start);
}

/// The strap's breathing disturbances in one night: dips in blood oxygen.
typedef Disturbances = ({int events, double? perHour, int? score});

@immutable
class StrapSeries {
  const StrapSeries({
    this.stress = const [],
    this.oxygen = const [],
    this.hrv = const [],
    this.skin = const [],
    this.breath = const [],
    this.naps = const [],
    this.disturbances,
  });

  final List<DayPoint> stress;
  final List<OxygenPoint> oxygen;

  /// RMSSD in ms (SDNN where the strap gave only that).
  final List<DayPoint> hrv;

  /// Skin temperature, °C.
  final List<DayPoint> skin;

  /// Breaths per minute, asleep.
  final List<DayPoint> breath;
  final List<Nap> naps;
  final Disturbances? disturbances;

  bool get isEmpty =>
      stress.isEmpty &&
      oxygen.isEmpty &&
      hrv.isEmpty &&
      skin.isEmpty &&
      breath.isEmpty &&
      naps.isEmpty &&
      disturbances == null;

  Duration get napTime => naps.fold(Duration.zero, (a, n) => a + n.length);

  static List<int> _flat(List<DayPoint> p, int scale) => [
    for (final x in p) ...[x.minute, (x.value * scale).round()],
  ];

  static List<DayPoint> _points(Object? raw, int scale) {
    final l = raw is List ? raw : const [];
    return [
      for (var i = 0; i + 1 < l.length; i += 2) (minute: (l[i] as num).toInt(), value: (l[i + 1] as num) / scale),
    ];
  }

  Map<String, Object> toMap() => {
    if (stress.isNotEmpty) 'stress': _flat(stress, 1),
    if (oxygen.isNotEmpty)
      'spo2': [
        for (final x in oxygen) ...[x.minute, x.value.round(), x.kind],
      ],
    if (hrv.isNotEmpty) 'hrv': _flat(hrv, 10),
    if (skin.isNotEmpty) 'skin': _flat(skin, 100),
    if (breath.isNotEmpty) 'breath': _flat(breath, 1),
    if (naps.isNotEmpty)
      'naps': [
        for (final n in naps)
          [
            n.start.millisecondsSinceEpoch,
            n.end.millisecondsSinceEpoch,
            for (final s in n.stages) ...[s.start.millisecondsSinceEpoch, s.end.millisecondsSinceEpoch, s.type],
          ],
      ],
    if (disturbances case final d?) 'osa': [d.events, d.perHour ?? -1, d.score ?? -1],
  };

  factory StrapSeries.fromMap(Map<dynamic, dynamic> m) {
    final o = m['spo2'] is List ? m['spo2'] as List : const [];
    DateTime ms(Object v) => DateTime.fromMillisecondsSinceEpoch((v as num).toInt());
    final osa = m['osa'] is List ? m['osa'] as List : null;
    return StrapSeries(
      stress: _points(m['stress'], 1),
      oxygen: [
        for (var i = 0; i + 2 < o.length; i += 3)
          (minute: (o[i] as num).toInt(), value: (o[i + 1] as num).toDouble(), kind: (o[i + 2] as num).toInt()),
      ],
      hrv: _points(m['hrv'], 10),
      skin: _points(m['skin'], 100),
      breath: _points(m['breath'], 1),
      naps: [
        for (final n in (m['naps'] is List ? m['naps'] as List : const []))
          if (n is List && n.length >= 2)
            Nap(ms(n[0]), ms(n[1]), [
              for (var i = 2; i + 2 < n.length; i += 3)
                (start: ms(n[i]), end: ms(n[i + 1]), type: (n[i + 2] as num).toInt()),
            ]),
      ],
      disturbances: osa == null || osa.length < 3
          ? null
          : (
              events: (osa[0] as num).toInt(),
              perHour: (osa[1] as num) < 0 ? null : (osa[1] as num).toDouble(),
              score: (osa[2] as num) < 0 ? null : (osa[2] as num).toInt(),
            ),
    );
  }

  /// This day with [other]'s readings added; a reading at the same minute is
  /// replaced, naps by their start.
  StrapSeries merge(StrapSeries other) {
    List<T> join<T>(List<T> a, List<T> b, int Function(T) key) {
      final out = {for (final x in a) key(x): x, for (final x in b) key(x): x};
      return (out.keys.toList()..sort()).map((k) => out[k] as T).toList();
    }

    int at(DayPoint p) => p.minute;
    return StrapSeries(
      stress: join(stress, other.stress, at),
      oxygen: join(oxygen, other.oxygen, (p) => p.minute * 4 + p.kind),
      hrv: join(hrv, other.hrv, at),
      skin: join(skin, other.skin, at),
      breath: join(breath, other.breath, at),
      naps: join(naps, other.naps, (n) => n.start.millisecondsSinceEpoch),
      disturbances: other.disturbances ?? disturbances,
    );
  }
}

class StrapSeriesStore {
  const StrapSeriesStore._();

  static const key = 'lifeStrapSeries';

  static StrapSeries? on(DateTime day) => switch (HealthDb.day(key, day.dayKey)) {
    final m? => StrapSeries.fromMap(m),
    null => null,
  };

  static Map<String, StrapSeries> all() => {
    for (final e in HealthDb.days(key).entries) e.key: StrapSeries.fromMap(e.value),
  };

  /// Adds [days] to what is kept.
  static Future<void> add(Map<String, StrapSeries> days) async {
    if (days.isEmpty) return;
    await HealthDb.putDays(key, {
      for (final e in days.entries)
        e.key: switch (HealthDb.day(key, e.key)) {
          final m? => StrapSeries.fromMap(m).merge(e.value),
          null => e.value,
        }.toMap(),
    });
    Measurements.revision.value++;
  }
}
