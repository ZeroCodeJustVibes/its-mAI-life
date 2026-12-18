// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';
import 'package:its_mai_life/features/special/widgets/training_goal_names.dart';
import 'package:intl/intl.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/workout_plan.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/core/widgets/section_label.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/pages/sensor_page.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/workout_card.dart';
import 'package:its_mai_life/services/health_connect.dart';

/// The Workout card's own settings: more than an ordinary habit has.
class WorkoutSettingsPage extends StatelessWidget {
  const WorkoutSettingsPage({super.key, this.habit});

  /// The Workout card, if there is one; its weekly goal is the goal.
  final Habit? habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final controller = context.watch<WorkoutsController>();
    final habits = context.watch<HabitsController>();
    final profiles = context.watch<ProfileController>();
    final current = habit == null ? null : habits.byId(habit!.id) ?? habit;
    final weekly = current != null && current.interval == HabitInterval.weekly
        ? current.targetFrequency
        : profiles.profile.weeklyWorkouts;
    final p = controller.prefs;
    final locale = Localizations.localeOf(context).toString();
    final first = loadStart(controller.workouts, AppClock.cutoffHour);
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
                  value: '$weekly×',
                  onTap: () async {
                    final v = await showNumberKeypadDialog(
                      context,
                      title: l.workout_set_weekly,
                      value: weekly.toDouble(),
                    );
                    if (v == null || v < 1) return;
                    final n = v.round().clamp(1, 7);
                    await profiles.update(
                      profiles.profile.copyWith(weeklyWorkouts: n),
                    );
                    if (current != null) {
                      await habits.update(
                        current.copyWith(
                          interval: HabitInterval.weekly,
                          targetFrequency: n,
                        ),
                      );
                    }
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.calendarClock,
                  title: l.workout_set_load_since,
                  subtitle: l.workout_set_load_since_sub,
                  value: p.loadSince != null
                      ? DateFormat.yMMMd(locale).format(p.loadSince!)
                      : first == null
                      ? l.workout_set_load_since_auto
                      : DateFormat.yMMMd(locale).format(first),
                  onTap: () => _pickLoadSince(context, controller, first),
                ),
                PickerRow(
                  icon: LucideIcons.heartPulse,
                  title: l.sensor_title,
                  subtitle: p.sensorAddress.isEmpty
                      ? (Helio.paired ? l.sensor_paired('Helio Strap') : l.sensor_none)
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
                    onChanged: (v) => controller.setPrefs(p.copyWith(useGps: v)),
                  ),
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.footprints,
                  title: l.workout_set_steps,
                  subtitle: l.workout_set_steps_sub,
                  trailing: Switch(
                    value: p.useStepCounter,
                    onChanged: (v) => controller.setPrefs(p.copyWith(useStepCounter: v)),
                  ),
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.sun,
                  title: l.workout_set_screen,
                  trailing: Switch(
                    value: p.keepScreenOn,
                    onChanged: (v) => controller.setPrefs(p.copyWith(keepScreenOn: v)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionLabel(l.goal_section),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(l.goal_section_sub, style: TextStyle(fontSize: 12.5, color: context.tokens.muted)),
          ),
          Card(
            child: Column(
              children: [
                for (final (i, g) in TrainingGoal.values.indexed) ...[
                  if (i > 0) settingsDivider(context),
                  CheckboxListTile(
                    key: ValueKey('goal-${g.name}'),
                    value: p.goals.contains(g),
                    secondary: Icon(goalIcon(g)),
                    title: Text(
                      p.goals.contains(g) ? '${p.goals.indexOf(g) + 1}. ${goalName(context, g)}' : goalName(context, g),
                    ),
                    subtitle: Text(goalAbout(context, g)),
                    // Picked in order of importance: the first one counts most.
                    onChanged: (on) => controller.setPrefs(
                      p.copyWith(
                        goals: on == true ? [...p.goals, g] : [...p.goals]
                          ..remove(g),
                      ),
                    ),
                  ),
                ],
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
                    subtitle: controller.usage[s] == null ? null : Text('${controller.usage[s]}×'),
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

Future<void> _pickLoadSince(
  BuildContext context,
  WorkoutsController controller,
  DateTime? first,
) async {
  final l = context.l10n;
  final p = controller.prefs;
  final today = AppClock.today();
  final locale = Localizations.localeOf(context).toString();
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(LucideIcons.history),
            title: Text(l.workout_set_load_since_auto),
            subtitle: first == null ? null : Text(DateFormat.yMMMd(locale).format(first)),
            trailing: p.loadSince == null ? const Icon(LucideIcons.check) : null,
            onTap: () => Navigator.pop(context, 'auto'),
          ),
          ListTile(
            leading: const Icon(LucideIcons.calendarClock),
            title: Text(l.workout_set_load_since_pick),
            subtitle: p.loadSince == null ? null : Text(DateFormat.yMMMd(locale).format(p.loadSince!)),
            trailing: p.loadSince != null ? const Icon(LucideIcons.check) : null,
            onTap: () => Navigator.pop(context, 'pick'),
          ),
          ListTile(
            leading: const Icon(LucideIcons.rotateCcw),
            title: Text(l.workout_set_load_since_today),
            onTap: () => Navigator.pop(context, 'today'),
          ),
        ],
      ),
    ),
  );
  if (choice == 'auto') {
    await controller.setPrefs(p.copyWith(clearLoadSince: true));
  } else if (choice == 'today') {
    await controller.setPrefs(p.copyWith(loadSince: today));
  } else if (choice == 'pick' && context.mounted) {
    final picked = await showDatePicker(
      context: context,
      initialDate: p.loadSince ?? first ?? today,
      firstDate: DateTime(2000),
      lastDate: today,
      helpText: l.workout_set_load_since,
    );
    if (picked != null) {
      await controller.setPrefs(p.copyWith(loadSince: picked));
    }
  }
}
