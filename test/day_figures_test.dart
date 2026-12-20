import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/wearables/data/day_figures.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('a night belongs to the day you woke up, before and after midnight', () async {
    final d = AppClock.today().addDays(-1);
    await StrapSeriesStore.add({
      // 23:00 and 23:30 the evening before.
      d.addDays(-1).dayKey: const StrapSeries(
        hrv: [(minute: 1380, value: 40), (minute: 1410, value: 44)],
        breath: [(minute: 1380, value: 14)],
        oxygen: [(minute: 1380, value: 96, kind: 2)],
        // Daytime stress of the day before: not this night's.
        stress: [(minute: 600, value: 80)],
      ),
      // 02:00 and 05:00 of the day itself, then stress through the day.
      d.dayKey: const StrapSeries(
        hrv: [(minute: 120, value: 50), (minute: 300, value: 54)],
        breath: [(minute: 120, value: 16)],
        oxygen: [(minute: 120, value: 94, kind: 2)],
        stress: [(minute: 600, value: 20), (minute: 660, value: 40)],
      ),
    });
    expect(DayFigures.hrv(d), 47);
    expect(DayFigures.vitals(d)!.breathing, 15);
    expect(DayFigures.vitals(d)!.spo2, 95);
    expect(DayFigures.vitals(d)!.spo2Min, 94);
    expect(DayFigures.stress(d), 30);
    expect(DayFigures.hrvByDay()[d.dayKey], 47);
    expect(DayFigures.stressByDay()[d.dayKey], 30);

    // The summaries the rest of the app reads agree once stored.
    await HeartDays.save({d.dayKey: const HeartDay(resting: 50, hrv: 99)});
    await DayFigures.store([d.dayKey]);
    expect(HeartDays.on(d)!.hrv, 47);
    expect(HeartDays.on(d)!.resting, 50);
    expect(vitalsNights.on(d)!.breathing, 15);
    expect(strapDays.on(d)!.stress, 30);
    expect(strapDays.on(d)!.stressMax, 40);
  });

  test('without strap readings the kept summaries stand', () async {
    final d = AppClock.today().addDays(-3);
    await HeartDays.save({d.dayKey: const HeartDay(hrv: 61)});
    await vitalsNights.save({d.dayKey: const VitalsNight(spo2: 97, breathing: 13)});
    await strapDays.save({d.dayKey: const StrapDay(stress: 25)});
    expect(DayFigures.hrv(d), 61);
    expect(DayFigures.vitals(d)!.spo2, 97);
    expect(DayFigures.stress(d), 25);
  });
}
