// its mAI life: what a smart habit's own page offers (sync, settings…).
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/agenda/pages/agenda_page.dart';
import 'package:its_mai_life/features/checkin/pages/checkin_page.dart';
import 'package:its_mai_life/features/checkin/pages/checkin_settings_page.dart';
import 'package:its_mai_life/features/checkin/pages/checkin_stats_page.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/profile/widgets/health_history_sync.dart';
import 'package:its_mai_life/features/special/pages/sleep_settings_page.dart';
import 'package:its_mai_life/features/special/pages/workout_settings_page.dart';
import 'package:its_mai_life/features/special/pages/workouts_page.dart';
import 'package:its_mai_life/services/life_bridge.dart';

typedef SmartAction = ({IconData icon, String label, VoidCallback onTap});

/// The actions of a smart habit, shown on its page.
List<SmartAction> smartActions(BuildContext context, Habit habit) {
  final l = context.l10n;
  SmartAction history(HealthHistory what) => (
    icon: LucideIcons.history,
    label: l.health_history,
    onTap: () => pickHealthHistory(context, what: what),
  );
  return switch (habit.special) {
    'workout' => [
      (
        icon: LucideIcons.listOrdered,
        label: l.workout_history,
        onTap: () => AppNavigator.push(const WorkoutsPage()),
      ),
      history(HealthHistory.workouts),
      (
        icon: LucideIcons.slidersHorizontal,
        label: l.workout_settings,
        onTap: () => AppNavigator.push(WorkoutSettingsPage(habit: habit)),
      ),
    ],
    'sleep' => [
      history(HealthHistory.sleep),
      (
        icon: LucideIcons.slidersHorizontal,
        label: l.sleep_settings,
        onTap: () => AppNavigator.push(SleepSettingsPage(habit: habit)),
      ),
    ],
    'heart' => [history(HealthHistory.sleep)],
    'steps' => [history(HealthHistory.steps)],
    'tasks' => [
      (
        icon: LucideIcons.calendarSync,
        label: l.agenda_title,
        onTap: () => AppNavigator.push(const AgendaPage()),
      ),
    ],
    'checkin' => [
      (
        icon: LucideIcons.play,
        label: l.checkin_title,
        onTap: () => AppNavigator.push(CheckinPage(habitId: habit.id)),
      ),
      (
        icon: LucideIcons.chartLine,
        label: l.checkin_card_trends,
        onTap: () => AppNavigator.push(const CheckinStatsPage()),
      ),
      (
        icon: LucideIcons.slidersHorizontal,
        label: l.checkin_settings,
        onTap: () => AppNavigator.push(const CheckinSettingsPage()),
      ),
    ],
    'screen' => [
      (
        icon: LucideIcons.shieldCheck,
        label: l.screen_card_allow,
        onTap: LifeBridge.openScreenAccess,
      ),
    ],
    _ => const [],
  };
}
