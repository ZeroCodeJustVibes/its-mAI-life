// its mAI life: one summary per night for the sleep tracker: when you went
// to bed and got up, the sleep stages, and a quality score.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/services/health_connect.dart';

/// A stretch of one stage, in minutes from the night's start.
typedef StageSpan = ({int from, int to, int type});

class SleepNight {
  const SleepNight({
    required this.day,
    required this.start,
    required this.end,
    required this.asleepMinutes,
    this.awakeMinutes = 0,
    this.lightMinutes = 0,
    this.deepMinutes = 0,
    this.remMinutes = 0,
    this.stages = const [],
    this.manual = false,
  });

  /// The day you woke up (dd-MM-yyyy).
  final String day;
  final DateTime start;
  final DateTime end;

  /// Asleep in total, naps of the same day included.
  final int asleepMinutes;
  final int awakeMinutes;
  final int lightMinutes;
  final int deepMinutes;
  final int remMinutes;
  final List<StageSpan> stages;

  /// Logged by hand rather than read from Health Connect.
  final bool manual;

  int get inBedMinutes => end.difference(start).inMinutes;
  bool get hasStages => deepMinutes + remMinutes + lightMinutes > 0;

  /// Share of the time in bed spent asleep, 0..1.
  double get efficiency => inBedMinutes <= 0
      ? 0
      : (asleepMinutes / inBedMinutes).clamp(0.0, 1.0).toDouble();

  /// Minutes after midnight, bedtime may be before (negative) or after it.
  int get bedMinute => _relative(start);
  int get wakeMinute => end.hour * 60 + end.minute;

  /// A bedtime as minutes from midnight: 23:30 is -30, 00:40 is 40.
  static int _relative(DateTime t) {
    final m = t.hour * 60 + t.minute;
    return m >= 12 * 60 ? m - 24 * 60 : m;
  }

  /// [main] is the night's longest session; [all] the day's sessions,
  /// whose sleep adds up.
  factory SleepNight.of(
    String day,
    SleepSession main,
    Iterable<SleepSession> all,
  ) {
    int stage(int type) => main.stage(type).inMinutes;
    var asleep = 0;
    for (final s in all) {
      asleep += s.asleep.inMinutes;
    }
    return SleepNight(
      day: day,
      start: main.start,
      end: main.end,
      asleepMinutes: asleep,
      awakeMinutes:
          stage(SleepStage.awake) +
          stage(SleepStage.awakeInBed) +
          stage(SleepStage.outOfBed),
      lightMinutes: stage(SleepStage.light) + stage(SleepStage.sleeping),
      deepMinutes: stage(SleepStage.deep),
      remMinutes: stage(SleepStage.rem),
      stages: [
        for (final s in main.stages)
          (
            from: s.start.difference(main.start).inMinutes,
            to: s.end.difference(main.start).inMinutes,
            type: s.type,
          ),
      ],
    );
  }

  Map<String, Object> toMap() => {
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
    'asleep': asleepMinutes,
    'awake': awakeMinutes,
    'light': lightMinutes,
    'deep': deepMinutes,
    'rem': remMinutes,
    if (stages.isNotEmpty)
      'stages': [
        for (final s in stages) ...[s.from, s.to, s.type],
      ],
    if (manual) 'manual': true,
  };

