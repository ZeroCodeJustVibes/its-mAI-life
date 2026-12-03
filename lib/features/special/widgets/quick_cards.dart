// its mAI life: smart cards fed by Health Connect: steps and heart rate.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// Steps from Health Connect, with distance and a sync button.
class StepsCard extends StatefulWidget {
  const StepsCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<StepsCard> createState() => _StepsCardState();
}

class _StepsCardState extends State<StepsCard> {
  bool _syncing = false;

  Future<void> _sync() async {
    setState(() => _syncing = true);
    await HealthSteps.sync(context.read<HabitsController>());
    if (mounted) setState(() => _syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = widget.habit;
    final today = AppClock.today();
    final steps = habit.amountOn(today) ?? 0;
    final goal = habit.goalOn(today);
    final km = steps * 0.75 / 1000;
    final week = [
      for (var i = 1; i <= 7; i++) habit.amountOn(today.addDays(-i)) ?? 0,
    ];
    final avg = week.reduce((a, b) => a + b) / week.length;
    return SpecialCard(
      habit: habit,
      icon: LucideIcons.footprints,
      title: habit.name,
      subtitle: l.steps_card_today(
        habit.amountText(steps),
        habit.amountText(goal),
      ),
      progress: goal <= 0 ? null : (steps / goal).clamp(0, 1).toDouble(),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l.steps_card_detail(
                km.toStringAsFixed(1),
                habit.amountText(avg.roundToDouble()),
              ),
              style: TextStyle(fontSize: 13, color: context.tokens.muted),
            ),
          ),
          TextButton.icon(
            onPressed: _syncing || !habit.healthSteps ? null : _sync,
            icon: _syncing
                ? const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(LucideIcons.refreshCw, size: 16),
            label: Text(l.steps_card_sync),
          ),
        ],
      ),
    );
  }
}

/// Resting heart rate from Health Connect: today, the last two weeks and a
/// sync button.
class HeartCard extends StatefulWidget {
  const HeartCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<HeartCard> createState() => _HeartCardState();
}

class _HeartCardState extends State<HeartCard> {
  bool _syncing = false;

  Future<void> _sync() async {
    setState(() => _syncing = true);
    await HealthSync.sync(context.read<HabitsController>());
    if (mounted) setState(() => _syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = widget.habit;
    final today = AppClock.today();
    final days = [
      for (var i = 13; i >= 0; i--) habit.amountOn(today.addDays(-i)) ?? 0,
    ];
    final known = days.where((v) => v > 0).toList();
    final now = days.last;
    final week = days.sublist(7).where((v) => v > 0).toList();
    final avg = week.isEmpty ? 0.0 : week.reduce((a, b) => a + b) / week.length;
    final lo = known.isEmpty ? 0.0 : known.reduce((a, b) => a < b ? a : b);
    final hi = known.isEmpty ? 1.0 : known.reduce((a, b) => a > b ? a : b);
    final muted = context.tokens.muted;
    return SpecialCard(
      habit: habit,
      icon: LucideIcons.heartPulse,
      title: habit.name,
      subtitle: now > 0 ? l.heart_card_today(now.round()) : l.heart_card_none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (known.isNotEmpty)
            SizedBox(
              height: 36,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final v in days)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Container(
                          height: v <= 0
                              ? 3
                              : 8 +
                                    28 *
                                        ((v - lo) /
                                            ((hi - lo) == 0 ? 1 : hi - lo)),
                          decoration: BoxDecoration(
                            color: v <= 0
                                ? muted.withValues(alpha: 0.25)
                                : habit.color,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  week.isEmpty
                      ? l.heart_card_hint
                      : l.heart_card_week(avg.round(), lo.round(), hi.round()),
                  style: TextStyle(fontSize: 13, color: muted),
                ),
              ),
              TextButton.icon(
                onPressed: _syncing ? null : _sync,
                icon: _syncing
                    ? const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.refreshCw, size: 16),
                label: Text(l.steps_card_sync),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
