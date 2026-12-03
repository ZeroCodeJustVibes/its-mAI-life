// its mAI life: smart cards for drinks, mood and steps on Today.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/features/profile/widgets/health_history_sync.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/habits/widgets/scale_faces.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/services/health_steps.dart';

String _amount(Habit h, double v) =>
    h.unitLabel.isEmpty ? h.amountText(v) : '${h.amountText(v)} ${h.unitLabel}';

/// Drinks: one tap per glass, bottle or cup, with an undo.
class DrinksCard extends StatelessWidget {
  const DrinksCard({super.key, required this.habit});

  final Habit habit;

  /// Glass, bottle, big bottle; scaled to the habit's tap amount.
  List<double> get sizes {
    final step = habit.incrementAmount <= 0 ? 1.0 : habit.incrementAmount;
    return [step, step * 2, step * 3];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final controller = context.read<HabitsController>();
    final today = AppClock.today();
    final done = habit.amountOn(today) ?? 0;
    final goal = habit.goalOn(today);
    final over = habit.capsAmount && done > goal;
    final icons = [
      LucideIcons.glassWater,
      LucideIcons.cupSoda,
      LucideIcons.milk,
    ];
    return SpecialCard(
      habit: habit,
      icon: LucideIcons.glassWater,
      title: habit.name,
      subtitle: habit.capsAmount
          ? l.drinks_card_limit(_amount(habit, done), _amount(habit, goal))
          : l.drinks_card_goal(_amount(habit, done), _amount(habit, goal)),
      progress: goal <= 0 ? null : (done / goal).clamp(0, 1).toDouble(),
      child: Row(
        children: [
          for (final (i, size) in sizes.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: over ? context.tokens.danger : null,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: () =>
                    controller.setProgress(habit.id, today, done + size),
                icon: Icon(icons[i], size: 16),
                label: Text(
                  '+${_amount(habit, size)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          IconButton(
            tooltip: l.drinks_card_undo,
            onPressed: done <= 0
                ? null
                : () => controller.setProgress(
                    habit.id,
                    today,
                    (done - sizes.first).clamp(0, double.infinity),
                  ),
            icon: const Icon(LucideIcons.undo2, size: 18),
          ),
        ],
      ),
    );
  }
}

/// Mood: pick today's face, see the last 7 days' average.
class MoodCard extends StatelessWidget {
  const MoodCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final controller = context.read<HabitsController>();
    final today = AppClock.today();
    final level = (habit.amountOn(today) ?? 0).round();
    final week = [
      for (var i = 0; i < 7; i++)
        if (habit.amountOn(today.addDays(-i)) case final v? when v > 0) v,
    ];
    final average = week.isEmpty
        ? null
        : week.reduce((a, b) => a + b) / week.length;
    return SpecialCard(
      habit: habit,
      icon: LucideIcons.smile,
      title: habit.name,
      subtitle: level > 0
          ? l.mood_card_today(scaleLabel(context, level))
          : l.mood_card_ask,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScaleFaceRow(
            selected: level,
            size: 36,
            labels: false,
            onPick: (v) => controller.setProgress(
              habit.id,
              today,
              v == level ? 0 : v.toDouble(),
            ),
          ),
          if (average != null)
            Text(
              l.mood_card_week(average.toStringAsFixed(1)),
              style: TextStyle(fontSize: 12, color: context.tokens.muted),
            ),
        ],
      ),
    );
  }
}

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
      menu: [
        (
          LucideIcons.history,
          l.health_history,
          () => pickHealthHistory(context, what: HealthHistory.steps),
        ),
      ],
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
