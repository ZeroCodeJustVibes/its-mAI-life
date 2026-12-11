import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/widgets/sleep_card.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/data/sleep_rating.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart';
import 'package:its_mai_life/services/health_connect.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('the sleep card previews last night and rates it with a face', (tester) async {
    final today = AppClock.today();
    final start = today.subtract(const Duration(minutes: 60));
    await seedHabits(tester, [testHabit(id: 's', name: 'Sleep').copyWith(special: 'sleep', tracking: true)]);
    await tester.runAsync(
      () => SleepNights.save([
        SleepNight(
          day: today.dayKey,
          start: start,
          end: today.add(const Duration(hours: 7)),
          asleepMinutes: 460,
          deepMinutes: 90,
          lightMinutes: 270,
          remMinutes: 100,
          stages: const [
            (from: 0, to: 90, type: SleepStage.deep),
            (from: 90, to: 360, type: SleepStage.light),
            (from: 360, to: 460, type: SleepStage.rem),
          ],
        ),
      ]),
    );
    final habit = testHabit(id: 's', name: 'Sleep').copyWith(special: 'sleep', tracking: true);
    await pumpScreen(tester, Scaffold(body: ListView(children: [SleepCard(habit: habit)])));
    await settle(tester);

    expect(find.text('Read from Health Connect'), findsNothing);
    expect(find.textContaining('Deep'), findsOneWidget);
    expect(find.textContaining('REM'), findsOneWidget);
    expect(find.text('Log sleep'), findsOneWidget);

    await tester.tap(find.text('Rate sleep'));
    await tester.pumpAndSettle();
    expect(find.text('How did you sleep?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sleep-face-4')));
    await settle(tester);

    expect(sleepRatings.on(today), 4);
    expect(find.text('Good'), findsOneWidget);
    expect(find.text('Your rating'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await pumpScreen(tester, const SleepTrackerPage(habitId: 's'));
    await settle(tester);
    expect(find.textContaining('Your average rating'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
