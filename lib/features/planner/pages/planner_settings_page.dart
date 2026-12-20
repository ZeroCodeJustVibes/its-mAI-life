// its mAI life: working hours, the way to work and time after sport, for the
// day planner.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart' show formatMinuteOfDay, pickMinuteOfDay;
import 'package:its_mai_life/features/planner/data/day_planner.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/planner/data/time_perception.dart';
import 'package:its_mai_life/features/planner/pages/time_perception_settings_page.dart';

class PlannerSettingsPage extends StatefulWidget {
  const PlannerSettingsPage({super.key});

  @override
  State<PlannerSettingsPage> createState() => _PlannerSettingsPageState();
}

class _PlannerSettingsPageState extends State<PlannerSettingsPage> {
  Future<int?> _time(int initial) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    );
    return t == null ? null : t.hour * 60 + t.minute;
  }

  Widget _stepper(String key, int value, int step, int max, Future<void> Function(int) set, {String unit = ' min'}) =>
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: ValueKey('$key-minus'),
            icon: const Icon(LucideIcons.minus, size: 18),
            onPressed: value <= 0 ? null : () async => {await set((value - step).clamp(0, max)), setState(() {})},
          ),
          SizedBox(
            width: 58,
            child: Text(
              '$value min',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            key: ValueKey('$key-plus'),
            icon: const Icon(LucideIcons.plus, size: 18),
            onPressed: value >= max ? null : () async => {await set((value + step).clamp(0, max)), setState(() {})},
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final start = PlannerPrefs.workStart;
    final end = PlannerPrefs.workEnd;
    return Scaffold(
      appBar: AppBar(title: Text(l.planner_settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          // The same times as the sleep goal and the profile: one setting.
          Builder(
            builder: (context) {
              final profiles = context.watch<ProfileController>();
              final p = profiles.profile;
              return Card(
                child: Column(
                  children: [
                    ListTile(
                      key: const ValueKey('planner-wake'),
                      leading: const Icon(LucideIcons.sunrise),
                      title: Text(l.planner_wake_goal),
                      subtitle: Text(l.planner_wake_goal_sub),
                      trailing: Text(
                        formatMinuteOfDay(context, p.wakeMinute),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      onTap: () async {
                        final v = await pickMinuteOfDay(context, p.wakeMinute);
                        if (v != null) await profiles.update(p.copyWith(wakeMinute: v));
                        PlannerPrefs.revision.value++;
                      },
                    ),
                    ListTile(
                      leading: const Icon(LucideIcons.bedDouble),
                      title: Text(l.planner_bed_goal),
                      trailing: Text(
                        formatMinuteOfDay(context, p.bedtimeMinute),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      onTap: () async {
                        final v = await pickMinuteOfDay(context, p.bedtimeMinute);
                        if (v != null) await profiles.update(p.copyWith(bedtimeMinute: v));
                        PlannerPrefs.revision.value++;
                      },
                    ),
                  ],
                ),
              );
            },
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(LucideIcons.squareCheck),
                  title: Text(l.planner_max_tasks_work),
                  trailing: _stepper(
                    'maxWork',
                    PlannerPrefs.maxTasksWork,
                    1,
                    15,
                    PlannerPrefs.setMaxTasksWork,
                    unit: '',
                  ),
                ),
                ListTile(
                  leading: const Icon(LucideIcons.palmtree),
                  title: Text(l.planner_max_tasks_free),
                  subtitle: Text(l.planner_max_tasks_free_sub),
                  trailing: _stepper(
                    'maxFree',
                    PlannerPrefs.maxTasksFree,
                    1,
                    15,
                    PlannerPrefs.setMaxTasksFree,
                    unit: '',
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(LucideIcons.briefcase),
                  title: Text(l.planner_work_start),
                  trailing: Text(
                    formatMinuteOfDay(context, start),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  onTap: () async {
                    final v = await _time(start);
                    if (v != null) await PlannerPrefs.setWorkStart(v);
                    setState(() {});
                  },
                ),
                ListTile(
                  leading: const Icon(LucideIcons.briefcaseBusiness),
                  title: Text(l.planner_work_end),
                  subtitle: Text(end == null ? l.planner_work_end_goal : l.planner_work_end_sub),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        end == null ? '–' : formatMinuteOfDay(context, end),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      if (end != null)
                        IconButton(
                          icon: const Icon(LucideIcons.x, size: 16),
                          onPressed: () async {
                            await PlannerPrefs.setWorkEnd(null);
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                  onTap: () async {
                    final v = await _time(end ?? start + 8 * 60 + 30);
                    if (v != null) await PlannerPrefs.setWorkEnd(v);
                    setState(() {});
                  },
                ),
                ListTile(
                  leading: const Icon(LucideIcons.carFront),
                  title: Text(l.planner_commute),
                  subtitle: Text(l.planner_commute_sub),
                  trailing: _stepper('commute', PlannerPrefs.commute, 5, 180, PlannerPrefs.setCommute),
                ),
              ],
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(LucideIcons.showerHead),
              title: Text(l.planner_shower),
              subtitle: Text(l.planner_shower_sub),
              trailing: _stepper('shower', PlannerPrefs.shower, 5, 90, PlannerPrefs.setShower),
            ),
          ),
          Card(
            child: ListTile(
              key: const ValueKey('time-layer'),
              leading: const Icon(LucideIcons.hourglass),
              title: Text(l.time_layer),
              subtitle: Text(TimeLayerStore.enabled ? l.time_layer_on : l.time_layer_off),
              trailing: const Icon(LucideIcons.chevronRight, size: 18),
              onTap: () async {
                await AppNavigator.push(const TimePerceptionSettingsPage());
                setState(() {});
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: Text(l.planner_settings_help, style: TextStyle(fontSize: 12.5, color: muted)),
          ),
        ],
      ),
    );
  }
}
