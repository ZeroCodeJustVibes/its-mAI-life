import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/trackers/data/work_log.dart';
import 'package:its_mai_life/features/trackers/widgets/work_tracker.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('a session is split over the days it touches', () {
    final day = DateTime(2026, 12, 7);
    final s = WorkSession(
      id: 'a',
      start: day.add(const Duration(hours: 22)),
      end: day.add(const Duration(hours: 30)),
    );
    final now = day.add(const Duration(days: 3));
    expect(s.minutesOn(day, now), 120);
    expect(s.minutesOn(day.addDays(1), now), 360);
    expect(WorkLog.byDay([s], now), {day.dayKey: 120, day.addDays(1).dayKey: 360});
    final open = WorkSession(id: 'b', start: day.add(const Duration(hours: 9)));
    expect(open.minutesOn(day, day.add(const Duration(hours: 10))), 60);
  });

  testWidgets('the work card checks in and out and writes the day', (tester) async {
    Habit work() => testHabit(id: 'w', name: 'Work', kind: HabitKind.quantitative, perDayTarget: 480).copyWith(
      special: 'work',
    );
    await seedHabits(tester, [work()]);
    final today = AppClock.today();
    await tester.runAsync(
      () => WorkLog.save(
        WorkSession(
          id: 'x',
          start: today.add(const Duration(minutes: 1)),
          end: today.add(const Duration(minutes: 121)),
        ),
      ),
    );
    await pumpScreen(
      tester,
      Scaffold(
        body: ListView(children: [WorkCard(habit: work())]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Check in'), findsOneWidget);
    expect(find.textContaining('2h of 8h'), findsOneWidget);

    Future<void> tapToggle() async {
      await tester.tap(find.byKey(const ValueKey('work-toggle')));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
    }

    await tapToggle();
    expect(WorkLog.current, isNotNull);
    expect(find.text('Check out'), findsOneWidget);
    await tapToggle();
    expect(WorkLog.current, isNull);
    expect(find.text('Check in'), findsOneWidget);
    expect(WorkLog.all().length, 2);
    final habit = tester.element(find.byType(WorkCard)).read<HabitsController>().byId('w')!;
    expect(habit.completions[today.dayKey]?.count, greaterThanOrEqualTo(120));

    await tester.pumpWidget(const SizedBox());
    await pumpScreen(tester, const WorkTrackerPage(habitId: 'w'));
    await tester.pumpAndSettle();
    expect(find.text('Hours per day'), findsOneWidget);
    expect(find.text('Overtime'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
