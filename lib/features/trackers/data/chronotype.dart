// its mAI life: your chronotype as the Munich ChronoType Questionnaire counts
// it (Roenneberg et al. 2003, 2012), from the nights kept instead of asked:
// the midpoint of sleep on free days, corrected for the sleep you catch up on
// then (MSFsc), and the social jetlag between work and free days. Plus the
// rhythm plan: from where you wake now toward a goal, a quarter of an hour at
// a time, once the current step has held for a few days; bedtime follows from
// your sleep need.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/planner/data/day_planner.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';

enum Chronotype { veryEarly, early, intermediate, late, veryLate }

typedef ChronotypeView = ({
  /// Mid-sleep on free and work days, hours after midnight (−1 is 23:00).
  double msf,
  double msw,

  /// Mid-sleep on free days corrected for catching up on sleep.
  double msfsc,

  /// Mean sleep on work and free days, hours.
  double sleepWork,
  double sleepFree,

  /// |msf − msw|, hours.
  double socialJetlag,
  int workNights,
  int freeNights,
  Chronotype type,
});

abstract final class Chronotypes {
  /// Mid-sleep (MSFsc) at the middle of each type, hours after midnight.
  static const centre = {
    Chronotype.veryEarly: 2.0,
    Chronotype.early: 3.0,
    Chronotype.intermediate: 4.0,
    Chronotype.late: 5.0,
    Chronotype.veryLate: 6.0,
  };

  /// The type of a corrected mid-sleep: hour-wide bands around [centre].
  static Chronotype of(double msfsc) => msfsc < 2.5
      ? Chronotype.veryEarly
      : msfsc < 3.5
      ? Chronotype.early
      : msfsc < 4.5
      ? Chronotype.intermediate
      : msfsc < 5.5
      ? Chronotype.late
      : Chronotype.veryLate;

  /// A day off: the weekend or a day marked free in the day planner.
  static bool isFree(DateTime day) => day.weekday >= DateTime.saturday || PlannerPrefs.isOffDay(day);

  /// Hours after midnight of [t], counted from noon the day before (so 23:00
  /// is −1 and 03:00 is 3).
  static double _hours(DateTime t, DateTime day) => t.difference(day).inMinutes / 60;

  /// The chronotype from the last [days] nights: needs 3 work and 2 free
  /// nights.
  static ChronotypeView? analyse(
    DateTime today, {
    Map<String, SleepNight>? nights,
    int days = 28,
    bool Function(DateTime day)? free,
  }) {
    final all = nights ?? SleepNights.all();
    final isFreeDay = free ?? isFree;
    final work = <({double mid, double sleep})>[];
    final off = <({double mid, double sleep})>[];
    for (var i = 0; i < days; i++) {
      final d = today.addDays(-i);
      final n = all[d.dayKey];
      if (n == null || n.asleepMinutes < 180) continue;
      final mid = n.start.add(n.end.difference(n.start) ~/ 2);
      final entry = (mid: _hours(mid, d), sleep: n.asleepMinutes / 60);
      (isFreeDay(d) ? off : work).add(entry);
    }
    if (work.length < 3 || off.length < 2) return null;
    double mean(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;
    final msw = mean(work.map((e) => e.mid));
    final msf = mean(off.map((e) => e.mid));
    final sdw = mean(work.map((e) => e.sleep));
    final sdf = mean(off.map((e) => e.sleep));
    final week = (5 * sdw + 2 * sdf) / 7;
    final msfsc = sdf > sdw ? msf - (sdf - week) / 2 : msf;
    return (
      msf: msf,
      msw: msw,
      msfsc: msfsc,
      sleepWork: sdw,
      sleepFree: sdf,
      socialJetlag: (msf - msw).abs(),
      workNights: work.length,
      freeNights: off.length,
      type: of(msfsc),
    );
  }

  /// The wake time (minutes after midnight) that puts the middle of
  /// [needMinutes] of sleep at the [goal]'s centre.
  static int wakeFor(Chronotype goal, int needMinutes) =>
      ((centre[goal]! * 60 + needMinutes / 2).round() / 15).round() * 15;
}

/// The rhythm tracker's settings and where its plan stands.
class RhythmPrefs {
  const RhythmPrefs._();

  static const key = 'lifeRhythm';

  static Map<String, dynamic> get _map => LocalStore.settingMap(key);

  /// The wake time to reach, minutes after midnight; null before one is set.
  static int? get targetWake => (_map['target'] as num?)?.toInt();

