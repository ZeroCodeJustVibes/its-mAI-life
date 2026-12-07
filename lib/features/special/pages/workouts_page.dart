// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/app_empty_state.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/recommended.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/pages/workout_detail_page.dart';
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
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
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
          for (final (i, group) in groupWorkouts(list).indexed)
            _SportGroup(
              key: ValueKey('sport-${group.$1.name}'),
              sport: group.$1,
              workouts: group.$2,
              expanded: i == 0,
            ),
        ],
      ),
    );
  }
}

/// Workouts by sport, newest first inside a sport; the sport done most
/// recently comes first.
List<(Sport, List<Workout>)> groupWorkouts(List<Workout> workouts) {
  final groups = <Sport, List<Workout>>{};
  for (final w in workouts) {
    (groups[w.sport] ??= []).add(w);
  }
  for (final list in groups.values) {
    list.sort((a, b) => b.start.compareTo(a.start));
  }
  final ordered = groups.entries.toList()
    ..sort((a, b) => b.value.first.start.compareTo(a.value.first.start));
  return [for (final e in ordered) (e.key, e.value)];
}

class _SportGroup extends StatelessWidget {
  const _SportGroup({
    super.key,
    required this.sport,
    required this.workouts,
    required this.expanded,
  });

  final Sport sport;
  final List<Workout> workouts;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final total = workouts.fold(Duration.zero, (sum, w) => sum + w.duration);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: expanded,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(sport.icon),
        title: Text(
          sportLabel(context, sport),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${l.workout_group_count(workouts.length)} · ${formatDuration(total)}',
        ),
        children: [
          for (final w in workouts)
            ListTile(
              title: Text(workoutSummary(context, w)),
              subtitle: Text(
                [
                  DateFormat.yMMMEd().add_Hm().format(w.start),
                  if (w.kcal != null) '${w.kcal!.round()} kcal',
                  if (w.avgHr != null) 'Ø ${w.avgHr} bpm',
                  if (workoutAppName(w.app) case final app when app.isNotEmpty)
                    app,
                ].join(' · '),
              ),
              trailing: w.source == WorkoutSource.health
                  ? const Icon(LucideIcons.watch, size: 16)
                  : null,
              onTap: () => openWorkout(w),
            ),
        ],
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
