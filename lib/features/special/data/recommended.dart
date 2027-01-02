// its mAI life: habits almost everyone benefits from, tuned with the
// profile (sleep goal, step goal, water goal, workouts per week).
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/checkin/data/checkin_reminders.dart';
import 'package:its_mai_life/features/habits/data/reminder.dart';
import 'package:its_mai_life/features/habits/state/categories_controller.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/trackers/data/drinks.dart';

class RecommendedHabit {
  const RecommendedHabit({
    required this.key,
    required this.icon,
    required this.color,
    required this.areas,
    this.special = '',
    this.preselected = false,
  });

  final String key;
  final String icon;
  final int color;
  final Set<FocusArea> areas;

  /// Smart habits get their own card on Today.
  final String special;
  final bool preselected;

  /// Trackers record values (sleep, steps, heart rate, ...) rather than
  /// something you do and tick off.
  bool get isTracker => Habit.trackerTypes.contains(special);

  /// Smart habits and trackers live under Settings › Smart views, not
  /// among the templates.
  bool get isSmart => special.isNotEmpty;

  String title(BuildContext context) {
    final l = context.l10n;
    return switch (key) {
      'sleep' => l.rec_sleep,
      'workout' => l.rec_workout,
      'steps' => l.rec_steps,
      'water' => l.rec_water,
      'outside' => l.rec_outside,
      'stretch' => l.rec_stretch,
      'read' => l.rec_read,
      'meditate' => l.rec_meditate,
      'veggies' => l.rec_veggies,
      'screen_bed' => l.rec_screen_bed,
      'journal' => l.rec_journal,
      'heart' => l.rec_heart,
      'bp' => l.rec_bp,
      'weight' => l.rec_weight,
      'glucose' => l.rec_glucose,
      'temp' => l.rec_temp,
      'symptoms' => l.rec_symptoms,
      'medication' => l.rec_medication,
      'meals' => l.rec_meals,
      'rhythm' => l.rec_rhythm,
      'allergy' => l.rec_allergy,
      'caffeine' => l.rec_caffeine,
      'alcohol' => l.rec_alcohol,
      'work' => l.rec_work,
      'recovery' => l.rec_recovery,
      'screen' => l.rec_screen,
      'tasks' => l.agenda_task_habit_name,
      'mood' => l.rec_mood,
      'checkin' => l.rec_checkin,
      _ => l.rec_tidy,
    };
  }

  String subtitle(BuildContext context) {
    final l = context.l10n;
    return switch (key) {
      'sleep' => l.rec_sleep_sub,
      'workout' => l.rec_workout_sub,
      'steps' => l.rec_steps_sub,
      'water' => l.rec_water_sub,
      'outside' => l.rec_outside_sub,
      'stretch' => l.rec_stretch_sub,
      'read' => l.rec_read_sub,
      'meditate' => l.rec_meditate_sub,
      'veggies' => l.rec_veggies_sub,
      'screen_bed' => l.rec_screen_bed_sub,
      'journal' => l.rec_journal_sub,
      'heart' => l.rec_heart_sub,
      'bp' => l.rec_bp_sub,
      'weight' => l.rec_weight_sub,
      'glucose' => l.rec_glucose_sub,
      'temp' => l.rec_temp_sub,
      'symptoms' => l.rec_symptoms_sub,
      'medication' => l.rec_medication_sub,
      'meals' => l.rec_meals_sub,
      'rhythm' => l.rec_rhythm_sub,
      'allergy' => l.rec_allergy_sub,
      'caffeine' => l.rec_caffeine_sub,
      'alcohol' => l.rec_alcohol_sub,
      'work' => l.rec_work_sub,
      'recovery' => l.rec_recovery_sub,
      'screen' => l.rec_screen_sub,
      'tasks' => l.rec_tasks_sub,
      'mood' => l.rec_mood_sub,
      'checkin' => l.rec_checkin_sub,
      _ => l.rec_tidy_sub,
    };
  }

