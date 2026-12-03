// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/today/day_cards.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('a ticked-off start card stays away after a restart', (
    tester,
  ) async {
    final settings = {
      DayCardsController.storeKey: {'start': true, 'end': false},
      'lifeProfile': {'wakeMinute': 0},
    };
    await seedHabits(tester, [testHabit(id: 'h', name: 'Read')]);
    await pumpScreen(tester, const HomePage(), settings: settings);
    expect(find.text('Good morning'), findsOneWidget);
    await tester.tap(find.text('Start my day'));
    await tester.pumpAndSettle();
    expect(find.text('Good morning'), findsNothing);
    await tester.pump(const Duration(minutes: 2));
    expect(find.text('Good morning'), findsNothing);

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    final cards = DayCardsController();
    final shown = cards.showStart(DateTime.now(), 0);
    cards.dispose();
    expect(shown, isFalse);
  });
}
