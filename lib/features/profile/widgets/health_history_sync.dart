// its mAI life: pull older Health Connect data into the linked habits.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/utils/app_snackbar.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// What a history sync reads.
enum HealthHistory { all, steps, sleep, workouts }

const healthHistoryDays = [7, 30, 90, 365];

/// Reads the last [days] days from Health Connect into the linked habits.
/// A habit that started later is moved back to the oldest day found.
Future<int> syncHealthHistory(
  BuildContext context,
  int days, {
  HealthHistory what = HealthHistory.all,
}) async {
  final habits = context.read<HabitsController>();
  final workouts = context.read<WorkoutsController>();
  var imported = 0;
  if (what == HealthHistory.all || what == HealthHistory.steps) {
    await HealthSteps.sync(habits, days: days, history: true);
  }
  if (what == HealthHistory.all || what == HealthHistory.sleep) {
    await HealthSync.sync(habits, days: days, history: true);
  }
  if (what == HealthHistory.all || what == HealthHistory.workouts) {
    imported = await workouts.importFromHealth(
      habits,
      days: days,
      force: true,
    );
  }
  return imported;
}

/// Asks how far back to go, then syncs and says so.
Future<void> pickHealthHistory(
  BuildContext context, {
  HealthHistory what = HealthHistory.all,
}) {
  final l = context.l10n;
  return showOptionSheet(
    context,
    title: l.health_history,
    options: [for (final d in healthHistoryDays) l.health_history_days(d)],
    index: -1,
    onSelected: (i) async {
      AppSnackbar.info(context, l.health_history_running);
      await syncHealthHistory(context, healthHistoryDays[i], what: what);
      if (context.mounted) AppSnackbar.success(context, l.health_history_done);
    },
  );
}
