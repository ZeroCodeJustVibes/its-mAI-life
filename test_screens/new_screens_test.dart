// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/services/life_bridge.dart';

import '../test/support/app_harness.dart';
import 'screens_support.dart';

Map<String, Completion> amounts(List<double> values) {
  final today = AppClock.today();
  return {
    for (final (i, v) in values.indexed)
      today.addDays(-(values.length - 1 - i)).dayKey: Completion(
        date: today.addDays(-(values.length - 1 - i)).dayKey,
        count: v,
      ),
  };
}

void main() {
  useEmptyStore();
  setUpAll(loadAppFonts);
  tearDown(() => LifeBridge.debugScreenAccess = null);

  testWidgets('smart cards: screen time and heart rate', (tester) async {
    LifeBridge.debugScreenAccess = true;
    final today = AppClock.today();
    await tester.runAsync(() async {
      await LocalStore.writeSetting('lifeScreenDays', {
        today.dayKey: {
          'ms': 142 * 60000,
          'unlocks': 38,
          'apps': [
            {'package': 'a', 'label': 'Instagram', 'ms': 51 * 60000},
            {'package': 'b', 'label': 'YouTube', 'ms': 37 * 60000},
            {'package': 'c', 'label': 'WhatsApp', 'ms': 22 * 60000},
          ],
        },
      });
      await LocalStore.writeSetting('lifeHeartDays', {
        for (var i = 0; i < 14; i++)
          today.addDays(-i).dayKey: {
            'min': 50 + (i * 7) % 6,
            'avg': 70 + (i * 5) % 9,
            'max': 120 + (i * 13) % 45,
            'resting': 55 + (i * 3) % 5,
          },
      });
      await LocalStore.writeSetting('weatherOn', true);
      await LocalStore.writeSetting('weatherPlace',
          {'name': 'Berlin', 'lat': 52.52, 'lon': 13.4});
      await LocalStore.writeSetting('weatherCache', {
        'temp': 4.2, 'code': 61, 'isDay': true, 'min': 1.8, 'max': 6.4,
        'rain': 70, 'at': DateTime.now().millisecondsSinceEpoch,
      });
    });
    await seedHabits(tester, [
      testHabit(
        id: 'st',
        name: 'Screen time',
        kind: HabitKind.quantitative,
        perDayTarget: 120,
        color: const Color(0xFF5AC8FA),
      ).copyWith(
        special: 'screen',
        atMost: true,
        quantKind: QuantKind.time,
        completions: amounts([95, 130, 80, 110, 150, 90, 142]),
      ),
      testHabit(
        id: 'hr',
        name: 'Resting heart rate',
        kind: HabitKind.quantitative,
        perDayTarget: 0,
        unitLabel: 'bpm',
        color: const Color(0xFFFF3B30),
      ).copyWith(
        special: 'heart',
        tracking: true,
        completions: amounts([58, 57, 56, 58, 55, 56, 57, 56, 55, 54, 56, 55, 57, 56]),
      ),
      testHabit(id: 'r', name: 'Read'),
    ]);
    await pumpScreen(tester, const HomePage());
    await tester.pump(const Duration(seconds: 2));
    await shoot(tester, 'new_home_top');
    await openSmartViews(tester);
    await tester.pump(const Duration(seconds: 1));
    await shoot(tester, 'new_smart_page');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await shoot(tester, 'new_home_cards');
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('habit actions offer delete', (tester) async {
    await seedHabits(tester, [testHabit(id: 'r', name: 'Read')]);
    await pumpScreen(tester, const HomePage());
    await tester.longPress(find.text('Read').first);
    await tester.pumpAndSettle();
    await shoot(tester, 'new_actions');
    await tester.tap(find.text('Delete for good'));
    await tester.pumpAndSettle();
    await shoot(tester, 'new_delete_dialog');
  });
}
