// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/pages/heart_tracker_page.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart';
import 'package:its_mai_life/features/trackers/widgets/log_trackers.dart';
import 'package:its_mai_life/features/trackers/widgets/measure_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/recovery_card.dart';

import '../test/support/app_harness.dart';
import 'screens_support.dart';
import 'tracker_screens_test.dart' show backed, seedTrackers;

Future<void> seedMore(WidgetTester tester) async {
  await seedTrackers(tester);
  final today = AppClock.today();
  DateTime at(int daysAgo, int h, [int m = 0]) =>
      today.addDays(-daysAgo).add(Duration(hours: h, minutes: m));
  Map<String, Object> r(String id, DateTime t, double v, [String tag = '', String note = '']) =>
      Measurement(id: id, at: t, value: v, tag: tag, note: note).toMap();
  await tester.runAsync(() async {
    await LocalStore.writeSetting(MeasureType.weight.key, [
      for (var i = 89; i >= 0; i--)
        if (i % 2 == 0 || i < 10)
          r('w$i', at(i, 7, 10), 82.4 - (89 - i) * 0.03 + ((i * 7) % 5 - 2) * 0.18),
    ]);
    await LocalStore.writeSetting(MeasureType.bodyFat.key, [
      for (var i = 84; i >= 0; i -= 7) r('f$i', at(i, 7, 11), 21.5 - (84 - i) * 0.02),
    ]);
    await LocalStore.writeSetting('weightGoal', 78.0);
    await LocalStore.writeSetting(MeasureType.glucose.key, [
      for (var i = 20; i >= 0; i--) ...[
        r('gf$i', at(i, 7), 4.9 + (i % 4) * 0.2, 'fasting'),
        if (i % 2 == 0) r('ga$i', at(i, 13, 30), 6.4 + (i % 5) * 0.5, 'afterMeal'),
      ],
    ]);
    await LocalStore.writeSetting(MeasureType.temperature.key, [
      for (var i = 6; i >= 0; i--) r('t$i', at(i, 8), [36.6, 36.8, 37.9, 38.3, 37.4, 36.9, 36.7][6 - i]),
    ]);
    await LocalStore.writeSetting(MeasureType.vo2max.key, [
      for (var i = 58; i >= 0; i -= 4) r('v$i', at(i, 12), 44.0 + (58 - i) * 0.04),
    ]);
    await LocalStore.writeSetting(MeasureType.symptom.key, [
      r('s1', at(0, 9), 6, 'Headache', 'after screen work'),
      r('s2', at(2, 18), 4, 'Headache'),
      r('s3', at(3, 8), 3, 'Back pain'),
      r('s4', at(6, 20), 7, 'Headache'),
      r('s5', at(9, 10), 2, 'Back pain'),
      r('s6', at(12, 15), 5, 'Stomach'),
    ]);
    await LocalStore.writeSetting(MeasureType.drink.key, [
      for (var i = 29; i >= 0; i--) ...[
        r('c$i', at(i, 8), 80, 'coffee'),
        if (i % 2 == 0) r('e$i', at(i, 11), 60, 'espresso'),
        if (i % 3 == 0) r('l$i', at(i, 16, 30), 80, 'coffee'),
        if (i % 5 == 1) r('b$i', at(i, 20), 1, 'beer'),
      ],
    ]);
    await LocalStore.writeSetting('lifeVitalsNights', {
      for (var i = 0; i < 30; i++)
        today.addDays(-i).dayKey: {
          'spo2': 95.5 + (i % 4) * 0.4,
          'spo2Min': 90.5 + (i % 5) * 0.6,
          'br': 14.2 + (i % 3) * 0.5,
        },
    });
    await LocalStore.writeSetting('lifeActivityDays', {
      today.dayKey: {'kcal': 412, 'm': 6840, 'floors': 9},
    });
  });
  Map<String, Completion> days(Iterable<int> ago, double v) => {
        for (final i in ago)
          today.addDays(-i).dayKey: Completion(date: today.addDays(-i).dayKey, count: v),
      };
  await seedHabits(tester, [
    testHabit(id: 'we', name: 'Weight', kind: HabitKind.quantitative, perDayTarget: 0, unitLabel: 'kg', color: const Color(0xFF0A84FF))
        .copyWith(special: 'weight', tracking: true),
    testHabit(id: 'gl', name: 'Blood glucose', kind: HabitKind.quantitative, perDayTarget: 0, color: const Color(0xFFE91E63))
        .copyWith(special: 'glucose', tracking: true),
    testHabit(id: 'te', name: 'Temperature', kind: HabitKind.quantitative, perDayTarget: 0, color: const Color(0xFFFF7043))
        .copyWith(special: 'temp', tracking: true),
    testHabit(id: 'sy', name: 'Symptoms', kind: HabitKind.quantitative, perDayTarget: 0, color: const Color(0xFFFF9500))
        .copyWith(special: 'symptoms', tracking: true),
    testHabit(id: 'dr', name: 'Caffeine', kind: HabitKind.quantitative, perDayTarget: 400, color: const Color(0xFF8D6E63))
        .copyWith(special: 'caffeine', atMost: true),
    testHabit(id: 'al', name: 'Alcohol', kind: HabitKind.quantitative, perDayTarget: 1, color: const Color(0xFFBF5AF2))
        .copyWith(special: 'alcohol', atMost: true),
    testHabit(id: 'rc', name: 'Recovery', kind: HabitKind.quantitative, perDayTarget: 0, color: const Color(0xFF30D158))
        .copyWith(special: 'recovery', tracking: true),
    testHabit(id: 'st', name: 'Steps', kind: HabitKind.quantitative, perDayTarget: 8000, color: const Color(0xFF30D158))
        .copyWith(special: 'steps', completions: days(List.generate(30, (i) => i), 7300)),
    testHabit(id: 'wo', name: 'Workout', color: const Color(0xFFFF6D00))
        .copyWith(special: 'workout', completions: days([for (var i = 1; i < 30; i += 3) i], 1)),
  ]);
}

