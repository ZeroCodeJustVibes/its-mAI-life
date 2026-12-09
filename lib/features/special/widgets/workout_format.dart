// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/widgets.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';

String formatKm(double meters) => meters >= 10000
    ? '${(meters / 1000).toStringAsFixed(1)} km'
    : '${(meters / 1000).toStringAsFixed(2)} km';

String formatPace(double minPerKm) {
  final total = (minPerKm * 60).round();
  return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')} /km';
}

String formatClock(Duration d) {
  final h = d.inHours;
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// "Running · 42m · 7.21 km" style summary with the metrics of the sport.
/// Easy, medium or hard.
String effortLabel(BuildContext context, int effort) {
  final l = context.l10n;
  return switch (effort) {
    1 => l.effort_easy,
    2 => l.effort_medium,
    _ => l.effort_hard,
  };
}

String workoutSummary(BuildContext context, Workout w) {
  final parts = <String>[
    if (w.title.isNotEmpty) w.title else sportLabel(context, w.sport),
    formatDuration(w.duration),
    if (w.meters != null && w.sport.has(SportMetric.distance))
      formatKm(w.meters!),
    if (w.routes != null) '${w.routes} ${context.l10n.workout_routes}',
    if (w.sets != null) '${w.sets}×${w.reps ?? '?'}',
    if (w.effort case final e?) effortLabel(context, e),
  ];
  return parts.join(' · ');
}