  static const all = [
    RecommendedHabit(
      key: 'sleep',
      icon: 'moon',
      color: 0xFF5E5CE6,
      areas: {FocusArea.sleep, FocusArea.health},
      special: 'sleep',
      preselected: true,
    ),
    RecommendedHabit(
      key: 'workout',
      icon: 'dumbbell',
      color: 0xFFFF6D00,
      areas: {FocusArea.fitness, FocusArea.health},
      special: 'workout',
      preselected: true,
    ),
    RecommendedHabit(
      key: 'steps',
      icon: 'footprints',
      color: 0xFF30D158,
      areas: {FocusArea.fitness, FocusArea.health},
      special: 'steps',
      preselected: true,
    ),
    RecommendedHabit(
      key: 'water',
      icon: 'glassWater',
      color: 0xFF0A84FF,
      areas: {FocusArea.health},
      preselected: true,
    ),
    RecommendedHabit(
      key: 'checkin',
      icon: 'brain',
      color: 0xFF7E57C2,
      areas: {FocusArea.mind, FocusArea.sleep},
      special: 'checkin',
    ),
    RecommendedHabit(
      key: 'mood',
      icon: 'smile',
      color: 0xFFFFB300,
      areas: {FocusArea.mind, FocusArea.health},
    ),
    RecommendedHabit(
      key: 'outside',
      icon: 'sun',
      color: 0xFFFFCC00,
      areas: {FocusArea.health, FocusArea.mind},
    ),
    RecommendedHabit(
      key: 'stretch',
      icon: 'stretch',
      color: 0xFF7ED321,
      areas: {FocusArea.fitness},
    ),
    RecommendedHabit(
      key: 'read',
      icon: 'bookOpen',
      color: 0xFFE67E22,
      areas: {FocusArea.learning, FocusArea.mind},
    ),
    RecommendedHabit(
      key: 'meditate',
      icon: 'brain',
      color: 0xFFBF5AF2,
      areas: {FocusArea.mind},
    ),
    RecommendedHabit(
      key: 'veggies',
      icon: 'salad',
      color: 0xFF34C759,
      areas: {FocusArea.health},
    ),
    RecommendedHabit(
      key: 'screen_bed',
      icon: 'smartphone',
      color: 0xFFFF375F,
      areas: {FocusArea.sleep, FocusArea.mind},
    ),
    RecommendedHabit(
      key: 'journal',
      icon: 'notebookPen',
      color: 0xFFFF9500,
      areas: {FocusArea.mind, FocusArea.work},
    ),
    RecommendedHabit(
      key: 'screen',
      icon: 'smartphone',
      color: 0xFF5AC8FA,
      areas: {FocusArea.mind, FocusArea.sleep},
      special: 'screen',
    ),
    RecommendedHabit(
      key: 'heart',
      icon: 'heartPulse',
      color: 0xFFFF3B30,
      areas: {FocusArea.fitness, FocusArea.health},
      special: 'heart',
    ),
    RecommendedHabit(
      key: 'bp',
      icon: 'activity',
      color: 0xFFE53935,
      areas: {FocusArea.health},
      special: 'bp',
    ),
    RecommendedHabit(
      key: 'recovery',
      icon: 'batteryCharging',
      color: 0xFF30D158,
      areas: {FocusArea.fitness, FocusArea.sleep},
      special: 'recovery',
    ),
    RecommendedHabit(
      key: 'weight',
      icon: 'weight',
      color: 0xFF0A84FF,
      areas: {FocusArea.health, FocusArea.fitness},
      special: 'weight',
    ),
    RecommendedHabit(
      key: 'caffeine',
      icon: 'coffee',
      color: 0xFF8D6E63,
      areas: {FocusArea.sleep, FocusArea.health},
      special: 'caffeine',
    ),
    RecommendedHabit(
      key: 'alcohol',
      icon: 'wine',
      color: 0xFFBF5AF2,
      areas: {FocusArea.sleep, FocusArea.health},
      special: 'alcohol',
    ),
    RecommendedHabit(
      key: 'work',
      icon: 'briefcase',
      color: 0xFF64748B,
      areas: {FocusArea.work},
      special: 'work',
    ),
    RecommendedHabit(
      key: 'symptoms',
      icon: 'stethoscope',
      color: 0xFFFF9500,
      areas: {FocusArea.health},
      special: 'symptoms',
    ),
    RecommendedHabit(
      key: 'medication',
      icon: 'pill',
      color: 0xFF5AC8FA,
      areas: {FocusArea.health},
      special: 'medication',
    ),
    RecommendedHabit(
      key: 'meals',
      icon: 'utensils',
      color: 0xFFFF9F0A,
      areas: {FocusArea.health},
      special: 'meals',
    ),
    RecommendedHabit(
      key: 'allergy',
      icon: 'flower',
      color: 0xFF34C759,
      areas: {FocusArea.health},
      special: 'allergy',
    ),
    RecommendedHabit(
      key: 'rhythm',
      icon: 'sunrise',
      color: 0xFFFFB340,
      areas: {FocusArea.sleep},
      special: 'rhythm',
    ),
    RecommendedHabit(
      key: 'glucose',
      icon: 'droplet',
      color: 0xFFE91E63,
      areas: {FocusArea.health},
      special: 'glucose',
    ),
    RecommendedHabit(
      key: 'temp',
      icon: 'thermometer',
      color: 0xFFFF7043,
      areas: {FocusArea.health},
      special: 'temp',
    ),
    RecommendedHabit(
      key: 'tasks',
      icon: 'listChecks',
      color: 0xFF0A84FF,
      areas: {FocusArea.work},
      special: 'tasks',
    ),
    RecommendedHabit(
      key: 'tidy',
      icon: 'house',
      color: 0xFF64D2FF,
      areas: {FocusArea.work},
    ),
  ];

