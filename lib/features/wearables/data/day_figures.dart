// its mAI life: the one place a day's HRV, stress, blood oxygen and breathing
// come from. The strap's readings as kept by the minute come first, so every
// card and page shows the same figure, whichever sync brought them; the day
// summaries (Health Connect, older syncs) stand in where the strap has none.
// SPDX-License-Identifier: GPL-3.0-only

import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// Night figures belong to the day you woke up.
abstract final class DayFigures {
  /// The night before [day]: the sleep kept for it, half an hour either side,
  /// or 18:00 the evening before to noon.
  static (DateTime, DateTime) night(DateTime day) {
    final n = SleepNights.on(day);
    if (n != null) {
      return (n.start.subtract(const Duration(minutes: 30)), n.end.add(const Duration(minutes: 30)));
    }
    final d = day.atMidnight;
    return (d.subtract(const Duration(hours: 6)), d.add(const Duration(hours: 12)));
  }

  /// The strap's readings between [from] and [to], picked by [pick].
  static List<double> between(DateTime from, DateTime to, List<DayPoint> Function(StrapSeries s) pick) {
    final out = <double>[];
    for (var d = from.atMidnight; !d.isAfter(to); d = d.addDays(1)) {
      final s = StrapSeriesStore.on(d);
      if (s == null) continue;
      for (final p in pick(s)) {
        final t = d.add(Duration(minutes: p.minute));
        if (!t.isBefore(from) && !t.isAfter(to)) out.add(p.value);
      }
    }
    return out;
  }

  static double? _mean(Iterable<double> v) => v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;

  static List<double> _night(DateTime day, List<DayPoint> Function(StrapSeries s) pick) {
    final (from, to) = night(day);
    return between(from, to, pick);
  }

  /// The strap's HRV through the night before [day], ms.
  static double? strapHrv(DateTime day) => _mean(_night(day, (s) => s.hrv).where((v) => v > 0));

  static double? hrv(DateTime day) => strapHrv(day) ?? HeartDays.on(day)?.hrv;

  /// Blood oxygen and breathing through the night before [day] from the strap.
  static VitalsNight? strapVitals(DateTime day) {
    final o = _night(
      day,
      (s) => [for (final x in s.oxygen) (minute: x.minute, value: x.value)],
    ).where((v) => v >= 70 && v <= 100).toList();
    final b = _night(day, (s) => s.breath).where((v) => v > 0 && v < 60).toList();
    if (o.isEmpty && b.isEmpty) return null;
    return VitalsNight(
      spo2: _mean(o),
      spo2Min: o.isEmpty ? null : o.reduce((a, b) => a < b ? a : b),
      breathing: _mean(b),
    );
  }

  static VitalsNight? vitals(DateTime day) {
    final strap = strapVitals(day);
    final kept = vitalsNights.on(day);
    if (strap == null) return kept;
    if (kept == null) return strap;
    return VitalsNight(
      spo2: strap.spo2 ?? kept.spo2,
      spo2Min: strap.spo2 != null ? strap.spo2Min : kept.spo2Min,
      breathing: strap.breathing ?? kept.breathing,
    );
  }

  /// The strap's stress through [day], its mean and highest.
  static ({int avg, int max})? strapStress(DateTime day) {
    final v = [for (final p in StrapSeriesStore.on(day)?.stress ?? const <DayPoint>[]) p.value];
    if (v.isEmpty) return null;
    return (avg: (_mean(v)!).round(), max: v.reduce((a, b) => a > b ? a : b).round());
  }

  static int? stress(DateTime day) => strapStress(day)?.avg ?? strapDays.on(day)?.stress;

  /// Every day the strap kept readings for, and the day after (its nights end there).
  static Set<DateTime> _strapDays() => {
    for (final k in StrapSeriesStore.all().keys) ...[parseDayKey(k), parseDayKey(k).addDays(1)],
  };

  /// Every day's HRV, by day key.
  static Map<String, double> hrvByDay() => {
    for (final e in HeartDays.all().entries)
      if (e.value.hrv case final v? when v > 0) e.key: v,
    for (final d in _strapDays())
      if (strapHrv(d) case final v?) d.dayKey: v,
  };

  static Map<String, double> stressByDay() => {
    for (final e in strapDays.all().entries)
      if (e.value.stress case final v? when v > 0) e.key: v.toDouble(),
    for (final d in _strapDays())
      if (strapStress(d) case final s? when s.avg > 0) d.dayKey: s.avg.toDouble(),
  };

  static Map<String, VitalsNight> vitalsByDay() => {
    ...vitalsNights.all(),
    for (final d in _strapDays())
      if (vitals(d) case final v?) d.dayKey: v,
  };

  static const _migrated = 'lifeDayFiguresV1';

  /// Once: the kept days' summaries again from the strap's readings, after
  /// night HRV went to the evening's day and stress only to synced days.
  static Future<void> migrate() async {
    if (LocalStore.setting<bool>(_migrated, false)) return;
    final days = StrapSeriesStore.all().keys;
    // Nothing kept yet: nothing to redo, and the next sync writes it right.
    if (days.isEmpty) return;
    await store(days);
    await LocalStore.writeSetting(_migrated, true);
  }

  /// Writes the figures of the days around [seriesDays] (day keys the strap
  /// just brought readings for) back into the day summaries, so whatever
  /// reads those (recovery, illness, check-in) agrees with the cards.
  static Future<void> store(Iterable<String> seriesDays) async {
    final days = {
      for (final k in seriesDays) ...[parseDayKey(k), parseDayKey(k).addDays(1)],
    }.where((d) => !d.isAfter(AppClock.today()));
    final heart = <String, HeartDay>{};
    final vitals = <String, VitalsNight>{};
    final stress = <String, StrapDay>{};
    for (final d in days) {
      if (strapHrv(d) case final v?) {
        final kept = HeartDays.on(d);
        heart[d.dayKey] = HeartDay(min: kept?.min, avg: kept?.avg, max: kept?.max, resting: kept?.resting, hrv: v);
      }
      if (DayFigures.vitals(d) case final v? when strapVitals(d) != null) vitals[d.dayKey] = v;
      if (strapStress(d) case final s?) {
        stress[d.dayKey] = (strapDays.on(d) ?? const StrapDay()).merge(StrapDay(stress: s.avg, stressMax: s.max));
      }
    }
    await HeartDays.save(heart);
    await vitalsNights.save(vitals);
    await strapDays.save(stress);
  }
}
