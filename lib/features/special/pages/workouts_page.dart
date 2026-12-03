// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/app_empty_state.dart';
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
    return Scaffold(
      appBar: AppBar(
        title: Text(l.workout_history),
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
      body: list.isEmpty
          ? AppEmptyState(
              icon: LucideIcons.dumbbell,
              title: l.workout_none_yet,
              message: l.workout_set_auto_import_sub,
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final w = list[i];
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
