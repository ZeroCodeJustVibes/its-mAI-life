// its mAI life: edits applied to habits before an import is saved:
// rename, change the type, and remap the logged values.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/features/habits/data/habit.dart';

/// What an imported habit becomes.
enum ImportTarget { keep, yesNo, amount, faces, quit }

/// Maps a value range onto another, e.g. 0–10 onto faces 1–5.
class ValueMap {
  const ValueMap({
    required this.fromMin,
    required this.fromMax,
    required this.toMin,
    required this.toMax,
    this.round = true,
  });

  final double fromMin;
  final double fromMax;
  final double toMin;
  final double toMax;
  final bool round;

  double apply(double v) {
    final span = fromMax - fromMin;
    final t = span == 0 ? 0.0 : ((v - fromMin) / span).clamp(0.0, 1.0);
    final out = toMin + t * (toMax - toMin);
    return round ? out.roundToDouble() : out;
  }
}

/// The smallest and largest logged value, or null without entries.
(double, double)? valueRange(Habit h) {
  double? lo;
  double? hi;
  for (final c in h.completions.values) {
    final v = c.count;
    if (lo == null || v < lo) lo = v;
    if (hi == null || v > hi) hi = v;
  }
  return lo == null ? null : (lo, hi!);
}

/// The default remap for [target]: faces map the logged range onto 1–5.
ValueMap? defaultMap(Habit h, ImportTarget target) {
  if (target != ImportTarget.faces) return null;
  final range = valueRange(h);
  if (range == null) return null;
  final (lo, hi) = range;
  if (lo >= 1 && hi <= 5) return null;
  return ValueMap(fromMin: lo, fromMax: hi, toMin: 1, toMax: 5);
}

Habit convertImported(
  Habit h, {
  String? name,
  ImportTarget target = ImportTarget.keep,
  ValueMap? map,
}) {
  double value(double v) {
    var out = map?.apply(v) ?? v;
    if (target == ImportTarget.faces) out = out.clamp(1, 5).roundToDouble();
    if (target == ImportTarget.yesNo || target == ImportTarget.quit) {
      out = out > 0 ? 1 : 0;
    }
    return out;
  }

  final keepZero = target == ImportTarget.faces;
  final completions = {
    for (final MapEntry(:key, value: c) in h.completions.entries)
      if (value(c.count) case final v when v > 0 || keepZero)
        key: c.copyWith(count: v),
  };
  final renamed = name == null || name.trim().isEmpty ? h.name : name.trim();
  return switch (target) {
    ImportTarget.keep => h.copyWith(name: renamed, completions: completions),
    ImportTarget.yesNo => h.copyWith(
      name: renamed,
      kind: HabitKind.positive,
      perDayTarget: 1,
      completions: completions,
    ),
    ImportTarget.quit => h.copyWith(
      name: renamed,
      kind: HabitKind.negative,
      perDayTarget: 1,
      completions: completions,
    ),
    ImportTarget.amount => h.copyWith(
      name: renamed,
      kind: HabitKind.quantitative,
      quantKind: h.quantKind == QuantKind.scale
          ? QuantKind.generic
          : h.quantKind,
      completions: completions,
    ),
    ImportTarget.faces => h.copyWith(
      name: renamed,
      kind: HabitKind.quantitative,
      quantKind: QuantKind.scale,
      perDayTarget: 0,
      atMost: false,
      completions: completions,
    ),
  };
}
