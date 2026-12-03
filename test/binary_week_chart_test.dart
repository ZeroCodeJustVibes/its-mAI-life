// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/widgets/binary_week_chart.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('weeks count done days against the due days', () {
    final today = AppClock.today();
    final h = testHabit(
      id: 'a',
      name: 'Read',
      done: [today, today.addDays(-7), today.addDays(-8)],
    );
    final weeks = binaryWeeks(h);
    expect(weeks, hasLength(12));
    expect(weeks.last.value, 1);
    expect(weeks.fold<int>(0, (a, b) => a + b.value), 3);
    expect(weeks.last.target, greaterThan(0));
  });

  testWidgets('a yes/no habit shows the weekly chart', (tester) async {
    await seedHabits(tester, [
      testHabit(id: 'a', name: 'Read', done: lastDays(5)),
    ]);
    await pumpScreen(tester, const HabitDetailsPage(habitId: 'a'));
    expect(find.byType(BinaryWeekChart), findsOneWidget);
  });
}
