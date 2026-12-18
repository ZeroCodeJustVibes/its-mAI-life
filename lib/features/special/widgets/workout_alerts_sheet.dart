// its mAI life: choosing alerts while a workout records.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout_alerts.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/special/widgets/workout_format.dart';

/// The alerts that make sense for [sport]: distance and pace need GPS.
List<AlertKind> alertsFor(Sport sport) => [
  AlertKind.hrAbove,
  AlertKind.hrBelow,
  if (sport.gps) AlertKind.everyMeters,
  AlertKind.everySeconds,
  if (sport.gps && sport.has(SportMetric.pace)) ...[AlertKind.paceFaster, AlertKind.paceSlower],
];

String alertValue(AlertKind k, int v) => switch (k) {
  AlertKind.hrAbove || AlertKind.hrBelow => '$v bpm',
  AlertKind.everyMeters => v < 1000 ? '$v m' : '${v % 1000 == 0 ? v ~/ 1000 : (v / 1000).toStringAsFixed(1)} km',
  AlertKind.everySeconds => '${v ~/ 60} min',
  AlertKind.paceFaster || AlertKind.paceSlower => formatPace(v / 60),
};

String alertTitle(BuildContext context, AlertKind k) {
  final l = context.l10n;
  return switch (k) {
    AlertKind.hrAbove => l.alert_hr_above,
    AlertKind.hrBelow => l.alert_hr_below,
    AlertKind.everyMeters => l.alert_every_distance,
    AlertKind.everySeconds => l.alert_every_time,
    AlertKind.paceFaster => l.alert_pace_faster,
    AlertKind.paceSlower => l.alert_pace_slower,
  };
}

/// Opens the alerts of the running workout; changes apply at once.
Future<void> showWorkoutAlerts(BuildContext context, Sport sport) {
  final recorder = context.read<WorkoutRecorder>();
  // Values from last time, the switches as they are now.
  var alerts = WorkoutAlerts(recorder.lastAlerts.values, recorder.alerts.on);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) {
      final l = sheet.l10n;
      final muted = sheet.tokens.muted;
      return StatefulBuilder(
        builder: (sheet, setSheet) {
          void set(WorkoutAlerts next) {
            setSheet(() => alerts = next);
            recorder.setAlerts(next);
          }

          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text(l.alert_title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(l.alert_sub, style: TextStyle(fontSize: 12.5, color: muted)),
                const SizedBox(height: 8),
                for (final k in alertsFor(sport))
                  Row(
                    key: ValueKey('alert-${k.name}'),
                    children: [
                      Switch(value: alerts.isOn(k), onChanged: (v) => set(alerts.toggled(k, v))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(alertTitle(sheet, k), style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(LucideIcons.minus, size: 18),
                        onPressed: () => set(alerts.stepped(k, -1)),
                      ),
                      SizedBox(
                        width: 78,
                        child: Text(
                          alertValue(k, alerts.value(k)),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: alerts.isOn(k) ? null : muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(LucideIcons.plus, size: 18),
                        onPressed: () => set(alerts.stepped(k, 1)),
                      ),
                    ],
                  ),
              ],
            ),
          );
        },
      );
    },
  );
}
