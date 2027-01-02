// its mAI life: what Today shows above the habit list: the pinned start
// and end of day cards, today's agenda, smart habit cards and, for a fresh
// start, recommended habits.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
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
import 'package:its_mai_life/features/today/smart_settings.dart';
import 'package:its_mai_life/features/trackers/widgets/allergy_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart';
import 'package:its_mai_life/features/trackers/widgets/log_trackers.dart';
import 'package:its_mai_life/features/trackers/widgets/meal_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/medication_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/measure_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/recovery_card.dart';
import 'package:its_mai_life/features/trackers/widgets/rhythm_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/work_tracker.dart';
import 'package:its_mai_life/features/today/today_agenda.dart';

/// Habits that are shown as their own card instead of a list row.
bool hasSmartCard(Habit h) =>
    !h.isArchived &&
    ((h.special == 'workout' && h.kind == HabitKind.positive) ||
        (h.special == 'sleep' && h.kind == HabitKind.quantitative) ||
        (h.kind == HabitKind.quantitative &&
            const {
              'tasks',
              'steps',
              'heart',
              'checkin',
              'screen',
              'bp',
              'weight',
              'glucose',
              'temp',
              'symptoms',
              'medication',
              'meals',
              'rhythm',
              'allergy',
              'caffeine',
              'alcohol',
              'work',
              'recovery',
            }.contains(h.special)));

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
    final suggest = habits.length < 4 && !LocalStore.setting(_dismissKey, false);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DayCards(),
          if (agenda) const TodayAgenda(),
          // The cards chosen for Home, in full.
          ValueListenableBuilder(
            valueListenable: HomeTrackers.revision,
            builder: (context, _, _) {
              final shown = HomeTrackers.ids;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final h in smart)
                    if (shown.contains(h.id)) smartCard(h),
                ],
              );
            },
          ),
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
  'bp' => LucideIcons.activity,
  'weight' => LucideIcons.scale,
  'glucose' => LucideIcons.droplet,
  'temp' => LucideIcons.thermometer,
  'symptoms' => LucideIcons.stethoscope,
  'medication' => LucideIcons.pill,
  'meals' => LucideIcons.utensils,
  'rhythm' => LucideIcons.sunrise,
  'allergy' => LucideIcons.flower,
  'caffeine' => LucideIcons.coffee,
  'alcohol' => LucideIcons.wine,
  'work' => LucideIcons.briefcase,
  'recovery' => LucideIcons.batteryCharging,
  _ => LucideIcons.moon,
};

Widget smartCard(Habit h) => switch (h.special) {
  'workout' => WorkoutCard(key: ValueKey('w-${h.id}'), habit: h),
  'tasks' => TasksCard(key: ValueKey('t-${h.id}'), habit: h),
  'steps' => StepsCard(key: ValueKey('p-${h.id}'), habit: h),
  'heart' => HeartCard(key: ValueKey('h-${h.id}'), habit: h),
  'checkin' => CheckinCard(key: ValueKey('c-${h.id}'), habit: h),
  'screen' => ScreenTimeCard(key: ValueKey('st-${h.id}'), habit: h),
  'bp' => BloodPressureCard(key: ValueKey('bp-${h.id}'), habit: h),
  'weight' || 'glucose' || 'temp' => MeasureCard(key: ValueKey('m-${h.id}'), habit: h),
  'symptoms' => SymptomsCard(key: ValueKey('sy-${h.id}'), habit: h),
  'medication' => MedicationCard(key: ValueKey('med-${h.id}'), habit: h),
  'meals' => MealCard(key: ValueKey('meal-${h.id}'), habit: h),
  'rhythm' => RhythmCard(key: ValueKey('rh-${h.id}'), habit: h),
  'allergy' => AllergyCard(key: ValueKey('al-${h.id}'), habit: h),
  'caffeine' || 'alcohol' => DrinkTrackerCard(key: ValueKey('dr-${h.id}'), habit: h),
  'work' => WorkCard(key: ValueKey('wk-${h.id}'), habit: h),
  'recovery' => RecoveryCard(key: ValueKey('rc-${h.id}'), habit: h),
  _ => SleepCard(key: ValueKey('s-${h.id}'), habit: h),
};

/// The smart habits (workout, check-in, ...) and trackers (sleep, steps,
/// heart rate, ...) as one row on Today; tapping it opens their full cards
/// on a page of their own. Only habits count towards "done".
class SmartViews extends StatelessWidget {
  const SmartViews({super.key, required this.habits});

  final List<Habit> habits;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final today = AppClock.now();
    final doable = habits.where((h) => !h.isTracker).toList();
    final trackers = habits.length - doable.length;
    final done = doable.where((h) => h.isCompletedOn(today)).length;
    final summary = [
      if (doable.isNotEmpty) l.smart_views_done('$done', '${doable.length}'),
      if (trackers > 0) l.smart_views_trackers(trackers),
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => AppNavigator.push(const SmartViewsPage()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Icon(LucideIcons.sparkles, size: 18, color: scheme.primary),
              const SizedBox(width: 10),
              Text(
                l.smart_views,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: context.tokens.muted),
                ),
              ),
              Icon(
                LucideIcons.chevronRight,
                size: 20,
                color: context.tokens.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// All smart cards, the habits first and then the trackers.
class SmartViewsPage extends StatelessWidget {
  const SmartViewsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final smart = [
      for (final h in context.watch<HabitsController>().habits)
        if (hasSmartCard(h)) h,
    ];
    final habits = smart.where((h) => !h.isTracker).toList();
    final trackers = smart.where((h) => h.isTracker).toList();
    final both = habits.isNotEmpty && trackers.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.smart_views),
        actions: [
          IconButton(
            tooltip: l.smart_settings,
            onPressed: () => AppNavigator.push(const SmartViewsSettingsPage()),
            icon: const Icon(LucideIcons.settings2),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          if (habits.isNotEmpty) ...[
            if (both) _SmartHeader(l.smart_habits_section, LucideIcons.circleCheck),
            for (final h in habits) smartCard(h),
          ],
          if (trackers.isNotEmpty) ...[
            if (both) _SmartHeader(l.smart_trackers_section, LucideIcons.chartLine),
            for (final h in trackers) smartCard(h),
          ],
        ],
      ),
    );
  }
}

class _SmartHeader extends StatelessWidget {
  const _SmartHeader(this.label, this.icon);

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
      child: Row(
        children: [
          Icon(icon, size: 15, color: muted),
          const SizedBox(width: 8),
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: muted,
            ),
          ),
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
