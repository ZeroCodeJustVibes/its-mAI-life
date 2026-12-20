import 'package:its_mai_life/services/health_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/pages/strap_day_page.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  final day = AppClock.today().addDays(-1);
  int sec(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
  int ms(DateTime t) => t.millisecondsSinceEpoch;
  final nine = day.add(const Duration(hours: 9));
  final bed = day.subtract(const Duration(hours: 1));
  final wake = day.add(const Duration(hours: 7));
  final napStart = day.add(const Duration(hours: 14));
  final napEnd = napStart.add(const Duration(minutes: 40));

  Map<String, Object?> data() => {
    'sleep': [
      {
        'main': true,
        'start': ms(bed),
        'end': ms(wake),
        'stages': [
          [ms(bed), ms(wake), 4],
        ],
        'naps': [
          [ms(napStart), ms(napEnd)],
        ],
        'napStages': [
          [ms(napStart), ms(napStart.add(const Duration(minutes: 30))), 4],
          [ms(napStart.add(const Duration(minutes: 30))), ms(napEnd), 5],
        ],
      },
    ],
    'stress': [
      [sec(nine), 30, 1],
      [sec(nine.add(const Duration(minutes: 1))), 45, 1],
    ],
    'spo2': [
      [sec(day.add(const Duration(hours: 3))), 95, 2],
      [sec(nine), 98, 0],
    ],
    'hrv': [
      [sec(day.add(const Duration(hours: 3))), -40.0],
    ],
    'temp': [
      [sec(day.add(const Duration(hours: 2))), 34.56],
    ],
    'breath': [
      [sec(day.add(const Duration(hours: 2))), 15],
    ],
    'osa': [
      [sec(day.add(const Duration(hours: 6))), 12, 8 * 3600, 90],
    ],
    'extended': [
      // Per minute: calories, distance in cm, floors.
      [sec(nine), 0, 160, 26000, 3],
      [sec(nine.add(const Duration(minutes: 1))), 0, 160, 26000, 4],
    ],
  };

  test('the strap readings are kept as they came, naps apart from the night', () async {
    await HelioSync.store(data());
    final s = StrapSeriesStore.on(day)!;
    expect(s.stress.map((p) => p.value), [30, 45]);
    expect(s.stress.first.minute, 9 * 60);
    expect(s.oxygen.map((p) => p.kind), [2, 0]);
    expect(s.hrv.single.value, 40);
    expect(s.skin.single.value, closeTo(34.56, 0.001));
    expect(s.breath.single.value, 15);
    expect(s.naps.single.start, napStart);
    expect(s.naps.single.stages.length, 2);
    expect(s.disturbances!.events, 12);
    expect(s.disturbances!.perHour, 1.5);
    expect(s.disturbances!.score, 90);

    // The night counts only the night itself.
    expect(SleepNights.on(day)!.asleepMinutes, 8 * 60);

    final a = activityOn(day)!;
    expect(a.kcal, 320);
    expect(a.meters, 520);
    expect(a.floors, 7);

    // A second sync adds without doubling.
    await HelioSync.store(data());
    expect(activityOn(day)!.kcal, 320);
    final again = StrapSeriesStore.on(day)!;
    expect(again.stress.length, 2);
    expect(again.naps.length, 1);
  });

  testWidgets('the day page draws what the strap measured', (tester) async {
    await tester.runAsync(() => HelioSync.store(data()));
    await pumpScreen(tester, StrapDayPage(day: day));
    await tester.runAsync(() => HrMinutes.load(day));
    await tester.pumpAndSettle();
    expect(find.text('Day in detail'), findsOneWidget);
    expect(find.textContaining('30 – 45'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Naps'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Naps'), findsOneWidget);
    expect(find.text('1 nap, 0:40 h'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Floors'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('0.5 km'), findsOneWidget);
  });

  test("a day that lost the strap's HRV gets it back from its readings", () async {
    final d = AppClock.today().addDays(-2);
    await StrapSeriesStore.add({
      d.dayKey: const StrapSeries(hrv: [(minute: 120, value: 40), (minute: 240, value: 50)]),
    });
    await HeartDays.save({d.dayKey: const HeartDay(min: 48, avg: 62, max: 140)});
    expect(await restoreStrapHrv(), 1);
    expect(HeartDays.on(d)!.hrv, 45);
    expect(HeartDays.on(d)!.max, 140);
    // Kept as it is once it has one.
    expect(await restoreStrapHrv(), 0);
    // A later write without HRV keeps the stored one.
    expect(const HeartDay(min: 47).fill(HeartDays.on(d)).hrv, 45);
  });
}
