// its mAI life (experimental): latent rest stress: restlessness or under-
// stimulation while sitting still (a long coffee chat, a meeting). The body is
// still, but the heart runs above your own sitting baseline or its HRV drops.
//
// Still: no steps for at least 10 minutes in a row, awake (not in a night),
// heart rate measured. Baseline: the median heart rate and HRV of such still
// minutes over the last 14 days. An event (latent_rest_stress) fires once a
// still stretch of 10 minutes holds a heart rate of baseline + 9 bpm or more,
// or an HRV 20 % or more under the baseline, for 5 minutes without a break;
// then 20 minutes of quiet. The strap service runs the same rule on its
// background pulls (HelioRestStress), so an event reaches you while it lasts.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';

/// One minute: steps (null when not known), heart rate, HRV where measured.
typedef RestMinute = ({DateTime at, int? steps, double hr, double? hrv});

typedef RestBaseline = ({double hr, double? hrv, int minutes});

typedef RestEvent = ({DateTime at, double hr, double? hrv, int stillMinutes, bool byHr});

class RestStressPrefs {
  const RestStressPrefs._();

  static const key = 'lifeRestStress';
  static const _channel = MethodChannel('itsmai/helio');

  static Map<String, dynamic> get _map => LocalStore.settingMap(key);

  static bool get on => _map['on'] == true;

  /// bpm over the sitting baseline that count (8 to 10).
  static int get hrDelta => (_map['hrDelta'] as num?)?.toInt() ?? 9;

  /// Share under the HRV baseline that counts.
  static double get hrvDrop => (_map['hrvDrop'] as num?)?.toDouble() ?? 0.2;

  static int get stillMinutes => (_map['still'] as num?)?.toInt() ?? 10;
  static int get holdMinutes => (_map['hold'] as num?)?.toInt() ?? 5;
  static int get cooldownMinutes => (_map['cooldown'] as num?)?.toInt() ?? 20;

  /// How an event reaches you: a soft buzz on the strap, a quiet notification.
  static bool get buzz => _map['buzz'] != false;
  static bool get notify => _map['notify'] != false;

  static Future<void> set(Map<String, Object> changes) async {
    await LocalStore.writeSetting(key, {..._map.cast<String, Object>(), ...changes});
    await tellNative();
  }

  /// Hands the rule and the baseline to the strap service.
  static Future<void> tellNative({RestBaseline? baseline}) async {
    final b = baseline ?? RestStress.baseline(AppClock.today());
    try {
      await _channel.invokeMethod<Object?>('restStress', {
        'on': on && b != null,
        if (b != null) 'baseHr': b.hr,
        if (b?.hrv != null) 'baseHrv': b!.hrv!,
        'hrDelta': hrDelta,
        'hrvDrop': hrvDrop,
        'still': stillMinutes,
        'hold': holdMinutes,
        'cooldown': cooldownMinutes,
        'buzz': buzz,
        'notify': notify,
      });
    } on MissingPluginException {
      // Tests.
    } on PlatformException {
      // No strap side here.
    }
  }
}

abstract final class RestStress {
  static const baselineDays = 14;
  static const minBaselineMinutes = 120;

  /// The minutes of [day] with a heart rate, awake: steps from the strap
  /// (a minute without a record counts as none while the heart rate shows the
  /// strap was worn), HRV where the strap measured one.
  static List<RestMinute> minutesOf(DateTime day, {Map<String, SleepNight>? nights}) {
    final all = nights ?? SleepNights.all();
    final sleeping = [
      for (final d in [day, day.addDays(1)])
        if (all[d.dayKey] case final n?) (n.start, n.end),
    ];
    final steps = StrapActivity.minutes(day.dayKey);
    final hrv = {for (final p in StrapSeriesStore.on(day)?.hrv ?? const <DayPoint>[]) p.minute: p.value};
    final out = <RestMinute>[];
    for (final m in HrMinutes.course(day)) {
      final at = day.add(Duration(minutes: m.minute));
      if (sleeping.any((s) => !at.isBefore(s.$1) && at.isBefore(s.$2))) continue;
      out.add((
        at: at,
        steps: steps[m.minute]?[StrapActivity.steps].toInt() ?? 0,
        hr: m.avg,
        hrv: m.hrv ?? hrv[m.minute],
      ));
    }
    return out;
  }

  /// The still minutes of [minutes]: those inside a run of [still] or more
  /// minutes in a row without steps.
  static List<RestMinute> stillOnly(List<RestMinute> minutes, {int still = 10}) {
    final out = <RestMinute>[];
    var run = <RestMinute>[];
    void close() {
      if (run.length >= still) out.addAll(run);
      run = [];
    }

    for (final m in minutes) {
      final follows = run.isEmpty || m.at.difference(run.last.at).inMinutes == 1;
      if ((m.steps ?? 0) > 0 || !follows) close();
      if ((m.steps ?? 0) == 0) run.add(m);
    }
    close();
    return out;
  }

