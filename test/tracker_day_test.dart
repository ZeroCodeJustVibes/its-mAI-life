import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_day.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  Habit alcohol() => testHabit(
    id: 'al',
    name: 'Alcohol',
    kind: HabitKind.quantitative,
    perDayTarget: 2,
  ).copyWith(special: 'alcohol', tracking: true);

  testWidgets('a calendar-only drink day becomes an entry, and the day sheet deletes it again', (tester) async {
    final day = AppClock.today().addDays(-3);
    await seedHabits(tester, [alcohol()]);
    await pumpScreen(tester, const SizedBox());
    final habits = tester.element(find.byType(SizedBox).first).read<HabitsController>();
    // As the calendar did it: only the day's number.
    await tester.runAsync(() => habits.setProgress('al', day, 2));
    await tester.runAsync(() => adoptCalendarDrinks(habits));
    final h = habits.byId('al')!;
    final entries = trackerEntries(h, day);
    expect(entries.single.value, 2);
    expect(isCaffeineTag(entries.single.tag), isFalse);
    // A second run adds nothing.
    await tester.runAsync(() => adoptCalendarDrinks(habits));
    expect(trackerEntries(h, day).length, 1);

    await tester.pumpWidget(const SizedBox());
    await pumpScreen(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () => showTrackerDay(context, h, day), child: const Text('open')),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Alcohol ·'), findsOneWidget);
    expect(find.byKey(const ValueKey('day-drink-beer')), findsOneWidget);
    expect(find.byKey(const ValueKey('day-drink-coffee')), findsNothing);
    await tester.tap(find.byTooltip('Delete'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(trackerEntries(h, day), isEmpty);
    final now = tester.element(find.text('open')).read<HabitsController>();
    expect(now.byId('al')!.amountOn(day) ?? 0, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  test('entry trackers are the ones made of entries', () {
    expect(isEntryTracker(alcohol()), isTrue);
    expect(isEntryTracker(testHabit(id: 'r', name: 'Read')), isFalse);
  });
}
