// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/data/reminder.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// The Sleep card's settings. Goal and times are shared with the profile.
class SleepSettingsPage extends StatefulWidget {
  const SleepSettingsPage({super.key, required this.habit});

  final Habit habit;

  static const reminderId = 'sleep-bedtime';

  @override
  State<SleepSettingsPage> createState() => _SleepSettingsPageState();
}

class _SleepSettingsPageState extends State<SleepSettingsPage> {
  HealthAccess _access = HealthAccess.unsupported;

  @override
  void initState() {
    super.initState();
    unawaited(
      HealthConnect.access([HealthKind.sleep]).then((a) {
        if (mounted) setState(() => _access = a);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habits = context.watch<HabitsController>();
    final habit = habits.byId(widget.habit.id) ?? widget.habit;
    final profiles = context.watch<ProfileController>();
    final p = profiles.profile;
    final reminder = habit.reminders
        .where((r) => r.id == SleepSettingsPage.reminderId)
        .firstOrNull;

    Future<void> setReminder(bool on, int bedtime) async {
      final others = [
        for (final r in habit.reminders)
          if (r.id != SleepSettingsPage.reminderId) r,
      ];
      final at = (bedtime - 30) % (24 * 60);
      await habits.update(
        habit.copyWith(
          reminders: [
            ...others,
            if (on)
              Reminder(
                id: SleepSettingsPage.reminderId,
                hour: at ~/ 60,
                minute: at % 60,
                days: const [1, 2, 3, 4, 5, 6, 7],
              ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l.sleep_settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Column(
              children: [
                PickerRow(
                  icon: LucideIcons.moon,
                  title: l.profile_sleep_goal,
                  value: formatDuration(
                    Duration(minutes: habit.perDayTarget.round()),
                  ),
                  onTap: () async {
                    final v = await showNumberKeypadDialog(
                      context,
                      title: l.profile_sleep_goal,
                      value: habit.perDayTarget,
                      clock: true,
                    );
                    if (v == null || v <= 0) return;
                    await habits.update(habit.copyWith(perDayTarget: v));
                    await profiles.update(
                      p.copyWith(sleepGoalMinutes: v.round()),
                    );
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.bedDouble,
                  title: l.profile_bedtime,
                  value: formatMinuteOfDay(context, p.bedtimeMinute),
                  onTap: () async {
                    final v = await pickMinuteOfDay(context, p.bedtimeMinute);
                    if (v == null) return;
                    await profiles.update(p.copyWith(bedtimeMinute: v));
                    if (reminder != null) await setReminder(true, v);
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.alarmClock,
                  title: l.profile_wake_time,
                  value: formatMinuteOfDay(context, p.wakeMinute),
                  onTap: () async {
                    final v = await pickMinuteOfDay(context, p.wakeMinute);
                    if (v != null) {
                      await profiles.update(p.copyWith(wakeMinute: v));
                    }
                  },
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.bellRing,
                  title: l.sleep_bedtime_reminder,
                  subtitle: l.sleep_bedtime_reminder_sub,
                  trailing: Switch(
                    value: reminder != null,
                    onChanged: (v) => setReminder(v, p.bedtimeMinute),
                  ),
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.watch,
                  title: l.sleep_import,
                  subtitle: _access == HealthAccess.unsupported
                      ? l.health_unsupported
                      : l.sleep_import_sub,
                  trailing: Switch(
                    value: _access == HealthAccess.granted,
                    onChanged: _access == HealthAccess.unsupported
                        ? null
                        : (v) async {
                            if (!v) {
                              await HealthSteps.openSettings();
                              return;
                            }
                            await HealthConnect.request([HealthKind.sleep]);
                            final a = await HealthConnect.access([
                              HealthKind.sleep,
                            ]);
                            if (!context.mounted) return;
                            setState(() => _access = a);
                            await HealthSync.sync(habits);
                          },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
