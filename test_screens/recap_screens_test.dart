import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/statistics/data/monthly_recap.dart';
import 'package:its_mai_life/features/statistics/pages/statistics_page.dart';
import 'package:its_mai_life/features/statistics/widgets/monthly_recaps.dart';

import '../test/support/app_harness.dart';
import 'screens_support.dart';

List<DateTime> pattern(int days, bool Function(int) keep) => [
      for (final (i, d) in lastDays(days).indexed)
        if (keep(i)) d,
    ];

List<Habit> history() {
  final today = AppClock.today();
  return [
    testHabit(
      id: 'r',
      name: 'Read',
      daysOld: 120,
      category: 'Mind',
      color: const Color(0xFF7C5CFF),
      done: pattern(110, (i) => i % 7 != 3 && i % 11 != 5),
    ).copyWith(icon: 'bookOpen'),
    testHabit(
      id: 'm',
      name: 'Meditate',
      daysOld: 120,
      order: 1,
      color: const Color(0xFF34C759),
      done: pattern(110, (i) => i % 3 != 0),
    ).copyWith(icon: 'leaf'),
    testHabit(
      id: 'w',
      name: 'Water',
      kind: HabitKind.quantitative,
      perDayTarget: 8,
      unitLabel: 'glasses',
      daysOld: 120,
      order: 2,
      color: const Color(0xFF3FA9F5),
    ).copyWith(icon: 'droplet', completions: {
      for (final (i, d) in lastDays(110).indexed)
        d.dayKey: Completion(
          date: d.dayKey,
          count: i == 0 ? 3 : (i % 4 == 0 ? 5 : 8),
        ),
    }),
    testHabit(
      id: 'g',
      name: 'Gym',
      daysOld: 120,
      order: 3,
      color: const Color(0xFFFF9500),
      done: pattern(110, (i) => i % 7 == 1 || i % 7 == 4 || i % 7 == 6),
    ).copyWith(icon: 'dumbbell'),
    testHabit(
      id: 'c',
      name: 'Morning check-in',
      kind: HabitKind.quantitative,
      perDayTarget: 1,
      order: 4,
    ).copyWith(special: 'checkin', anyAmount: true),
    testHabit(
      id: 's',
      name: 'Sleep',
      kind: HabitKind.quantitative,
      perDayTarget: 480,
      order: 5,
      color: const Color(0xFF5E5CE6),
    ).copyWith(special: 'sleep', completions: {
      today.dayKey: Completion(date: today.dayKey, count: 452),
    }),
  ];
}

void main() {
  useEmptyStore();
  setUpAll(loadAppFonts);

  testWidgets('stats with recaps', (tester) async {
    await seedHabits(tester, history());
    await pumpScreen(tester, const StatisticsPage());
    await tester.pump(const Duration(seconds: 2));
    await shoot(tester, 'stats_recaps');
  });

  testWidgets('home with smart views open', (tester) async {
    await seedHabits(tester, history());
    await pumpScreen(tester, const HomePage());
    await tester.pump(const Duration(seconds: 2));
    await shoot(tester, 'home_smart_row');
    await openSmartViews(tester);
    await tester.pump(const Duration(seconds: 1));
    await shoot(tester, 'home_smart_open');
    await tester.pump(const Duration(seconds: 3));
  });

  for (final (slide, name) in [(0, 'intro'), (1, 'habit'), (3, 'habit_amount'), (99, 'outro')]) {
    testWidgets('story $name', (tester) async {
      final habits = history();
      final recaps = MonthlyRecap.recent(habits);
      final recap = recaps[1];
      final Widget child = slide == 0
          ? RecapIntroSlide(recap: recap)
          : slide == 99
          ? RecapOutroSlide(recap: recap)
          : RecapHabitSlide(
              recap: recap,
              item: recap.habits.firstWhere(
                (h) => slide == 3 ? h.habit.id == 'w' : true,
              ),
            );
      await pumpScreen(tester, Scaffold(backgroundColor: Colors.black, body: child));
      await shoot(tester, 'story_$name');
    });
  }
}
