// its mAI life: the Sleep card on Today.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:its_mai_life/features/profile/widgets/health_history_sync.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/pages/sleep_settings_page.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

class SleepCard extends StatefulWidget {
  const SleepCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<SleepCard> createState() => _SleepCardState();
}

class _SleepCardState extends State<SleepCard> {
  SleepSession? _session;
  HealthAccess _access = HealthAccess.unsupported;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final access = await HealthConnect.access([HealthKind.sleep]);
    SleepSession? session;
    if (access == HealthAccess.granted) {
      final list = await HealthConnect.sleep(
        AppClock.today().subtract(const Duration(hours: 12)),
        DateTime.now(),
      );
      if (list != null && list.isNotEmpty) session = list.last;
    }
    if (!mounted) return;
    setState(() {
      _access = access;
      _session = session;
    });
  }

  Future<void> _connect() async {
    await HealthConnect.request([HealthKind.sleep]);
    if (!mounted) return;
    await HealthSync.sync(context.read<HabitsController>());
    await _load();
  }

  Future<void> _log() async {
    final habits = context.read<HabitsController>();
    final today = AppClock.today();
    final current = widget.habit.completions[today.dayKey]?.count ?? 0;
    final v = await showNumberKeypadDialog(
      context,
      title: context.l10n.sleep_log,
      value: current > 0 ? current : widget.habit.perDayTarget,
      clock: true,
      accent: widget.habit.color,
    );
    if (v != null) await habits.setProgress(widget.habit.id, today, v);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit =
        context.watch<HabitsController>().byId(widget.habit.id) ?? widget.habit;
    final profile = context.watch<ProfileController>().profile;
    final today = AppClock.today();
    final minutes = habit.completions[today.dayKey]?.count ?? 0;
    final goal = habit.perDayTarget > 0
        ? habit.perDayTarget
        : profile.sleepGoalMinutes.toDouble();
    final color = habit.color;
    final s = _session;
    final stages = s == null || s.stages.isEmpty
        ? const <(String, Duration, double)>[]
        : [
            ('Deep', s.stage(SleepStage.deep), 1.0),
            ('REM', s.stage(SleepStage.rem), 0.7),
            (
              'Light',
              s.stage(SleepStage.light) + s.stage(SleepStage.sleeping),
              0.45,
            ),
          ];
    final total = stages.fold<int>(0, (a, e) => a + e.$2.inMinutes);

    return SpecialCard(
      habit: habit,
      icon: LucideIcons.moon,
      title: habit.name,
      subtitle: minutes > 0
          ? l.sleep_last_night(
              formatDuration(Duration(minutes: minutes.round())),
              formatDuration(Duration(minutes: goal.round())),
            )
          : l.sleep_not_logged,
      progress: goal <= 0 ? null : (minutes / goal).clamp(0, 1).toDouble(),
      menu: [
        (
          LucideIcons.history,
          l.health_history,
          () => pickHealthHistory(context, what: HealthHistory.sleep),
        ),
        (
          LucideIcons.slidersHorizontal,
          l.sleep_settings,
          () => AppNavigator.push(SleepSettingsPage(habit: habit)),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (total > 0) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Row(
                children: [
                  for (final (_, d, a) in stages)
                    if (d.inMinutes > 0)
                      Expanded(
                        flex: d.inMinutes,
                        child: Container(
                          height: 12,
                          color: color.withValues(alpha: a),
                        ),
                      ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              children: [
                for (final (name, d, _) in stages)
                  Text(
                    '$name ${formatDuration(d)}',
                    style: TextStyle(fontSize: 12, color: context.tokens.muted),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Icon(
                LucideIcons.bedDouble,
                size: 16,
                color: context.tokens.muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l.sleep_window(
                    formatMinuteOfDay(context, profile.bedtimeMinute),
                    formatMinuteOfDay(context, profile.wakeMinute),
                  ),
                  style: TextStyle(fontSize: 12.5, color: context.tokens.muted),
                ),
              ),
              if (_access == HealthAccess.denied)
                TextButton(onPressed: _connect, child: Text(l.sleep_connect)),
              TextButton.icon(
                onPressed: _log,
                icon: const Icon(LucideIcons.pencil, size: 16),
                label: Text(l.sleep_log),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
