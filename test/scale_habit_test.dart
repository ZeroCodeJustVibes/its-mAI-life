import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/widgets/activity_calendar.dart';
import 'package:its_mai_life/features/habits/widgets/habit_heatmap.dart';
import 'package:its_mai_life/features/habits/widgets/scale_faces.dart';

import 'support/app_harness.dart';

Habit _mood({double? level}) {
  final today = AppClock.today();
  return testHabit(
    id: 'mood',
    name: 'Mood',
    kind: HabitKind.quantitative,
    perDayTarget: 0,
  ).copyWith(
    quantKind: QuantKind.scale,
    tracking: true,
    completions: {
      if (level != null) today.dayKey: Completion(date: today.dayKey, count: level),
    },
  );
}

void main() {
  useEmptyStore();
  final today = AppClock.today();

  test('a scale habit is an amount habit with its own kind', () {
    expect(_mood().isScale, isTrue);
    expect(_mood().acceptsAnyAmount, isTrue);
    expect(_mood().isTimeAmount, isFalse);
  });

  test('any face logs the day, none leaves it empty', () {
    expect(_mood().isCompletedOn(today), isFalse);
    expect(_mood(level: 1).isCompletedOn(today), isTrue);
    expect(_mood(level: 5).isCompletedOn(today), isTrue);
  });

  test('levels read as out of five', () {
    expect(_mood().amountText(4), '4/5');
  });

  test('levels stay between none and five', () {
    expect(scaleLevelOf(0), 0);
    expect(scaleLevelOf(3), 3);
    expect(scaleLevelOf(9), 5);
    expect(scaleLevelOf(-2), 0);
  });

  test('scale survives a backup round trip', () {
    final back = Habit.fromMap(_mood(level: 2).toMap());
    expect(back.isScale, isTrue);
    expect(back.completions[today.dayKey]?.count, 2);
  });

  testWidgets('the month shows the day\'s face, brighter the better', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: ActivityCalendar(habit: _mood(level: 4), onToggle: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    final face = tester.widget<ScaleFace>(find.byType(ScaleFace));
    expect(face.level, 4);
    // The day and the year take the face's color, not the habit's.
    final context = tester.element(find.byType(ActivityCalendar));
    expect(heatmapCellColor(context, _mood(level: 1), today), scaleColor(1));
    expect(heatmapCellColor(context, _mood(level: 5), today), scaleColor(5));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
