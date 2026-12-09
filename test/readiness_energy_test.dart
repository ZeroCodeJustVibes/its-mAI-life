import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/energy.dart';
import 'package:its_mai_life/features/trackers/data/readiness.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/services/health_sync.dart';

void main() {
  group('readiness (unstrap)', () {
    test('deviation to points', () {
      expect(Readiness.scoreFromZ(0).round(), 80);
      expect(Readiness.scoreFromZ(1).round(), 93);
      expect(Readiness.scoreFromZ(-1).round(), 55);
      expect(Readiness.scoreFromZ(-2).round(), 27);
      expect(Readiness.deadZone(0.4), 0);
      expect(Readiness.deadZone(-1.5), -1);
    });

    test('sleep debt builds up and a long night repays it', () {
      final short = Readiness.sleepDebt(List.filled(14, 450), 480);
      expect(short, closeTo(4 * 60, 60));
      expect(Readiness.balanceScore(short), lessThan(60));
      expect(Readiness.sleepDebt([...List.filled(13, 450), 600], 480), lessThan(short - 100));
      expect(Readiness.balanceScore(30), 100);
    });

    final day = DateTime(2026, 11, 30);
    SleepNight night(DateTime d, int asleep) => SleepNight(
      day: d.dayKey,
      start: d.subtract(Duration(minutes: asleep + 30)),
      end: d,
      asleepMinutes: asleep,
    );
    Map<String, SleepNight> nights(int count) => {
      for (var i = 0; i <= count; i++) day.addDays(-i).dayKey: night(day.addDays(-i), 470),
    };
    Map<String, HeartDay> heart(int count, {required double hrv, required int resting}) => {
      for (var i = 1; i <= count; i++)
        day.addDays(-i).dayKey: HeartDay(resting: 55 + (i % 3) - 1, hrv: 50 + (i % 5) - 2.0),
      day.dayKey: HeartDay(resting: resting, hrv: hrv),
    };

    test('waits for seven valid nights', () {
      expect(Readiness.on(day, nights: nights(5), heart: heart(5, hrv: 50, resting: 55)), isNull);
      final r = Readiness.on(day, nights: nights(8), heart: heart(8, hrv: 50, resting: 55))!;
      expect(r.phase, ReadinessPhase.learning);
      expect(r.validNights, 8);
    });

    test('a usual morning scores about 80, a collapsed one is capped', () {
      final usual = Readiness.on(day, nights: nights(30), heart: heart(30, hrv: 50, resting: 55))!;
      expect(usual.phase, ReadinessPhase.calibrated);
      expect(usual.score, inInclusiveRange(75, 90));
      final bad = Readiness.on(day, nights: nights(30), heart: heart(30, hrv: 25, resting: 66))!;
      expect(bad.score, lessThan(usual.score - 20));
      expect(bad.resting, lessThan(40));
      expect(bad.capped, isTrue);
    });
  });

  group('energy (unstrap)', () {
    final start = DateTime(2026, 11, 29, 22);
    final m0 = start.millisecondsSinceEpoch ~/ 60000;

    test('7.5 h of sleep recharges from low to about 90', () {
      // A long awake stretch at rest first, so it starts low.
      final hr = {for (var m = 0; m < 3000; m++) m0 - 3000 + m: 58.0};
      for (var m = 0; m < 450; m++) {
        hr[m0 + m] = 52.0;
      }
      final e = EnergyModel.simulate(
        from: m0 - 3000,
        to: m0 + 449,
        dayStart: m0,
        hr: hr,
        rest: 58,
        maxHr: 190,
        nights: [
          (start: start, end: start.add(const Duration(minutes: 450)), stages: const [], hrvScore: 80),
        ],
      );
      expect(e.atWake, inInclusiveRange(85, 96));
      expect(e.recharged, greaterThan(30));
    });

    test('a quiet waking day drains slowly, effort drains fast, short gaps hold', () {
      final quiet = EnergyModel.simulate(
        from: m0,
        to: m0 + 599,
        dayStart: m0,
        hr: {for (var m = 0; m < 600; m++) m0 + m: 62.0},
        rest: 60,
        maxHr: 190,
        nights: const [],
      );
      // From the start value 50, 0.0005 of the charge a minute for 10 h.
      expect(quiet.now, closeTo(50 * 0.74, 2));
      final hard = EnergyModel.simulate(
        from: m0,
        to: m0 + 59,
        dayStart: m0,
        hr: {for (var m = 0; m < 60; m++) m0 + m: 60 + 0.6 * 130},
        rest: 60,
        maxHr: 190,
        nights: const [],
      );
      expect(50 - hard.now!, inInclusiveRange(20, 32));
      final gap = EnergyModel.simulate(
        from: m0,
        to: m0 + 20,
        dayStart: m0,
        hr: {m0: 60, m0 + 20: 60},
        rest: 60,
        maxHr: 190,
        nights: const [],
      );
      expect(gap.course.where((v) => v == null), isEmpty);
    });
  });
}
