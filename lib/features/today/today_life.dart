// its mAI life: what Today shows above the habit list: the pinned start
// and end of day cards, today's agenda, smart habit cards and, for a fresh
// start, recommended habits.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/color_extensions.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/checkin/widgets/checkin_card.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/recommended_sheet.dart';
import 'package:its_mai_life/features/special/widgets/screen_time_card.dart';
import 'package:its_mai_life/features/special/widgets/sleep_card.dart';
import 'package:its_mai_life/features/special/widgets/workout_card.dart';
import 'package:its_mai_life/features/special/widgets/quick_cards.dart';
import 'package:its_mai_life/features/special/widgets/tasks_card.dart';
import 'package:its_mai_life/features/today/day_cards.dart';
import 'package:its_mai_life/features/today/today_agenda.dart';

/// Habits that are shown as their own card instead of a list row.
bool hasSmartCard(Habit h) =>
    !h.isArchived &&
    ((h.special == 'workout' && h.kind == HabitKind.positive) ||
        (h.special == 'sleep' && h.kind == HabitKind.quantitative) ||
        (h.kind == HabitKind.quantitative &&
            const {'tasks', 'steps', 'heart', 'checkin', 'screen'}.contains(h.special)));

class TodayLife extends StatelessWidget {
  const TodayLife({super.key, this.agenda = true});

  /// False when today's agenda already sits in the day's progress card.
  final bool agenda;

  static const _dismissKey = 'recommendedDismissed';

  @override
  Widget build(BuildContext context) {
    final habits = context.watch<HabitsController>().habits;
    final smart = [
      for (final h in habits)
        if (hasSmartCard(h)) h,
    ];
    final suggest =
        habits.length < 4 && !LocalStore.setting(_dismissKey, false);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DayCards(),
          if (agenda) const TodayAgenda(),
          if (smart.isNotEmpty) SmartViews(habits: smart),
          if (suggest) const RecommendedPrompt(),
        ],
      ),
    );
  }
}

IconData smartIcon(Habit h) => switch (h.special) {
      'workout' => LucideIcons.dumbbell,
      'tasks' => LucideIcons.listChecks,
      'steps' => LucideIcons.footprints,
      'heart' => LucideIcons.heartPulse,
      'checkin' => LucideIcons.brain,
      'screen' => LucideIcons.smartphone,
      _ => LucideIcons.moon,
    };

Widget smartCard(Habit h) => switch (h.special) {
      'workout' => WorkoutCard(key: ValueKey('w-${h.id}'), habit: h),
      'tasks' => TasksCard(key: ValueKey('t-${h.id}'), habit: h),
      'steps' => StepsCard(key: ValueKey('p-${h.id}'), habit: h),
      'heart' => HeartCard(key: ValueKey('h-${h.id}'), habit: h),
      'checkin' => CheckinCard(key: ValueKey('c-${h.id}'), habit: h),
      'screen' => ScreenTimeCard(key: ValueKey('st-${h.id}'), habit: h),
      _ => SleepCard(key: ValueKey('s-${h.id}'), habit: h),
    };

/// The smart habits (sleep, workout, check-in, ...) folded into one row on
/// Today; opened, they show their full cards. The choice is remembered.
class SmartViews extends StatefulWidget {
  const SmartViews({super.key, required this.habits});

  static const openKey = 'smartViewsOpen';

  final List<Habit> habits;

  @override
  State<SmartViews> createState() => _SmartViewsState();
}

class _SmartViewsState extends State<SmartViews> {
  late bool _open = LocalStore.setting(SmartViews.openKey, false);

  void _toggle() {
    setState(() => _open = !_open);
    LocalStore.writeSetting(SmartViews.openKey, _open);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final today = AppClock.now();
    final done =
        widget.habits.where((h) => h.isCompletedOn(today)).length;
    final header = Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _toggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Icon(LucideIcons.sparkles, size: 18, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.smart_views,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      l.smart_views_done('$done', '${widget.habits.length}'),
                      style: TextStyle(
                        fontSize: 12,
                        color: context.tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              for (final h in widget.habits)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: _SmartDot(habit: h, done: h.isCompletedOn(today)),
                ),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: _open ? 0.5 : 0,
                duration: const Duration(milliseconds: 220),
                child: Icon(
                  LucideIcons.chevronDown,
                  size: 20,
                  color: context.tokens.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Semantics(
      expanded: _open,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            if (_open) for (final h in widget.habits) smartCard(h),
          ],
        ),
      ),
    );
  }
}

class _SmartDot extends StatelessWidget {
  const _SmartDot({required this.habit, required this.done});

  final Habit habit;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final color = habit.color;
    return Tooltip(
      message: habit.name,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: done ? color : color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          done ? LucideIcons.check : smartIcon(habit),
          size: 15,
          color: done ? color.ink : color,
        ),
      ),
    );
  }
}

/// A small card that opens the recommended habits.
class RecommendedPrompt extends StatefulWidget {
  const RecommendedPrompt({super.key});

  @override
  State<RecommendedPrompt> createState() => _RecommendedPromptState();
}

class _RecommendedPromptState extends State<RecommendedPrompt> {
  bool _gone = false;

  @override
  Widget build(BuildContext context) {
    if (_gone) return const SizedBox.shrink();
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(LucideIcons.sparkles, color: scheme.primary),
        title: Text(l.recommended_title),
        subtitle: Text(l.recommended_sub, maxLines: 2),
        onTap: () => showRecommendedHabits(context),
        trailing: IconButton(
          tooltip: l.close,
          icon: const Icon(LucideIcons.x, size: 18),
          onPressed: () {
            setState(() => _gone = true);
            LocalStore.writeSetting(TodayLife._dismissKey, true);
          },
        ),
      ),
    );
  }
}