  static double _median(List<double> v) {
    final s = [...v]..sort();
    return s.length.isOdd ? s[s.length ~/ 2] : (s[s.length ~/ 2 - 1] + s[s.length ~/ 2]) / 2;
  }

  /// The sitting baseline on [day] from the [baselineDays] before it (the
  /// minutes must be loaded); null under [minBaselineMinutes] still minutes.
  static RestBaseline? baseline(DateTime day, {List<RestMinute>? minutes, int still = 10}) {
    final source =
        minutes ??
        [
          for (var i = 1; i <= baselineDays; i++) ...stillOnly(minutesOf(day.addDays(-i)), still: still),
        ];
    final pts = minutes == null ? source : stillOnly(source, still: still);
    if (pts.length < minBaselineMinutes) return null;
    final hrv = [for (final m in pts) ?m.hrv];
    return (hr: _median([for (final m in pts) m.hr]), hrv: hrv.length >= 20 ? _median(hrv) : null, minutes: pts.length);
  }

  /// The events in [minutes] (oldest first) against [base].
  static List<RestEvent> detect(
    List<RestMinute> minutes,
    RestBaseline base, {
    int hrDelta = 9,
    double hrvDrop = 0.2,
    int still = 10,
    int hold = 5,
    int cooldown = 20,
  }) {
    final events = <RestEvent>[];
    DateTime? lastAlert;
    var stillRun = 0;
    var raised = 0;
    DateTime? prev;
    for (final m in minutes) {
      final follows = prev != null && m.at.difference(prev).inMinutes == 1;
      prev = m.at;
      if (!follows) {
        stillRun = 0;
        raised = 0;
      }
      if ((m.steps ?? 0) > 0) {
        stillRun = 0;
        raised = 0;
        continue;
      }
      stillRun++;
      final byHr = m.hr >= base.hr + hrDelta;
      final byHrv = base.hrv != null && m.hrv != null && m.hrv! <= base.hrv! * (1 - hrvDrop);
      raised = byHr || byHrv ? raised + 1 : 0;
      final calm = lastAlert == null || m.at.difference(lastAlert).inMinutes >= cooldown;
      if (stillRun >= still && raised >= hold && calm) {
        events.add((at: m.at, hr: m.hr, hrv: m.hrv, stillMinutes: stillRun, byHr: byHr));
        lastAlert = m.at;
        raised = 0;
      }
    }
    return events;
  }

  /// Loads and analyses the last [days] days: the baseline as of today and
  /// the events of each day.
  static Future<({RestBaseline? baseline, Map<String, List<RestEvent>> byDay})> analyse({int days = 14}) async {
    final today = AppClock.today();
    for (var i = 0; i <= baselineDays + days; i++) {
      await HrMinutes.load(today.addDays(-i));
    }
    final base = baseline(today);
    final byDay = <String, List<RestEvent>>{};
    if (base == null) return (baseline: null, byDay: byDay);
    for (var i = 0; i < days; i++) {
      final d = today.addDays(-i);
      final e = detect(
        minutesOf(d),
        base,
        hrDelta: RestStressPrefs.hrDelta,
        hrvDrop: RestStressPrefs.hrvDrop,
        still: RestStressPrefs.stillMinutes,
        hold: RestStressPrefs.holdMinutes,
        cooldown: RestStressPrefs.cooldownMinutes,
      );
      if (e.isNotEmpty) byDay[d.dayKey] = e;
    }
    await RestStressPrefs.tellNative(baseline: base);
    return (baseline: base, byDay: byDay);
  }

  /// Once a day while on: the baseline anew, handed to the strap service.
  static Future<void> refreshDaily() async {
    if (!RestStressPrefs.on) return;
    final today = AppClock.today().dayKey;
    if (LocalStore.setting<String>(_baseDayKey, '') == today) return;
    await analyse(days: 1);
    await LocalStore.writeSetting(_baseDayKey, today);
  }

  static const _baseDayKey = 'lifeRestStressBaseDay';

  /// Hours of the day the events fall in, for the pattern.
  static List<int> byHour(Iterable<RestEvent> events) {
    final h = List.filled(24, 0);
    for (final e in events) {
      h[e.at.hour]++;
    }
    return h;
  }

  static int maxOf(List<int> v) => v.isEmpty ? 0 : v.reduce(math.max);
}
