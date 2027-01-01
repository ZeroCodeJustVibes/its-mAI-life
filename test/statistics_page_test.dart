import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/statistics/pages/statistics_page.dart';
import 'package:its_mai_life/features/statistics/widgets/monthly_recaps.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('with no habits it says there is nothing yet', (tester) async {
    await pumpScreen(tester, const StatisticsPage());
    expect(find.text('No data yet'), findsOneWidget);
  });

  testWidgets('the recaps stay on top, then body, trackers and own habits', (tester) async {
    final today = AppClock.today();
    await seedHabits(tester, [
      testHabit(id: 'a', name: 'Read', order: 0, done: lastDays(9)),
      testHabit(
        id: 'm',
        name: 'Meals',
        order: 1,
        kind: HabitKind.quantitative,
        perDayTarget: 0,
      ).copyWith(special: 'meals', tracking: true),
    ]);
    await tester.runAsync(() async {
      await HeartDays.save({
        for (var i = 0; i < 40; i++) today.addDays(-i).dayKey: HeartDay(resting: i < 30 ? 52 : 56, hrv: 50),
      });
      await SleepNights.save([
        for (var i = 0; i < 10; i++)
          SleepNight(
            day: today.addDays(-i).dayKey,
            start: today.addDays(-i).subtract(const Duration(hours: 1)),
            end: today.addDays(-i).add(const Duration(hours: 6)),
            asleepMinutes: 420,
          ),
      ]);
    });
    await pumpScreen(tester, const StatisticsPage());
    await tester.pumpAndSettle();
    expect(find.byType(MonthlyRecaps), findsOneWidget);
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Body'), 300, scrollable: list);
    expect(find.text('Resting heart rate'), findsOneWidget);
    // Resting heart rate 52 against 56 the 30 days before: about 7 % lower.
    expect(find.text('▼ 7 %'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('stats-tracker-m')), 300, scrollable: list);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('stats-habit-a')), 300, scrollable: list);
    expect(find.text('Your habits'), findsOneWidget);

    // A week instead of a month.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('stats-span')), -300, scrollable: list);
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    final page = tester.state<State<StatisticsPage>>(find.byType(StatisticsPage)) as dynamic;
    // Done this year: the 9 days that fall in it.
    expect(page.debugStats.total, lastDays(9).where((d) => d.year == today.year).length);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