void main() {
  useEmptyStore();
  setUpAll(loadAppFonts);

  testWidgets('smart views with the new trackers', (tester) async {
    await seedMore(tester);
    await pumpScreen(tester, const HomePage());
    await tester.pump(const Duration(seconds: 2));
    await openSmartViews(tester);
    await tester.pump(const Duration(seconds: 1));
    for (var k = 1; k <= 7; k++) {
      await shoot(tester, 'tracker2_smart_$k');
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -750));
      await tester.pumpAndSettle();
    }
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('weight page', (tester) async {
    await seedMore(tester);
    await pumpScreen(tester, backed(const MeasurePage(habitId: 'we')));
    await shoot(tester, 'tracker2_weight_1');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker2_weight_2');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker2_weight_entry');
  });

  testWidgets('glucose and temperature pages', (tester) async {
    await seedMore(tester);
    await pumpScreen(tester, backed(const MeasurePage(habitId: 'gl')));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker2_glucose');
  });

  testWidgets('temperature page', (tester) async {
    await seedMore(tester);
    await pumpScreen(tester, backed(const MeasurePage(habitId: 'te')));
    await shoot(tester, 'tracker2_temp');
  });

  testWidgets('symptoms and drinks pages', (tester) async {
    await seedMore(tester);
    await pumpScreen(tester, backed(const SymptomsPage(habitId: 'sy')));
    await shoot(tester, 'tracker2_symptoms');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker2_symptom_entry');
  });

  testWidgets('caffeine and alcohol pages', (tester) async {
    await seedMore(tester);
    await pumpScreen(tester, backed(const DrinkTrackerPage(habitId: 'dr')));
    await shoot(tester, 'tracker2_caffeine');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker2_caffeine_2');
    await tester.pumpWidget(const SizedBox());
    await pumpScreen(tester, backed(const DrinkTrackerPage(habitId: 'al')));
    await shoot(tester, 'tracker2_alcohol');
  });

  testWidgets('recovery page', (tester) async {
    await seedMore(tester);
    await pumpScreen(tester, backed(const RecoveryPage(habitId: 'rc')));
    await shoot(tester, 'tracker2_recovery');
  });

  testWidgets('sleep vitals and factors, VO2 max', (tester) async {
    await seedMore(tester);
    await pumpScreen(tester, backed(const SleepTrackerPage(habitId: 'sl')));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -2600));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker2_sleep_vitals');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -1500));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker2_sleep_factors');
  });

  testWidgets('VO2 max on the heart page', (tester) async {
    await seedMore(tester);
    await pumpScreen(tester, backed(const HeartTrackerPage(habitId: 'hr')));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker2_heart_vo2');
  });
}
