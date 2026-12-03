// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/app_empty_state.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/recommended.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/pages/workout_form_page.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/workout_card.dart';
import 'package:its_mai_life/features/special/widgets/workout_format.dart';

class WorkoutsPage extends StatelessWidget {
  const WorkoutsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final controller = context.watch<WorkoutsController>();
    final list = controller.workouts;
    final habit = context
        .watch<HabitsController>()
        .habits
        .where(WorkoutsController.isWorkoutHabit)
        .firstOrNull;
    final header = habit != null
        ? WorkoutCard(habit: habit)
        : const _AddWorkoutHabit();
    return Scaffold(
      appBar: AppBar(
        title: Text(l.workouts_title),
        actions: [
          IconButton(
            tooltip: l.sleep_connect,
            onPressed: () => importWorkouts(context),
            icon: const Icon(LucideIcons.refreshCw),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: l.workout_log_past,
        onPressed: () => AppNavigator.push(
          WorkoutFormPage.blank(controller.prefs.lastSport),
        ),
        child: const Icon(LucideIcons.plus),
      ),
      body: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              itemCount: list.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      if (list.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: AppEmptyState(
                            icon: LucideIcons.dumbbell,
                            title: l.workout_none_yet,
                            message: l.workout_set_auto_import_sub,
                          ),
                        ),
                    ],
                  );
                }
                final w = list[index - 1];
                return Card(
                  child: ListTile(
                    leading: Icon(w.sport.icon),
                    title: Text(workoutSummary(context, w)),
                    subtitle: Text(
                      [
                        DateFormat.yMMMEd().add_Hm().format(w.start),
                        if (w.kcal != null) '${w.kcal!.round()} kcal',
                        if (w.avgHr != null) 'Ø ${w.avgHr} bpm',
                      ].join(' · '),
                    ),
                    trailing: w.source == WorkoutSource.health
                        ? const Icon(LucideIcons.watch, size: 16)
                        : null,
                    onTap: () => AppNavigator.push(WorkoutFormPage(workout: w)),
                  ),
                );
              },
            ),
    );
  }
}

/// Offers to put the Workout card on Today when there is no workout habit.
class _AddWorkoutHabit extends StatelessWidget {
  const _AddWorkoutHabit();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final template = RecommendedHabit.byKey('workout');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.dumbbell),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l.workout_mode_title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(l.workout_mode_body),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(LucideIcons.plus, size: 18),
              label: Text(l.workout_mode_add),
              onPressed: () async {
                final habits = context.read<HabitsController>();
                final workouts = context.read<WorkoutsController>();
                await template.create(
                  context,
                  habits,
                  context.read<ProfileController>().profile,
                );
                await workouts.backfill(habits);
              },
            ),
          ],
        ),
      ),
    );
  }
}
