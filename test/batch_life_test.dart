import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/weather/weather.dart';
import 'package:its_mai_life/services/health_sync.dart';
import 'package:its_mai_life/services/life_bridge.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();
  tearDown(() => LifeBridge.debugScreenAccess = null);

  group('weather', () {
    test('reads an Open-Meteo forecast', () {
      final now = DateTime(2026, 12, 4, 9);
      final w = WeatherToday.fromForecast({
        'current': {'temperature_2m': 4.2, 'weather_code': 61, 'is_day': 1},
        'daily': {
          'temperature_2m_min': [1.8],
          'temperature_2m_max': [6.4],
          'precipitation_probability_max': [70],
        },
      }, now)!;
      expect(w.temp, 4.2);
      expect(w.min, 1.8);
      expect(w.max, 6.4);
      expect(w.rainPct, 70);
      expect(w.isDay, isTrue);
      expect(weatherKind(w.code), WeatherKind.rain);
      final back = WeatherToday.fromMap(w.toMap())!;
      expect(back.temp, w.temp);
      expect(back.at, now);
    });

    test('a broken answer gives null', () {
      expect(WeatherToday.fromForecast({'current': {}}, DateTime(2026)), isNull);
      expect(WeatherToday.fromMap('x'), isNull);
    });

    test('maps WMO codes', () {
      expect(weatherKind(0), WeatherKind.clear);
      expect(weatherKind(2), WeatherKind.partly);
      expect(weatherKind(45), WeatherKind.fog);
      expect(weatherKind(53), WeatherKind.drizzle);
      expect(weatherKind(81), WeatherKind.rain);
      expect(weatherKind(73), WeatherKind.snow);
      expect(weatherKind(86), WeatherKind.snow);
      expect(weatherKind(96), WeatherKind.storm);
    });
  });

  testWidgets('heart days merge and drop old days', (tester) async {
    final today = AppClock.today();
    await tester.runAsync(() async {
      await HeartDays.save({
        today.addDays(-(HeartDays.keep + 10)).dayKey: const HeartDay(min: 40, avg: 60, max: 90),
        today.dayKey: const HeartDay(min: 50, avg: 70, max: 120),
      });
      await HeartDays.save({
        today.addDays(-1).dayKey: const HeartDay(min: 52, avg: 71, max: 130),
      });
    });
    final all = HeartDays.all();
    expect(all.keys, containsAll([today.dayKey, today.addDays(-1).dayKey]));
    expect(all.containsKey(today.addDays(-(HeartDays.keep + 10)).dayKey), isFalse);
    expect(HeartDays.on(today)!.max, 120);
  });

  testWidgets('screen time card asks for access first', (tester) async {
    LifeBridge.debugScreenAccess = false;
    await seedHabits(tester, [
      testHabit(id: 'st', name: 'Screen time', kind: HabitKind.quantitative)
          .copyWith(special: 'screen', atMost: true),
    ]);
    await pumpScreen(tester, const HomePage());
    await tester.pump(const Duration(seconds: 2));
    await openSmartViews(tester);
    expect(find.text('Open usage access'),
        findsWidgets);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a habit can be deleted for good', (tester) async {
    await seedHabits(tester, [
      testHabit(id: 'r', name: 'Read'),
      testHabit(id: 'w', name: 'Walk'),
    ]);
    await pumpScreen(tester, const HomePage());
    await tester.longPress(find.text('Read').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete for good'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
    }
    await tester.pumpAndSettle();
    expect(find.text('Read'), findsNothing);
    expect(find.text('Walk'), findsWidgets);
    expect(LocalStore.readHabits().containsKey('r'), isFalse);
    await tester.pump(const Duration(seconds: 4));
  });
}
