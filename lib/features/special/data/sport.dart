// its mAI life: sports for the Workout card, with the metrics that make
// sense for each one (biking has no steps, climbing has routes…).
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';

enum SportMetric {
  distance,
  pace,
  speed,
  steps,
  elevation,
  laps,
  routes,
  grade,
  sets,
  reps,
  heartRate,
  kcal,
}

enum Sport {
  running(
    LucideIcons.footprints,
    9.8,
    [56, 57],
    gps: true,
    metrics: [
      SportMetric.distance,
      SportMetric.pace,
      SportMetric.steps,
      SportMetric.elevation,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  walking(
    LucideIcons.personStanding,
    3.5,
    [79],
    gps: true,
    metrics: [
      SportMetric.distance,
      SportMetric.steps,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  hiking(
    LucideIcons.mountain,
    6.0,
    [37, 63],
    gps: true,
    metrics: [
      SportMetric.distance,
      SportMetric.elevation,
      SportMetric.steps,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  cycling(
    LucideIcons.bike,
    7.5,
    [8, 9],
    gps: true,
    metrics: [
      SportMetric.distance,
      SportMetric.speed,
      SportMetric.elevation,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  swimming(
    LucideIcons.waves,
    7.0,
    [73, 74],
    metrics: [
      SportMetric.distance,
      SportMetric.laps,
      SportMetric.pace,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  climbing(
    LucideIcons.mountainSnow,
    8.0,
    [51],
    metrics: [
      SportMetric.routes,
      SportMetric.grade,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  strength(
    LucideIcons.dumbbell,
    5.0,
    [70, 81, 13],
    metrics: [
      SportMetric.sets,
      SportMetric.reps,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  hiit(
    LucideIcons.zap,
    8.0,
    [36, 10, 26],
    metrics: [
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  yoga(
    LucideIcons.flower2,
    2.5,
    [83, 48, 71, 33],
    metrics: [
      SportMetric.heartRate,
    ],
  ),
  rowing(
    LucideIcons.sailboat,
    7.0,
    [53, 54, 46],
    gps: true,
    metrics: [
      SportMetric.distance,
      SportMetric.pace,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  skiing(
    LucideIcons.snowflake,
    7.0,
    [61, 62],
    gps: true,
    metrics: [
      SportMetric.distance,
      SportMetric.elevation,
      SportMetric.speed,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  teamSport(
    LucideIcons.volleyball,
    7.0,
    [64, 5, 78, 35, 55, 28, 29, 4, 14, 65, 80, 38, 52],
    metrics: [
      SportMetric.distance,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  racket(
    LucideIcons.target,
    7.0,
    [76, 75, 66, 2, 50],
    metrics: [
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  martialArts(
    LucideIcons.swords,
    10.0,
    [44, 11, 27],
    metrics: [
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  dancing(
    LucideIcons.music,
    5.0,
    [16],
    metrics: [
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  ),
  other(
    LucideIcons.activity,
    5.0,
    [0],
    metrics: [
      SportMetric.distance,
      SportMetric.heartRate,
      SportMetric.kcal,
    ],
  );

  const Sport(
    this.icon,
    this.met,
    this.healthTypes, {
    required this.metrics,
    this.gps = false,
  });

  final IconData icon;

  /// Rough metabolic equivalent, for an energy estimate without a watch.
  final double met;

  /// Health Connect exercise types that map onto this sport. The first one
  /// is used when writing.
  final List<int> healthTypes;
  final List<SportMetric> metrics;

  /// The phone's location makes sense for recording.
  final bool gps;

  bool has(SportMetric m) => metrics.contains(m);

  static Sport fromHealthType(int type) {
    for (final s in values) {
      if (s.healthTypes.contains(type)) return s;
    }
    return other;
  }

  static Sport byName(String? name) => values.asNameMap()[name] ?? Sport.other;

  /// Sports sorted by how often they were used, most used first; the rest
  /// keep their order.
  static List<Sport> byUse(Map<Sport, int> counts) {
    final list = [...values];
    list.sort((a, b) {
      final c = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
      return c != 0 ? c : a.index.compareTo(b.index);
    });
    return list;
  }
}

String sportLabel(BuildContext context, Sport s) {
  final l = context.l10n;
  return switch (s) {
    Sport.running => l.sport_running,
    Sport.walking => l.sport_walking,
    Sport.hiking => l.sport_hiking,
    Sport.cycling => l.sport_cycling,
    Sport.swimming => l.sport_swimming,
    Sport.climbing => l.sport_climbing,
    Sport.strength => l.sport_strength,
    Sport.hiit => l.sport_hiit,
    Sport.yoga => l.sport_yoga,
    Sport.rowing => l.sport_rowing,
    Sport.skiing => l.sport_skiing,
    Sport.teamSport => l.sport_team,
    Sport.racket => l.sport_racket,
    Sport.martialArts => l.sport_martial_arts,
    Sport.dancing => l.sport_dancing,
    Sport.other => l.sport_other,
  };
}
