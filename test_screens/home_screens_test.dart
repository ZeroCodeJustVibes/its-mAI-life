import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/category.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';

import '../test/support/app_harness.dart';
import 'screens_support.dart';

List<Habit> sample() => [
      testHabit(id: 'r', name: 'Read', category: 'Mind', done: lastDays(12))
          .copyWith(),
      testHabit(
        id: 'w',
        name: 'Water',
        kind: HabitKind.quantitative,
        perDayTarget: 8,
        unitLabel: 'glasses',
        category: 'Health',
        order: 1,
        color: const Color(0xFF3FA9F5),
      ),
      testHabit(
        id: 'm',
        name: 'Meditate',
        category: 'Mind',
        order: 2,
        done: lastDays(5).skip(1).toList(),
        color: const Color(0xFF34C759),
      ),
      testHabit(
        id: 'g',
        name: 'Gym',
        order: 3,
        category: 'Health',
        interval: HabitInterval.weekly,
        perDayTarget: 1,
        color: const Color(0xFFFF9500),
      ),
      testHabit(
        id: 'c',
        name: 'Morning check-in',
        kind: HabitKind.quantitative,
        perDayTarget: 1,
        order: 4,
        category: 'cat-uuid-1',
      ).copyWith(special: 'checkin', anyAmount: true),
      testHabit(
        id: 's',
        name: 'Sleep',
        kind: HabitKind.quantitative,
        perDayTarget: 480,
        order: 5,
      ).copyWith(special: 'sleep'),
    ];

void main() {
  useEmptyStore();
  setUpAll(loadAppFonts);

  for (final (style, name) in [(0, 'classic'), (1, 'minimal'), (2, 'express')]) {
    testWidgets('home $name', (tester) async {
      await tester.runAsync(() async {
        await LocalStore.writeCategory(Category(
          id: 'cat-uuid-1',
          name: 'Cognitive baseline',
          color: const Color(0xFF7C5CFF),
          icon: 'brain',
          order: 9,
        ));
      });
      await seedHabits(tester, sample());
      await seedTodos(tester, [
        testTodo(id: 't1', text: 'Call the dentist', due: AppClock.today()),
        testTodo(id: 't2', text: 'Pay rent', due: AppClock.today()),
      ]);
      await pumpScreen(tester, const HomePage(),
          settings: {'appStyle': style});
      await tester.pump(const Duration(seconds: 1));
      await shoot(tester, 'home_$name');
      await tester.pump(const Duration(seconds: 3));
    });
  }
}
