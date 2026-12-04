// its mAI life: what Today shows above the habit list: the pinned start
// and end of day cards, today's agenda, smart habit cards and, for a fresh
// start, recommended habits.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/checkin/widgets/checkin_card.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/recommended_sheet.dart';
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
            const {'tasks', 'steps', 'heart', 'checkin'}.contains(h.special)));

class TodayLife extends StatelessWidget {
  const TodayLife({super.key});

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
          const TodayAgenda(),
          for (final h in smart)
            switch (h.special) {
              'workout' => WorkoutCard(key: ValueKey('w-${h.id}'), habit: h),
              'tasks' => TasksCard(key: ValueKey('t-${h.id}'), habit: h),
              'steps' => StepsCard(key: ValueKey('p-${h.id}'), habit: h),
              'heart' => HeartCard(key: ValueKey('h-${h.id}'), habit: h),
              'checkin' => CheckinCard(key: ValueKey('c-${h.id}'), habit: h),
              _ => SleepCard(key: ValueKey('s-${h.id}'), habit: h),
            },
          if (suggest) const RecommendedPrompt(),
        ],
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
