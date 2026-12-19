import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/widgets/scale_faces.dart';
import 'package:its_mai_life/features/statistics/widgets/year_heatmap.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets("the year shows each day in its face's color", (tester) async {
    final today = AppClock.today();
    final d1 = today.addDays(-1);
    final d2 = today.addDays(-2);
    final mood = testHabit(id: 'mood', name: 'Mood', kind: HabitKind.quantitative, perDayTarget: 0).copyWith(
      quantKind: QuantKind.scale,
      tracking: true,
      completions: {
        d1.dayKey: Completion(date: d1.dayKey, count: 1),
        d2.dayKey: Completion(date: d2.dayKey, count: 5),
      },
    );
    for (final express in [false, true]) {
      await pumpScreen(
        tester,
        Scaffold(
          body: YearHeatmap(year: today.year, color: Colors.green, habit: mood, express: express),
        ),
      );
      await tester.pumpAndSettle();
      Iterable<Color?> fills() =>
          tester.widgetList<Container>(find.byType(Container)).map((c) => (c.decoration as BoxDecoration?)?.color);
      expect(fills(), contains(scaleColor(1)));
      expect(fills(), contains(scaleColor(5)));
      await tester.pumpWidget(const SizedBox());
    }
    await tester.pump(const Duration(seconds: 1));
  });
}
