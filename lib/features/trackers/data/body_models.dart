// its mAI life: the rest of unstrap's calculations (github.com/sayed0am/unstrap,
// MIT, docs/algorithms/calculations.md): Strain from the day's training load
// (§8), fitness, fatigue and form (§8), the Sleep Regularity Index (§9) and
// the sleep-health count (§9). See docs/calculations.md in this repository.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/services/health_connect.dart';

typedef FitnessFatigue = ({double fitness, double fatigue, double form});

abstract final class BodyModels {
  /// Strain 0–21 from a day's training load (TRIMP): 21 × (1 − e^(−load/180)),
  /// a fixed curve, so the same number means the same any day.
  static double strain(double trimp) => 21 * (1 - math.exp(-math.max(0, trimp) / 180));

  /// Fitness (42-day) and fatigue (7-day) from daily loads, oldest first, and
  /// form = fitness − fatigue as they stood before the last day. Both start at
  /// the first week's mean. Null under 7 days.
  static FitnessFatigue? fitnessFatigue(List<double> daily) {
    if (daily.length < 7) return null;
    final kFit = 1 - math.exp(-1 / 42);
    final kFat = 1 - math.exp(-1 / 7);
    final start = daily.take(7).reduce((a, b) => a + b) / 7;
    var fit = start;
    var fat = start;
    var form = 0.0;
    for (var i = 0; i < daily.length; i++) {
      if (i == daily.length - 1) form = fit - fat;
      fit += (daily[i] - fit) * kFit;
      fat += (daily[i] - fat) * kFat;
    }
    return (fitness: fit, fatigue: fat, form: form);
  }

  /// One noon-to-noon day as 1440 minutes: true asleep, false awake, null
  /// without a night for it. Sleep is the night's sleep stages, or the whole
  /// night without stages.
  static List<bool?> _window(SleepNight? n, DateTime day) {
    if (n == null) return List.filled(1440, null);
    final noon = day.subtract(const Duration(hours: 12));
    final out = List<bool?>.filled(1440, false);
    void mark(DateTime from, DateTime to) {
      final a = from.difference(noon).inMinutes.clamp(0, 1440);
      final b = to.difference(noon).inMinutes.clamp(0, 1440);
      for (var m = a; m < b; m++) {
        out[m] = true;
      }
    }

    if (n.stages.isEmpty) {
      mark(n.start, n.end);
    } else {
      for (final s in n.stages) {
        if (s.type == SleepStage.awake || s.type == SleepStage.outOfBed) continue;
        mark(n.start.add(Duration(minutes: s.from)), n.start.add(Duration(minutes: s.to)));
      }
    }
    return out;
  }

  /// The Sleep Regularity Index on the morning of [day] (Phillips 2017):
  /// each minute of 8 noon-to-noon days compared with the same minute the
  /// next day, −100 + 200 × matches / valid pairs. 100 is the same every day.
  /// Null under 120 hours of valid pairs.
  static double? regularity(DateTime day, {Map<String, SleepNight>? nights}) {
    final all = nights ?? SleepNights.all();
    final windows = [for (var i = 7; i >= 0; i--) _window(all[day.addDays(-i).dayKey], day.addDays(-i))];
    var valid = 0;
    var same = 0;
    for (var d = 0; d + 1 < windows.length; d++) {
      for (var m = 0; m < 1440; m++) {
        final a = windows[d][m];
        final b = windows[d + 1][m];
        if (a == null || b == null) continue;
        valid++;
        if (a == b) same++;
      }
    }
    if (valid < 120 * 60) return null;
    return -100 + 200 * same / valid;
  }

  /// unstrap's bands: under 72 irregular, to 78 fair, to 86 regular, then
  /// very regular (UK Biobank fifths).
  static int regularityBand(double sri) => sri < 72
      ? 0
      : sri < 79
      ? 1
      : sri < 87
      ? 2
      : 3;

  /// Sleep health 0–3: 7 to 9 h asleep (7 to 8.5 h from 65), at most 30 min
  /// awake or 90 % of the night asleep, and a regular week (SRI 72 or more).
  static ({int count, bool duration, bool continuity, bool? regular})? sleepHealth(
    DateTime day, {
    int? age,
    Map<String, SleepNight>? nights,
  }) {
    final all = nights ?? SleepNights.all();
    final n = all[day.dayKey];
    if (n == null) return null;
    final top = (age ?? 0) >= 65 ? 510 : 540;
    final duration = n.asleepMinutes >= 420 && n.asleepMinutes <= top;
    final continuity = n.hasStages ? n.awakeMinutes <= 30 || n.efficiency >= 0.9 : n.efficiency >= 0.9;
    final sri = regularity(day, nights: all);
    final regular = sri == null ? null : sri >= 72;
    return (
      count: (duration ? 1 : 0) + (continuity ? 1 : 0) + (regular == true ? 1 : 0),
      duration: duration,
      continuity: continuity,
      regular: regular,
    );
  }
}
