// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('auto section: quits are occasional, plain habits daily', () {
    expect(testHabit(id: 'a', name: 'Read').todaySection, HabitSection.daily);
    expect(
      testHabit(id: 'b', name: 'Smoke', kind: HabitKind.negative).todaySection,
      HabitSection.occasional,
    );
    final pinned = testHabit(
      id: 'c',
      name: 'Smoke',
      kind: HabitKind.negative,
    ).copyWith(section: HabitSection.daily);
    expect(pinned.todaySection, HabitSection.daily);
  });

  testWidgets('Today puts daily habits first under their own headings', (
    tester,
  ) async {
    await seedHabits(tester, [
      testHabit(id: 's', name: 'Smoke', kind: HabitKind.negative, order: 0),
      testHabit(id: 'r', name: 'Read', order: 1),
    ]);
    await pumpScreen(tester, const HomePage());
    final daily = find.text('EVERY DAY');
    final occasional = find.text('WHEN IT HAPPENS');
    expect(daily, findsOneWidget);
    expect(occasional, findsOneWidget);
    double y(Finder f) => tester.getTopLeft(f).dy;
    expect(y(daily), lessThan(y(find.text('Read'))));
    expect(y(find.text('Read')), lessThan(y(occasional)));
    expect(y(occasional), lessThan(y(find.text('Smoke'))));
  });

  testWidgets('one section only shows no heading; groups add category names', (
    tester,
  ) async {
    await seedHabits(tester, [
      testHabit(id: 'a', name: 'Read', category: 'Mind'),
      testHabit(id: 'b', name: 'Run', category: 'Body', order: 1),
    ]);
    await pumpScreen(
      tester,
      const HomePage(),
      settings: {'groupByCategory': true},
    );
    expect(find.text('EVERY DAY'), findsNothing);
    expect(find.text('Mind'), findsWidgets);
    expect(find.text('Body'), findsWidgets);
  });
}