  /// The goal chosen as a chronotype, when it was (else a time by hand).
  static Chronotype? get goal => switch (_map['goal']) {
    final String g => Chronotype.values.where((c) => c.name == g).firstOrNull,
    _ => null,
  };

  /// The current step's wake time; null until the plan starts.
  static int? get step => (_map['step'] as num?)?.toInt();

  /// The day the step last moved.
  static String? get movedOn => _map['moved'] as String?;

  /// Minutes a step moves, and days it has to hold first.
  static int get stepMinutes => (_map['stepMinutes'] as num?)?.toInt() ?? 15;
  static int get holdDays => (_map['hold'] as num?)?.toInt() ?? 3;

  /// Whether the profile's wake and bed goals follow the plan.
  static bool get followGoals => _map['follow'] != false;

  static Future<void> _write(Map<String, Object?> changes) async {
    final m = <String, Object>{..._map.cast<String, Object>()};
    for (final e in changes.entries) {
      if (e.value == null) {
        m.remove(e.key);
      } else {
        m[e.key] = e.value!;
      }
    }
    await LocalStore.writeSetting(key, m);
  }

  /// Sets the goal: a chronotype (its wake time from [needMinutes]) or a
  /// wake time by hand. The plan starts again from where you wake now.
  static Future<void> setGoal({Chronotype? goal, int? wake, required int needMinutes}) => _write({
    'goal': goal?.name,
    'target': wake ?? (goal == null ? null : Chronotypes.wakeFor(goal, needMinutes)),
    'step': null,
    'moved': null,
  });

  static Future<void> setPace({int? stepMinutes, int? holdDays, bool? followGoals}) => _write({
    'stepMinutes': ?stepMinutes,
    'hold': ?holdDays,
    'follow': ?followGoals,
  });

  static Future<void> _setStep(int step, DateTime on) => _write({'step': step, 'moved': on.dayKey});
}

typedef RhythmPlan = ({
  /// Wake time and bedtime to keep now, minutes after midnight.
  int wake,
  int bed,
  int target,

  /// Days of the current step kept so far (woke within 20 min).
  int held,

  /// Days to the goal at this pace, roughly.
  int daysLeft,
  bool reached,
});

abstract final class Rhythm {
  /// How far off the step a wake time may be and still count as kept.
  static const slack = 20;

  /// Falling asleep takes about a quarter of an hour.
  static const latency = 15;

  /// The median wake time of the last 7 nights, or null.
  static int? usualWake(DateTime today, Map<String, SleepNight> nights) {
    final w = [
      for (var i = 0; i < 7; i++)
        if (nights[today.addDays(-i).dayKey] case final n?) n.wakeMinute,
    ]..sort();
    return w.isEmpty ? null : w[w.length ~/ 2];
  }

  static bool kept(SleepNight? n, int step) => n != null && (n.wakeMinute - step).abs() <= slack;

  /// The plan on [today], moving the step when it has held long enough.
  /// Null without a goal or without nights to start from.
  static Future<RhythmPlan?> advance(
    DateTime today, {
    required int needMinutes,
    Map<String, SleepNight>? nights,
  }) async {
    final target = RhythmPrefs.targetWake;
    if (target == null) return null;
    final all = nights ?? SleepNights.all();
    var step = RhythmPrefs.step;
    if (step == null) {
      final usual = usualWake(today, all);
      if (usual == null) return null;
      step = (usual / 15).round() * 15;
      await RhythmPrefs._setStep(step, today);
    }
    final hold = RhythmPrefs.holdDays;
    final size = RhythmPrefs.stepMinutes;
    final moved = RhythmPrefs.movedOn;
    final since = moved == null ? hold : today.difference(parseDayKey(moved)).inDays;
    var held = 0;
    for (var i = 0; i < math.min(since, 14); i++) {
      if (!kept(all[today.addDays(-i).dayKey], step)) break;
      held++;
    }
    if (step != target && held >= hold && since >= hold) {
      final next = step < target ? math.min(target, step + size) : math.max(target, step - size);
      step = next;
      held = 0;
      await RhythmPrefs._setStep(step, today);
    }
    final steps = ((target - step).abs() / size).ceil();
    return (
      wake: step,
      bed: (step - needMinutes - latency) % 1440,
      target: target,
      held: held,
      daysLeft: steps * hold,
      reached: step == target,
    );
  }
}
