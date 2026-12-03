// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('a history sync moves the habit start back, never forward', (
    tester,
  ) async {
    await seedHabits(tester, [
      testHabit(id: 's', name: 'Sleep', kind: HabitKind.quantitative, daysOld: 3),
    ]);
    await pumpScreen(tester, const HomePage());
    final habits = Provider.of<HabitsController>(
      tester.element(find.byType(HomePage)),
      listen: false,
    );
    final today = AppClock.today();
    await tester.runAsync(() async {
      await habits.extendStart('s', today.addDays(-30));
      await habits.extendStart('s', today.addDays(-10));
    });
    expect(habits.byId('s')!.createdAt.atMidnight, today.addDays(-30));
    expect(habits.byId('s')!.startedAt, today.addDays(-30));
  });
}
