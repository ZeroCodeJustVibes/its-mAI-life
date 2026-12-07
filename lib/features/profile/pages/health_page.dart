// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:its_mai_life/features/profile/widgets/health_history_sync.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/app_confirm_dialog.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/core/widgets/section_label.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/habits/widgets/habit_goal_cards.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/recommended.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';
import 'package:its_mai_life/features/wearables/widgets/data_sources.dart';

class HealthPage extends StatefulWidget {
  const HealthPage({super.key});

  @override
  State<HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<HealthPage> {
  final _access = <HealthKind, HealthAccess>{};
  SleepSession? _sleep;
  HeartSummary? _heart;
  List<ExerciseSession> _workouts = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    for (final k in HealthKind.values) {
      _access[k] = await HealthConnect.access([k]);
    }
    final today = AppClock.today();
    if (_access[HealthKind.sleep] == HealthAccess.granted) {
      final list = await HealthConnect.sleep(
        today.subtract(const Duration(hours: 12)),
        DateTime.now(),
      );
      _sleep = (list == null || list.isEmpty) ? null : list.last;
    }
    if (_access[HealthKind.heart] == HealthAccess.granted) {
      _heart = await HealthConnect.heart(today, DateTime.now());
    }
    if (_access[HealthKind.exercise] == HealthAccess.granted) {
      _workouts =
          await HealthConnect.exercise(today.addDays(-6), DateTime.now()) ??
          const [];
    }
    if (mounted) setState(() {});
  }

