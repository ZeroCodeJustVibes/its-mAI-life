// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/core/widgets/section_label.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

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
    final unsupported = _access.isNotEmpty &&
        _access.values.every((a) => a == HealthAccess.unsupported);
    String title(HealthKind k) => switch (k) {
          HealthKind.steps => l.health_kind_steps,
          HealthKind.sleep => l.health_kind_sleep,
          HealthKind.heart => l.health_kind_heart,
          HealthKind.exercise => l.health_kind_exercise,
        };
    String sub(HealthKind k) => switch (k) {
          HealthKind.steps => l.health_kind_steps_sub,
          HealthKind.sleep => l.health_kind_sleep_sub,
          HealthKind.heart => l.health_kind_heart_sub,
          HealthKind.exercise => l.health_kind_exercise_sub,
        };
    IconData icon(HealthKind k) => switch (k) {
          HealthKind.steps => LucideIcons.footprints,
          HealthKind.sleep => LucideIcons.moon,
          HealthKind.heart => LucideIcons.heartPulse,
          HealthKind.exercise => LucideIcons.dumbbell,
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
