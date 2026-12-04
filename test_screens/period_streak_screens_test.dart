import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';

import '../test/support/app_harness.dart';
import 'screens_support.dart';

void main() {
  useEmptyStore();
  setUpAll(loadAppFonts);

  testWidgets('calendar week and month streaks', (tester) async {
    final today = AppClock.today();
    Map<String, Completion> log(Map<int, double> m) => {
          for (final e in m.entries)
            today.addDays(-e.key).dayKey: Completion(
              date: today.addDays(-e.key).dayKey,
              count: e.value,
            ),
        };
    await seedHabits(tester, [
      testHabit(
        id: 'sweets',
        name: 'Sweets',
        kind: HabitKind.quantitative,
        daysOld: 60,
      ).copyWith(
        perDayTarget: 3,
        atMost: true,
        goalPeriod: GoalPeriod.week,
        completions: log({1: 1, 9: 2, 16: 1, 30: 6}),
      ),
      testHabit(
        id: 'smoke',
        name: 'No smoking',
        kind: HabitKind.negative,
        daysOld: 120,
        order: 1,
      ).copyWith(
        goalPeriod: GoalPeriod.month,
        allowance: 1,
        completions: log({40: 1}),
      ),
    ]);
    await pumpScreen(tester, const HomePage());
    await tester.pump(const Duration(seconds: 2));
    await shoot(tester, 'period_streaks');
    await tester.pump(const Duration(seconds: 3));
  });
}
