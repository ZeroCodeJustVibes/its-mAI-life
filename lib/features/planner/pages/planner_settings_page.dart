// its mAI life: working hours, the way to work and time after sport, for the
// day planner.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart' show formatMinuteOfDay;
import 'package:its_mai_life/features/planner/data/day_planner.dart';
import 'package:its_mai_life/features/planner/data/time_perception.dart';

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

  Widget _stepper(String key, int value, int step, int max, Future<void> Function(int) set) => Row(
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
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey('time-layer'),
                  secondary: const Icon(LucideIcons.hourglass),
                  title: Text(l.time_layer),
                  subtitle: Text(l.time_layer_sub),
                  value: TimeLayerStore.enabled,
                  onChanged: (v) async {
                    await TimeLayerStore.setEnabled(v);
                    setState(() {});
                  },
                ),
                if (TimeLayerStore.enabled)
                  ListTile(
                    leading: const Icon(LucideIcons.penLine),
                    title: Text(l.time_evening_at),
                    trailing: Text(
                      formatMinuteOfDay(context, TimeLayerStore.eveningAt),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onTap: () async {
                      final v = await _time(TimeLayerStore.eveningAt);
                      if (v != null) await TimeLayerStore.setEveningAt(v);
                      setState(() {});
                    },
                  ),
              ],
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