  /// Recommendations sorted by the user's focus areas, smart ones first.
  static RecommendedHabit byKey(String key) => all.firstWhere((r) => r.key == key);

  static List<RecommendedHabit> forProfile(UserProfile profile) {
    int score(RecommendedHabit r) =>
        (r.preselected ? 4 : 0) +
        r.areas.where(profile.focusAreas.contains).length * 2 +
        (r.special.isNotEmpty ? 1 : 0);
    final list = [...all];
    list.sort((a, b) => score(b).compareTo(score(a)));
    return list;
  }

  /// Already in the list (by smart type or by name).
  bool existsIn(List<Habit> habits, BuildContext context) {
    final name = title(context).toLowerCase();
    return habits.any(
      (h) => (special.isNotEmpty && h.special == special) || h.name.toLowerCase() == name,
    );
  }

  Future<void> create(
    BuildContext context,
    HabitsController habits,
    UserProfile profile,
  ) {
    final l = context.l10n;
    final name = title(context);
    final description = subtitle(context);
    Future<void> make({
      HabitKind kind = HabitKind.positive,
      HabitInterval interval = HabitInterval.daily,
      int frequency = 1,
      List<int> weekdays = const [],
      double target = 1,
      String unit = '',
      double increment = 1,
      QuantKind quant = QuantKind.generic,
      bool tracking = false,
      bool healthSteps = false,
      bool anyAmount = false,
      bool atMost = false,
      double minimum = 0,
      int startMinute = -1,
      String category = '',
      List<Reminder> reminders = const [],
    }) => habits.create(
      name: name,
      icon: icon,
      category: category,
      description: description,
      color: color,
      interval: interval,
      scheduleWeekdays: weekdays,
      targetFrequency: frequency,
      reminders: reminders,
      kind: kind,
      perDayTarget: target,
      unitLabel: unit,
      incrementAmount: increment,
      quantKind: quant,
      tracking: tracking,
      healthSteps: healthSteps,
      anyAmount: anyAmount,
      atMost: atMost,
      minimumAmount: minimum,
      startMinute: startMinute,
      special: special,
    );
    return switch (key) {
      'sleep' => make(
        kind: HabitKind.quantitative,
        quant: QuantKind.time,
        target: profile.sleepGoalMinutes.toDouble(),
        unit: l.unit_min_short,
        increment: 30,
        minimum: (profile.sleepGoalMinutes - 90).clamp(240, 600).toDouble(),
      ),
      'workout' => make(
        interval: HabitInterval.weekly,
        frequency: profile.weeklyWorkouts.clamp(1, 7),
      ),
      'steps' => make(
        kind: HabitKind.quantitative,
        target: profile.stepGoal.toDouble(),
        unit: l.health_unit_steps,
        increment: 1000,
        healthSteps: true,
        minimum: (profile.stepGoal / 2).roundToDouble(),
      ),
      'water' => make(
        kind: HabitKind.quantitative,
        quant: QuantKind.water,
        target: profile.waterGoalMl.toDouble(),
        unit: 'ml',
        increment: 250,
      ),
      'outside' => make(
        kind: HabitKind.quantitative,
        quant: QuantKind.time,
        target: 15,
        unit: l.unit_min_short,
        increment: 5,
      ),
      'stretch' => make(
        kind: HabitKind.quantitative,
        quant: QuantKind.time,
        target: 10,
        unit: l.unit_min_short,
        increment: 5,
        minimum: 3,
      ),
      'read' => make(
        kind: HabitKind.quantitative,
        target: 10,
        unit: l.quant_unit_pages,
        increment: 1,
        minimum: 2,
      ),
      'meditate' => make(
        kind: HabitKind.quantitative,
        quant: QuantKind.time,
        target: 10,
        unit: l.unit_min_short,
        increment: 5,
        minimum: 2,
      ),
      'screen_bed' => make(kind: HabitKind.negative),
      'screen' => make(
        kind: HabitKind.quantitative,
        quant: QuantKind.time,
        target: 120,
        unit: l.unit_min_short,
        increment: 15,
        atMost: true,
      ),
      'heart' => make(
        kind: HabitKind.quantitative,
        unit: 'bpm',
        target: 0,
        tracking: true,
      ),
      'bp' => make(
        kind: HabitKind.quantitative,
        unit: 'mmHg',
        target: 0,
        tracking: true,
      ),
      'weight' => make(
        kind: HabitKind.quantitative,
        unit: 'kg',
        target: 0,
        tracking: true,
      ),
      'glucose' => make(
        kind: HabitKind.quantitative,
        unit: 'mmol/l',
        target: 0,
        tracking: true,
      ),
      'temp' => make(
        kind: HabitKind.quantitative,
        unit: '°C',
        target: 0,
        tracking: true,
      ),
      'symptoms' => make(
        kind: HabitKind.quantitative,
        unit: '/10',
        target: 0,
        tracking: true,
      ),
      'medication' => make(
        kind: HabitKind.quantitative,
        unit: '×',
        target: 0,
        tracking: true,
      ),
      'meals' => make(
        kind: HabitKind.quantitative,
        unit: '×',
        target: 0,
        tracking: true,
      ),
      'allergy' => make(
        kind: HabitKind.quantitative,
        unit: '/10',
        target: 0,
        tracking: true,
      ),
      'rhythm' => make(
        kind: HabitKind.quantitative,
        unit: '✓',
        target: 1,
        tracking: true,
      ),
      // Limits: stay under what you set.
      'caffeine' => make(
        kind: HabitKind.quantitative,
        unit: 'mg',
        target: caffeineLimit,
        increment: 80,
        atMost: true,
      ),
      'alcohol' => make(
        kind: HabitKind.quantitative,
        unit: l.drink_unit,
        target: alcoholLimit,
        atMost: true,
      ),
      'work' => make(
        kind: HabitKind.quantitative,
        quant: QuantKind.time,
        interval: HabitInterval.weekdays,
        weekdays: const [1, 2, 3, 4, 5],
        target: 480,
        unit: l.unit_min_short,
        increment: 30,
      ),
      'recovery' => make(
        kind: HabitKind.quantitative,
        target: 0,
        tracking: true,
      ),
      'mood' => make(
        kind: HabitKind.quantitative,
        quant: QuantKind.scale,
        target: 0,
      ),
      'tasks' => make(
        kind: HabitKind.quantitative,
        target: 3,
        unit: l.tasks_unit,
        increment: 1,
      ),
      'checkin' => () async {
        final category = await context.read<CategoriesController>().create(
          name: l.checkin_category,
          color: Color(color),
          icon: 'brain',
        );
        final blank = Habit(
          id: '',
          name: name,
          color: Color(color),
          order: 0,
          createdAt: DateTime.now(),
        );
        await make(
          kind: HabitKind.quantitative,
          target: 1,
          anyAmount: true,
          category: category.name,
          reminders: checkinReminders(
            blank,
            on: true,
            wakeMinute: profile.wakeMinute,
            main: l.checkin_remind_main,
            fallback: l.checkin_remind_fallback,
          ),
        );
      }(),
      'tidy' => make(
        startMinute: 20 * 60,
      ),
      _ => make(),
    };
  }
}
