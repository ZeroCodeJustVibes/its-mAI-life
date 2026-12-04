import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/widgets/info_tip.dart';
import 'package:its_mai_life/features/habits/pages/habit_form_page.dart';

import '../test/support/app_harness.dart';
import 'screens_support.dart';

void main() {
  useEmptyStore();
  setUpAll(loadAppFonts);

  testWidgets('habit form', (tester) async {
    final habit = testHabit(id: 'r', name: 'Read');
    await seedHabits(tester, [habit]);
    // The form is pushed over the app; give it the app's background.
    await pumpScreen(
      tester,
      Builder(
        builder: (context) => ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: HabitFormPage(habit: habit),
        ),
      ),
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -350),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    await shoot(tester, 'form_rows');
    await tester.tap(find.byType(InfoTip).first);
    await tester.pumpAndSettle();
    await shoot(tester, 'form_info_open');
  });
}
