// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/core/widgets/section_label.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/pages/sensor_page.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/workout_card.dart';
import 'package:its_mai_life/services/health_connect.dart';

/// The Workout card's own settings: more than an ordinary habit has.
class WorkoutSettingsPage extends StatelessWidget {
  const WorkoutSettingsPage({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final controller = context.watch<WorkoutsController>();
    final habits = context.watch<HabitsController>();
    final current = habits.byId(habit.id) ?? habit;
    final p = controller.prefs;
    return Scaffold(
      appBar: AppBar(title: Text(l.workout_settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Column(
              children: [
                PickerRow(
                  icon: LucideIcons.target,
                  title: l.workout_set_weekly,
                  value: '${current.targetFrequency}×',
                  onTap: () async {
                    final v = await showNumberKeypadDialog(
                      context,
                      title: l.workout_set_weekly,
                      value: current.targetFrequency.toDouble(),
                    );
                    if (v == null || v < 1) return;
                    await habits.update(
                      current.copyWith(
                        interval: HabitInterval.weekly,
                        targetFrequency: v.round().clamp(1, 7),
                      ),
                    );
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.heartPulse,
                  title: l.sensor_title,
                  subtitle: p.sensorAddress.isEmpty
                      ? l.sensor_none
                      : p.useSensor
                      ? l.sensor_paired(p.sensorName)
                      : l.sensor_off,
                  value: '',
                  onTap: () => AppNavigator.push(const SensorPage()),
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.watch,
                  title: l.workout_set_auto_import,
                  subtitle: l.workout_set_auto_import_sub,
                  trailing: Switch(
                    value: p.autoImport,
                    onChanged: (v) async {
                      await controller.setPrefs(p.copyWith(autoImport: v));
                      if (v && context.mounted) {
                        await HealthConnect.request([
                          HealthKind.exercise,
                          HealthKind.heart,
                        ]);
                        if (context.mounted) await importWorkouts(context);
                      }
                    },
                  ),
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.mapPin,
                  title: l.workout_set_gps,
                  subtitle: l.workout_set_gps_sub,
                  trailing: Switch(
                    value: p.useGps,
                    onChanged: (v) =>
                        controller.setPrefs(p.copyWith(useGps: v)),
                  ),
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.footprints,
                  title: l.workout_set_steps,
                  subtitle: l.workout_set_steps_sub,
                  trailing: Switch(
                    value: p.useStepCounter,
                    onChanged: (v) =>
                        controller.setPrefs(p.copyWith(useStepCounter: v)),
                  ),
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.sun,
                  title: l.workout_set_screen,
                  trailing: Switch(
                    value: p.keepScreenOn,
                    onChanged: (v) =>
                        controller.setPrefs(p.copyWith(keepScreenOn: v)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionLabel(l.workout_set_sports),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(
              l.workout_set_sports_sub,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Card(
            child: Column(
              children: [
                for (final s in Sport.byUse(controller.usage))
                  CheckboxListTile(
                    value: !p.hidden.contains(s),
                    secondary: Icon(s.icon),
                    title: Text(sportLabel(context, s)),
                    subtitle: controller.usage[s] == null
                        ? null
                        : Text('${controller.usage[s]}×'),
                    onChanged: (on) {
                      final hidden = {...p.hidden};
                      if (on == true) {
                        hidden.remove(s);
                      } else if (hidden.length < Sport.values.length - 1) {
                        hidden.add(s);
                      }
                      controller.setPrefs(p.copyWith(hidden: hidden));
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
