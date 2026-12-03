// its mAI life: one question, four plain answers.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/utils/amount_format.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/settings/state/settings_controller.dart';

/// The four ways a habit can be meant. Each maps onto Streak's habit kinds:
/// [doIt] is a normal habit, [quitIt] an avoid habit, and the two amount goals
/// are an amount habit that counts up or stays under a limit.
enum HabitGoal { doIt, quitIt, reachAtLeast, stayUnder }

HabitGoal goalOf(HabitKind kind, bool atMost) => switch (kind) {
      HabitKind.positive => HabitGoal.doIt,
      HabitKind.negative => HabitGoal.quitIt,
      HabitKind.quantitative =>
        atMost ? HabitGoal.stayUnder : HabitGoal.reachAtLeast,
    };

(HabitKind, bool) kindOf(HabitGoal goal) => switch (goal) {
      HabitGoal.doIt => (HabitKind.positive, false),
      HabitGoal.quitIt => (HabitKind.negative, false),
      HabitGoal.reachAtLeast => (HabitKind.quantitative, false),
      HabitGoal.stayUnder => (HabitKind.quantitative, true),
    };

/// "What's the goal?" as a 2×2 grid of cards with an example each, followed
/// by a sentence that says exactly when a day counts.
class HabitGoalCards extends StatelessWidget {
  const HabitGoalCards({
    super.key,
    required this.kind,
    required this.atMost,
    required this.locked,
    required this.color,
    required this.onChanged,
    this.target = 0,
    this.minimum = 0,
    this.unit = '',
    this.noGoal = false,
  });

  final HabitKind kind;
  final bool atMost;
  final bool locked;
  final Color color;
  final void Function(HabitKind kind, bool atMost) onChanged;
  final double target;
  final double minimum;
  final String unit;
  final bool noGoal;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final current = goalOf(kind, atMost);
    final options = [
      (HabitGoal.doIt, LucideIcons.circleCheck, l.goal_do, l.goal_do_example),
      (HabitGoal.quitIt, LucideIcons.shieldBan, l.goal_quit, l.goal_quit_example),
      (
        HabitGoal.reachAtLeast,
        LucideIcons.trendingUp,
        l.goal_at_least,
        l.goal_at_least_example,
      ),
      (
        HabitGoal.stayUnder,
        LucideIcons.trendingDown,
        l.goal_stay_under,
        l.goal_stay_under_example,
      ),
    ];
    Widget card(int i) {
      final o = options[i];
      return Expanded(
        child: _GoalCard(
          icon: o.$2,
          title: o.$3,
          example: o.$4,
          active: o.$1 == current,
          dimmed: locked && !_sameKind(o.$1, current),
          color: color,
          onTap: locked && !_sameKind(o.$1, current)
              ? null
              : () {
                  final (k, most) = kindOf(o.$1);
                  onChanged(k, most);
                },
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [card(0), const SizedBox(width: 8), card(1)],
          ),
        ),
        const SizedBox(height: 8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [card(2), const SizedBox(width: 8), card(3)],
          ),
        ),
        const SizedBox(height: 10),
        GoalExplanation(
          goal: current,
          target: target,
          minimum: minimum,
          unit: unit,
          noGoal: noGoal,
          color: color,
        ),
      ],
    );
  }

  /// A saved habit can switch between "do it" and "quit it" (both are
  /// yes/no days) and between the two amount goals, but not from yes/no to
  /// an amount: its history would not make sense.
  static bool _sameKind(HabitGoal a, HabitGoal b) =>
      _amount(a) == _amount(b);

  static bool _amount(HabitGoal g) =>
      g == HabitGoal.reachAtLeast || g == HabitGoal.stayUnder;
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({
    required this.icon,
    required this.title,
    required this.example,
    required this.active,
    required this.dimmed,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String example;
  final bool active;
  final bool dimmed;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final express = context.watch<SettingsController>().isExpressStyle;
    return Semantics(
      button: true,
      selected: active,
      label: title,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 180),
          opacity: dimmed ? 0.35 : 1,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(
              color: active
                  ? color.withValues(alpha: 0.16)
                  : scheme.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(express ? 22 : 16),
              border: Border.all(
                color: active ? color : Colors.transparent,
                width: 1.6,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon,
                        size: 18,
                        color: active ? color : context.tokens.muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: active ? scheme.onSurface : null,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  example,
                  style: TextStyle(fontSize: 12, color: context.tokens.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The sentence under the goal cards: when does a day count?
class GoalExplanation extends StatelessWidget {
  const GoalExplanation({
    super.key,
    required this.goal,
    required this.color,
    this.target = 0,
    this.minimum = 0,
    this.unit = '',
    this.noGoal = false,
  });

  final HabitGoal goal;
  final Color color;
  final double target;
  final double minimum;
  final String unit;
  final bool noGoal;

  @override
  Widget build(BuildContext context) {
    final text = explain(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: Container(
        key: ValueKey(text),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(LucideIcons.info, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.35)),
            ),
          ],
        ),
      ),
    );
  }

  String explain(BuildContext context) {
    final l = context.l10n;
    String amount(double v) =>
        unit.isEmpty ? formatAmount(v) : '${formatAmount(v)} $unit';
    switch (goal) {
      case HabitGoal.doIt:
        return l.goal_do_explain;
      case HabitGoal.quitIt:
        return l.goal_quit_explain;
      case HabitGoal.reachAtLeast:
        if (noGoal || target <= 0) return l.goal_any_amount_explain;
        if (minimum > 0 && minimum < target) {
          return l.goal_at_least_min_explain(amount(target), amount(minimum));
        }
        return l.goal_at_least_explain(amount(target));
      case HabitGoal.stayUnder:
        if (noGoal || target <= 0) return l.goal_any_amount_explain;
        return l.goal_stay_under_explain(amount(target));
    }
  }
}

/// A tappable option row used for the extra goal settings. Looks the same
/// in every app style: icon, title, optional hint and the current value.
class HabitOptionRow extends StatelessWidget {
  const HabitOptionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.color,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String value;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final express = context.watch<SettingsController>().isExpressStyle;
    final radius = BorderRadius.circular(express ? 22 : 16);
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.tokens.muted,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Picks one habit from [habits]. Returns its id, '' for [none], or null
/// when dismissed.
Future<String?> showHabitPickerSheet(
  BuildContext context, {
  required String title,
  required String none,
  required List<Habit> habits,
  String selected = '',
}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(LucideIcons.circleSlash),
              title: Text(none),
              trailing: selected.isEmpty ? const Icon(LucideIcons.check) : null,
              onTap: () => Navigator.of(context).pop(''),
            ),
            for (final h in habits)
              ListTile(
                leading: Icon(LucideIcons.circleDot, color: h.color),
                title: Text(h.name),
                trailing:
                    h.id == selected ? const Icon(LucideIcons.check) : null,
                onTap: () => Navigator.of(context).pop(h.id),
              ),
          ],
        ),
      ),
    ),
  );
}

/// "this week", "last 30 days" and so on for a period goal; empty for a
/// daily one.
String periodLabel(BuildContext context, Habit habit) {
  if (!habit.hasPeriodGoal) return '';
  final l = context.l10n;
  final week = habit.goalPeriod == GoalPeriod.week;
  if (habit.rollingWindow) return week ? l.period_last_7 : l.period_last_30;
  return week ? l.period_suffix_week : l.period_suffix_month;
}