  Future<void> _allow(HealthKind kind) async {
    await HealthConnect.request([kind]);
    await _load();
    if (!mounted) return;
    final habits = context.read<HabitsController>();
    unawaited(HealthSync.sync(habits));
    if (kind == HealthKind.steps) unawaited(HealthSteps.sync(habits));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final unsupported =
        _access.isNotEmpty &&
        _access.values.every((a) => a == HealthAccess.unsupported);
    String title(HealthKind k) => switch (k) {
      HealthKind.steps => l.health_kind_steps,
      HealthKind.sleep => l.health_kind_sleep,
      HealthKind.heart => l.health_kind_heart,
      HealthKind.exercise => l.health_kind_exercise,
      HealthKind.activity => l.health_kind_activity,
      HealthKind.body => l.health_kind_body,
      HealthKind.vitals => l.health_kind_vitals,
      HealthKind.fitness => l.health_kind_fitness,
      HealthKind.temperature => l.health_kind_temperature,
      HealthKind.glucose => l.health_kind_glucose,
    };
    String sub(HealthKind k) => switch (k) {
      HealthKind.steps => l.health_kind_steps_sub,
      HealthKind.sleep => l.health_kind_sleep_sub,
      HealthKind.heart => l.health_kind_heart_sub,
      HealthKind.exercise => l.health_kind_exercise_sub,
      HealthKind.activity => l.health_kind_activity_sub,
      HealthKind.body => l.health_kind_body_sub,
      HealthKind.vitals => l.health_kind_vitals_sub,
      HealthKind.fitness => l.health_kind_fitness_sub,
      HealthKind.temperature => l.health_kind_temperature_sub,
      HealthKind.glucose => l.health_kind_glucose_sub,
    };
    IconData icon(HealthKind k) => switch (k) {
      HealthKind.steps => LucideIcons.footprints,
      HealthKind.sleep => LucideIcons.moon,
      HealthKind.heart => LucideIcons.heartPulse,
      HealthKind.exercise => LucideIcons.dumbbell,
      HealthKind.activity => LucideIcons.flame,
      HealthKind.body => LucideIcons.scale,
      HealthKind.vitals => LucideIcons.wind,
      HealthKind.fitness => LucideIcons.gauge,
      HealthKind.temperature => LucideIcons.thermometer,
      HealthKind.glucose => LucideIcons.droplet,
    };

    return Scaffold(
      appBar: AppBar(title: Text(l.health_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Text(unsupported ? l.health_unsupported : l.health_intro),
          ),
          DataSourcesCard(
            onChanged: () {
              unawaited(_load());
              final habits = context.read<HabitsController>();
              unawaited(HealthSync.sync(habits));
              unawaited(HealthSteps.sync(habits));
            },
          ),
          if (!HealthConnect.enabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: Text(
                l.health_off_note,
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  for (final k in HealthKind.values) ...[
                    if (k != HealthKind.values.first) settingsDivider(context),
                    SettingRow(
                      icon: icon(k),
                      title: title(k),
                      subtitle: sub(k),
                      trailing: switch (_access[k]) {
                        HealthAccess.granted => Text(
                          l.health_allowed,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        HealthAccess.denied => FilledButton.tonal(
                          onPressed: () => _allow(k),
                          child: Text(l.health_allow),
                        ),
                        _ => const Text('–'),
                      },
                    ),
                  ],
                ],
              ),
            ),
          if (!unsupported) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(LucideIcons.history),
                title: Text(l.health_history),
                subtitle: Text(l.health_history_sub),
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: () => pickHealthHistory(context),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(LucideIcons.bike),
                title: Text(l.health_strava),
                subtitle: Text(l.health_strava_sub),
              ),
            ),
            const SizedBox(height: 16),
            SectionLabel(l.health_links),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Text(l.health_links_sub),
            ),
            Card(
              child: Column(
                children: [
                  for (final k in _LinkRow.kinds) ...[
                    if (k != _LinkRow.kinds.first) settingsDivider(context),
                    _LinkRow(kind: k, icon: icon(k), title: title(k)),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (!unsupported)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: HealthSteps.openSettings,
                icon: const Icon(LucideIcons.settings2, size: 18),
                label: Text(l.health_manage),
              ),
            ),
          if (_access[HealthKind.sleep] == HealthAccess.granted ||
              _access[HealthKind.heart] == HealthAccess.granted) ...[
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  if (_access[HealthKind.sleep] == HealthAccess.granted)
                    SettingRow(
                      icon: LucideIcons.bedDouble,
                      title: l.health_last_night,
                      subtitle: _sleep == null
                          ? l.health_none
                          : l.health_sleep_value(
                              formatDuration(_sleep!.asleep),
                              formatDuration(_sleep!.inBed),
                            ),
                      trailing: const SizedBox.shrink(),
                    ),
                  if (_access[HealthKind.heart] == HealthAccess.granted)
                    SettingRow(
                      icon: LucideIcons.heartPulse,
                      title: l.health_resting_today,
                      subtitle: _heart?.resting == null
                          ? (_heart?.avg == null
                                ? l.health_none
                                : 'Ø ${_heart!.avg} bpm')
                          : '${_heart!.resting} bpm',
                      trailing: const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          ],
          if (_access[HealthKind.exercise] == HealthAccess.granted) ...[
            const SizedBox(height: 16),
            SectionLabel(l.health_recent_workouts),
            if (_workouts.isEmpty)
              Card(
                child: ListTile(title: Text(l.health_none)),
              )
            else
              for (final w in _workouts.reversed)
                Card(
                  child: ListTile(
                    leading: Icon(Sport.fromHealthType(w.type).icon),
                    title: Text(
                      w.title.isNotEmpty
                          ? w.title
                          : sportLabel(context, Sport.fromHealthType(w.type)),
                    ),
                    subtitle: Text(
                      [
                        DateFormat.MMMEd().add_Hm().format(w.start),
                        formatDuration(w.duration),
                        if (w.meters != null && w.meters! > 0)
                          '${(w.meters! / 1000).toStringAsFixed(1)} km',
                      ].join(' · '),
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

/// Which habit a kind of health data fills in.
class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.kind, required this.icon, required this.title});

  final HealthKind kind;
  final IconData icon;
  final String title;

  /// Kinds that fill a habit or tracker of their own; the others add to
  /// one of these (activity to steps, vitals to sleep, VO2 max to heart).
  static const kinds = [
    HealthKind.steps,
    HealthKind.sleep,
    HealthKind.heart,
    HealthKind.exercise,
    HealthKind.body,
    HealthKind.glucose,
    HealthKind.temperature,
  ];

  static String _special(HealthKind kind) => switch (kind) {
    HealthKind.steps || HealthKind.activity => 'steps',
    HealthKind.sleep || HealthKind.vitals => 'sleep',
    HealthKind.heart || HealthKind.fitness => 'heart',
    HealthKind.exercise => 'workout',
    HealthKind.body => 'weight',
    HealthKind.glucose => 'glucose',
    HealthKind.temperature => 'temp',
  };

  static bool linked(HealthKind kind, Habit h) => switch (kind) {
    HealthKind.steps => h.readsSteps,
    _ => h.special == _special(kind),
  };

  static bool fits(HealthKind kind, Habit h) {
    if (h.isArchived) return false;
    final amount = h.kind == HabitKind.quantitative && !h.isScale;
    final free = h.special.isEmpty || linked(kind, h);
    return free &&
        switch (kind) {
          HealthKind.steps => amount && !h.isTimeAmount,
          HealthKind.sleep => amount && h.isTimeAmount,
          HealthKind.heart => amount && !h.isTimeAmount,
          HealthKind.exercise => h.kind == HabitKind.positive,
          _ => amount && !h.isTimeAmount,
        };
  }

  static String _template(HealthKind kind) => _special(kind);

  Habit _link(Habit h, bool on) => switch (kind) {
    HealthKind.steps => h.copyWith(
      healthSteps: on,
      quantKind: on ? QuantKind.generic : h.quantKind,
    ),
    _ => h.copyWith(special: on ? _special(kind) : ''),
  };

  Future<void> _pick(BuildContext context) async {
    final l = context.l10n;
    final habits = context.read<HabitsController>();
    final workouts = context.read<WorkoutsController>();
    final profile = context.read<ProfileController>().profile;
    final current = habits.habits.where((h) => linked(kind, h)).firstOrNull;
    final options = habits.habits.where((h) => fits(kind, h)).toList();
    if (options.isEmpty) {
      final add = await showAppConfirmDialog(
        context,
        title: l.health_link_create,
        message: l.health_link_no_fit,
        confirmLabel: l.health_link_create,
      );
      if (add != true || !context.mounted) return;
      await RecommendedHabit.byKey(_template(kind)).create(
        context,
        habits,
        profile,
      );
    } else {
      final picked = await showHabitPickerSheet(
        context,
        title: l.health_link_pick,
        none: l.health_link_none,
        habits: options,
        selected: current?.id ?? '',
      );
      if (picked == null || picked == current?.id) return;
      if (current != null) await habits.update(_link(current, false));
      final next = habits.byId(picked);
      if (next != null) await habits.update(_link(next, true));
    }
    switch (kind) {
      case HealthKind.steps:
        await HealthSteps.sync(habits);
      case HealthKind.exercise:
        await workouts.backfill(habits);
        await workouts.importFromHealth(habits);
      default:
        await HealthSync.sync(habits);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final current = context
        .watch<HabitsController>()
        .habits
        .where((h) => linked(kind, h))
        .firstOrNull;
    return PickerRow(
      icon: icon,
      title: title,
      value: current?.name ?? l.health_link_none,
      onTap: () => _pick(context),
    );
  }
}
