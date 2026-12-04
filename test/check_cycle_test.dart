// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

Finder _button(String label) => find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == label,
    );

void main() {
  useEmptyStore();

  testWidgets('the today check cycles done, failed and not set', (tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(tester, const HomePage());
    HabitsController controller() => Provider.of<HabitsController>(
          tester.element(find.byType(HomePage)),
          listen: false,
        );
    final today = AppClock.today();

    await tester.tap(_button('Mark Read as done'));
    await tester.pumpAndSettle();
    expect(controller().byId('a')!.isCompletedOn(today), isTrue);

    await tester.tap(_button('Mark Read as failed'));
    await tester.pumpAndSettle();
    var habit = controller().byId('a')!;
    expect(habit.isCompletedOn(today), isFalse);
    expect(habit.isFailedOn(today), isTrue);

    await tester.tap(_button('Clear the failed mark on Read'));
    await tester.pumpAndSettle();
    habit = controller().byId('a')!;
    expect(habit.isFailedOn(today), isFalse);
    expect(habit.completions, isEmpty);
    expect(_button('Mark Read as done'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  test('a failed day counts as missed even when unanswered days are skipped',
      () {
    final yesterday = AppClock.today().addDays(-1);
    final habit = testHabit(id: 'a', name: 'Read', daysOld: 5).copyWith(
      unanswered: Unanswered.skipped,
    );
    expect(habit.isNeutralOn(yesterday), isTrue);
    final failed = habit.copyWith(failedDays: {yesterday.dayKey});
    expect(failed.isNeutralOn(yesterday), isFalse);
    expect(Habit.fromMap(failed.toMap()).failedDays, {yesterday.dayKey});
  });
}
