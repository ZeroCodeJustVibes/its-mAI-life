import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/illness_watch.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();
  final today = AppClock.today();

  Future<void> normal() async {
    await HeartDays.save({
      for (var i = 1; i <= 30; i++) today.addDays(-i).dayKey: HeartDay(resting: 54 + i % 3, hrv: 60.0 + i % 5),
    });
    await vitalsNights.save({
      for (var i = 1; i <= 30; i++) today.addDays(-i).dayKey: VitalsNight(spo2: 96, breathing: 14 + (i % 3) * 0.2),
    });
  }

  test('a normal night is clear', () async {
    await normal();
    await HeartDays.save({today.dayKey: const HeartDay(resting: 55, hrv: 62)});
    await vitalsNights.save({today.dayKey: const VitalsNight(spo2: 96, breathing: 14.2)});
    final o = IllnessWatch.on(today, alcoholBefore: 0)!;
    expect(o.level, IllnessLevel.clear);
    expect(o.readings.length, 4);
  });

  test('heart up, HRV down and faster breathing: likely', () async {
    await normal();
    await HeartDays.save({today.dayKey: const HeartDay(resting: 62, hrv: 44)});
    await vitalsNights.save({today.dayKey: const VitalsNight(spo2: 95.5, breathing: 16)});
    final o = IllnessWatch.on(today, alcoholBefore: 0)!;
    expect(o.level, IllnessLevel.likely);
    expect(
      o.flagged.map((r) => r.signal),
      containsAll([IllnessSignal.restingHr, IllnessSignal.hrv, IllnessSignal.breathing]),
    );
  });

  test('the heart alone after drinks is only something to watch', () async {
    await normal();
    await HeartDays.save({today.dayKey: const HeartDay(resting: 62, hrv: 44)});
    await vitalsNights.save({today.dayKey: const VitalsNight(spo2: 96, breathing: 14.2)});
    expect(IllnessWatch.on(today, alcoholBefore: 0)!.level, IllnessLevel.watch);
    final after = IllnessWatch.on(today, alcoholBefore: 3)!;
    expect(after.level, IllnessLevel.clear);
    expect(after.alcohol, isTrue);
  });

  test('no normal yet, no outlook', () async {
    await HeartDays.save({today.dayKey: const HeartDay(resting: 70)});
    expect(IllnessWatch.on(today.addDays(400)), isNull);
  });
}
