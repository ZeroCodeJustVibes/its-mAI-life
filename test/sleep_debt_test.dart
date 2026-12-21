import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/sleep_debt.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  SleepNight night(DateTime day, int asleep) {
    final end = day.add(const Duration(hours: 7));
    return SleepNight(
      day: day.dayKey,
      start: end.subtract(Duration(minutes: asleep)),
      end: end,
      asleepMinutes: asleep,
    );
  }

  test('a week of six-hour nights owes hours, a nap pays some back, and a plan clears it', () async {
    final today = AppClock.today();
    final nights = {for (var i = 0; i < 7; i++) today.addDays(-i).dayKey: night(today.addDays(-i), 360)};
    final debt = SleepDebt.on(today, 480, nights: nights)!;
    expect(debt.nights, 7);
    // 120 min short each night, halving over a week: about 12 h of it stays.
    expect(debt.minutes, greaterThan(600));
    expect(debt.extra, 90);
    expect(debt.tonight, 570);
    expect(debt.nightsToClear, inInclusiveRange(5, 20));

    await StrapSeriesStore.add({
      today.dayKey: StrapSeries(
        naps: [Nap(today.add(const Duration(hours: 14)), today.add(const Duration(hours: 15)), const [])],
      ),
    });
    expect(SleepDebt.on(today, 480, nights: nights)!.minutes, lessThan(debt.minutes));
  });

  test('fewer than seven nights is too few, and a rested fortnight owes nothing', () {
    final today = AppClock.today();
    expect(SleepDebt.on(today, 480, nights: {today.dayKey: night(today, 300)}), isNull);
    final rested = {for (var i = 0; i < 14; i++) today.addDays(-i).dayKey: night(today.addDays(-i), 500)};
    final d = SleepDebt.on(today, 480, nights: rested)!;
    expect(d.minutes, 0);
    expect(d.extra, 0);
    expect(d.nightsToClear, 0);
  });
}
