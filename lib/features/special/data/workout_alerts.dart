// its mAI life: alerts chosen during a workout, checked by the phone with
// the screen off (WorkoutAlerts.kt).
// SPDX-License-Identifier: GPL-3.0-only

enum AlertKind { hrAbove, hrBelow, everyMeters, everySeconds, paceFaster, paceSlower }

/// Each alert on or off with its value: bpm, metres, seconds or s/km.
class WorkoutAlerts {
  const WorkoutAlerts([this.values = const {}, this.on = const {}]);

  final Map<AlertKind, int> values;
  final Set<AlertKind> on;

  static const defaults = {
    AlertKind.hrAbove: 160,
    AlertKind.hrBelow: 120,
    AlertKind.everyMeters: 1000,
    AlertKind.everySeconds: 600,
    AlertKind.paceFaster: 300,
    AlertKind.paceSlower: 420,
  };

  /// The choices of the milestone alerts.
  static const meterSteps = [250, 500, 1000, 2000, 5000];
  static const secondSteps = [60, 300, 600, 900, 1200, 1800];

  int value(AlertKind k) => values[k] ?? defaults[k]!;
  bool isOn(AlertKind k) => on.contains(k);
  int get count => on.length;

  WorkoutAlerts toggled(AlertKind k, bool value) => WorkoutAlerts(values, value ? {...on, k} : ({...on}..remove(k)));

  WorkoutAlerts withValue(AlertKind k, int v) => WorkoutAlerts({...values, k: v}, on);

  /// One step up or down: 5 bpm, 15 s/km, or the next milestone.
  WorkoutAlerts stepped(AlertKind k, int dir) {
    final v = value(k);
    final steps = switch (k) {
      AlertKind.everyMeters => meterSteps,
      AlertKind.everySeconds => secondSteps,
      _ => null,
    };
    if (steps != null) {
      final i = steps.indexWhere((s) => s >= v);
      final at = i < 0 ? steps.length - 1 : i;
      return withValue(k, steps[(at + dir).clamp(0, steps.length - 1)]);
    }
    return switch (k) {
      AlertKind.hrAbove || AlertKind.hrBelow => withValue(k, (v + 5 * dir).clamp(60, 220)),
      _ => withValue(k, (v + 15 * dir).clamp(120, 1200)),
    };
  }

  /// What the native side is told: only the alerts that are on.
  Map<String, int> toNative() => {for (final k in on) k.name: value(k)};

  Map<String, Object> toMap() => {
    'values': {for (final e in values.entries) e.key.name: e.value},
    'on': [for (final k in on) k.name],
  };

  factory WorkoutAlerts.fromMap(Map<dynamic, dynamic> m) {
    final names = AlertKind.values.asNameMap();
    final values = m['values'] is Map ? m['values'] as Map : const {};
    return WorkoutAlerts(
      {
        for (final e in values.entries)
          if (names[e.key] case final k? when e.value is num) k: (e.value as num).toInt(),
      },
      {
        for (final n in (m['on'] is List ? m['on'] as List : const []))
          if (names[n] case final k?) k,
      },
    );
  }
}