  static SleepNight? fromMap(String day, Object? m) {
    if (m is! Map) return null;
    try {
      int i(String k) => (m[k] as num?)?.toInt() ?? 0;
      final flat = [
        for (final v in (m['stages'] as List? ?? const [])) (v as num).toInt(),
      ];
      return SleepNight(
        day: day,
        start: DateTime.fromMillisecondsSinceEpoch(i('start')),
        end: DateTime.fromMillisecondsSinceEpoch(i('end')),
        asleepMinutes: i('asleep'),
        awakeMinutes: i('awake'),
        lightMinutes: i('light'),
        deepMinutes: i('deep'),
        remMinutes: i('rem'),
        stages: [
          for (var k = 0; k + 2 < flat.length; k += 3)
            (from: flat[k], to: flat[k + 1], type: flat[k + 2]),
        ],
        manual: m['manual'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

/// What the sleep tracker aims for: a duration, a bedtime and a wake time.
class SleepGoals {
  const SleepGoals({
    required this.minutes,
    required this.bedMinute,
    required this.wakeMinute,
  });

  final int minutes;

  /// Minutes after midnight (23:00 is 1380).
  final int bedMinute;
  final int wakeMinute;

  /// How far off a bedtime or wake time may be and still count as on time.
  static const slack = 30;

  int get bedRelative => bedMinute >= 12 * 60 ? bedMinute - 24 * 60 : bedMinute;

  /// Minutes the night's bedtime was off the goal (later is positive).
  int bedOffset(SleepNight n) => n.bedMinute - bedRelative;
  int wakeOffset(SleepNight n) => n.wakeMinute - wakeMinute;

  bool bedOnTime(SleepNight n) => bedOffset(n).abs() <= slack;
  bool wakeOnTime(SleepNight n) => wakeOffset(n).abs() <= slack;
  bool onTime(SleepNight n) => bedOnTime(n) && wakeOnTime(n);
}

/// A night's score from 0 to 100 and what went into it.
class SleepQuality {
  const SleepQuality({
    required this.score,
    required this.duration,
    required this.efficiency,
    required this.stages,
    required this.timing,
  });

  final int score;

  /// Each part from 0 to 1.
  final double duration;
  final double efficiency;
  final double? stages;
  final double timing;

  /// Long enough (40), little time awake in bed (25), enough deep and REM
  /// sleep (20) and close to the planned bedtime (15). Without stages their
  /// share goes to duration and efficiency.
  factory SleepQuality.of(SleepNight n, SleepGoals g) {
    double clamp01(double v) => v.clamp(0.0, 1.0).toDouble();
    final duration = g.minutes <= 0
        ? 1.0
        : clamp01(n.asleepMinutes / g.minutes);
    final efficiency = clamp01((n.efficiency - 0.70) / 0.25);
    final restorative = n.asleepMinutes <= 0
        ? 0.0
        : (n.deepMinutes + n.remMinutes) / n.asleepMinutes;
    final stages = n.hasStages ? clamp01((restorative - 0.25) / 0.20) : null;
    final timing = clamp01(1 - math.max(0, g.bedOffset(n).abs() - 15) / 75);
    final raw = stages == null
        ? duration * 50 + efficiency * 35 + timing * 15
        : duration * 40 + efficiency * 25 + stages * 20 + timing * 15;
    return SleepQuality(
      score: raw.round().clamp(0, 100),
      duration: duration,
      efficiency: efficiency,
      stages: stages,
      timing: timing,
    );
  }
}

class SleepNights {
  const SleepNights._();

  static const key = 'lifeSleepNights';
  static const keep = 400;

  static final revision = ValueNotifier(0);

  static Map<String, SleepNight> all() {
    final raw = LocalStore.setting<Map<dynamic, dynamic>>(key, const {});
    return {
      for (final e in raw.entries)
        if (SleepNight.fromMap('${e.key}', e.value) case final n?) n.day: n,
    };
  }

  /// Nights, oldest first.
  static List<SleepNight> sorted() =>
      all().values.toList()
        ..sort((a, b) => dayKeyEpoch(a.day).compareTo(dayKeyEpoch(b.day)));

  static SleepNight? on(DateTime day) => all()[day.dayKey];

  /// Merges [nights] in, keeping nights logged by hand unless Health
  /// Connect brings the same night, and drops nights older than [keep].
  static Future<void> save(Iterable<SleepNight> nights) async {
    if (nights.isEmpty) return;
    final floor = AppClock.today().addDays(-keep).epochDay;
    final merged = {...all(), for (final n in nights) n.day: n}
      ..removeWhere((k, _) => dayKeyEpoch(k) < floor);
    await LocalStore.writeSetting(key, {
      for (final e in merged.entries) e.key: e.value.toMap(),
    });
    revision.value++;
  }

  static Future<void> remove(String day) async {
    final rest = all()..remove(day);
    await LocalStore.writeSetting(key, {
      for (final e in rest.entries) e.key: e.value.toMap(),
    });
    revision.value++;
  }

  /// Sessions grouped by the day you woke up, one summary each.
  static List<SleepNight> fromSessions(List<SleepSession> sessions) {
    final byDay = <String, List<SleepSession>>{};
    for (final s in sessions) {
      final day = s.end
          .subtract(Duration(hours: AppClock.cutoffHour))
          .atMidnight
          .dayKey;
      (byDay[day] ??= []).add(s);
    }
    return [
      for (final e in byDay.entries)
        SleepNight.of(
          e.key,
          e.value.reduce((a, b) => a.inBed >= b.inBed ? a : b),
          e.value,
        ),
    ];
  }

  /// Nights in a row, up to the last one, whose bedtime and wake time were
  /// both on time.
  static int onTimeRun(List<SleepNight> nights, SleepGoals goals) {
    var run = 0;
    int? next;
    for (final n in nights.reversed) {
      final day = dayKeyEpoch(n.day);
      // A night without data in between ends the run.
      if (next != null && next - day > 1) break;
      if (!goals.onTime(n)) break;
      run++;
      next = day;
    }
    return run;
  }
}
