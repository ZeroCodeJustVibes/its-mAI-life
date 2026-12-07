import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/blood_pressure.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

SleepNight nightOn(DateTime day, {int bed = -60, int wake = 7 * 60, int asleep = 0}) {
  final start = day.add(Duration(minutes: bed));
  final end = day.add(Duration(minutes: wake));
  return SleepNight(
    day: day.dayKey,
    start: start,
    end: end,
    asleepMinutes: asleep > 0 ? asleep : end.difference(start).inMinutes,
  );
}

void main() {
  const goals = SleepGoals(minutes: 480, bedMinute: 23 * 60, wakeMinute: 7 * 60);

  test('trackers are log only and not counted as habits', () {
    final sleep = testHabit(id: 's', name: 'Sleep').copyWith(special: 'sleep');
    final bp = testHabit(id: 'b', name: 'BP').copyWith(special: 'bp');
    final workout = testHabit(id: 'w', name: 'Workout').copyWith(special: 'workout');
    expect(sleep.isTracker && sleep.logOnly, isTrue);
    expect(bp.isTracker, isTrue);
    expect(workout.isTracker || workout.logOnly, isFalse);
  });

  test('bedtime is relative to midnight and goals check the slack', () {
    final day = DateTime(2026, 12, 7);
    final n = nightOn(day, bed: -20, wake: 7 * 60 + 25);
    expect(n.bedMinute, -20);
    expect(n.wakeMinute, 445);
    expect(goals.bedOffset(n), 40);
    expect(goals.bedOnTime(n), isFalse);
    expect(goals.wakeOnTime(n), isTrue);
    expect(goals.onTime(nightOn(day)), isTrue);
  });

  test('quality rewards a full, regular night', () {
    final day = DateTime(2026, 12, 7);
    final good = SleepQuality.of(nightOn(day), goals);
    final short = SleepQuality.of(
      nightOn(day, bed: 90, wake: 6 * 60, asleep: 200),
      goals,
    );
    expect(good.score, 100);
    expect(good.stages, isNull);
    expect(short.score, lessThan(50));
  });

  test('a night survives the round trip with its stages', () {
    final day = DateTime(2026, 12, 7);
    final n = SleepNight(
      day: day.dayKey,
      start: day.subtract(const Duration(hours: 1)),
      end: day.add(const Duration(hours: 7)),
      asleepMinutes: 450,
      deepMinutes: 90,
      remMinutes: 100,
      lightMinutes: 260,
      awakeMinutes: 30,
      stages: const [(from: 0, to: 30, type: SleepStage.light), (from: 30, to: 90, type: SleepStage.deep)],
      manual: true,
    );
    final back = SleepNight.fromMap(n.day, n.toMap())!;
    expect(back.stages, n.stages);
    expect(back.deepMinutes, 90);
    expect(back.manual, isTrue);
    expect(back.start, n.start);
  });

  test('sessions group by wake day, the longest is the night', () {
    final day = AppClock.today();
    final night = SleepSession(start: day.subtract(const Duration(hours: 1)), end: day.add(const Duration(hours: 7)));
    final nap = SleepSession(start: day.add(const Duration(hours: 14)), end: day.add(const Duration(hours: 14, minutes: 30)));
    final nights = SleepNights.fromSessions([night, nap]);
    expect(nights, hasLength(1));
    expect(nights.single.day, day.dayKey);
    expect(nights.single.inBedMinutes, 480);
    expect(nights.single.asleepMinutes, 510);
  });

  test('the on-time run stops at a late night or a gap', () {
    final today = DateTime(2026, 12, 7);
    final nights = [
      nightOn(today.addDays(-4), bed: 30),
      nightOn(today.addDays(-3)),
      nightOn(today.addDays(-2)),
      nightOn(today.addDays(-1)),
      nightOn(today),
    ];
    expect(SleepNights.onTimeRun(nights, goals), 4);
    expect(SleepNights.onTimeRun([nights[1], nights[4]], goals), 1);
  });

  test('blood pressure categories take the higher value', () {
    BpReading r(int s, int d) => BpReading(id: '', at: DateTime(2026), systolic: s, diastolic: d);
    expect(r(115, 75).category, BpCategory.optimal);
    expect(r(125, 75).category, BpCategory.normal);
    expect(r(118, 88).category, BpCategory.highNormal);
    expect(r(145, 80).category, BpCategory.grade1);
    expect(r(130, 105).category, BpCategory.grade2);
    expect(r(185, 90).category, BpCategory.grade3);
    expect(BpReading.valid(120, 80, 60), isTrue);
    expect(BpReading.valid(80, 90, null), isFalse);
    expect(BpReading.valid(120, 80, 400), isFalse);
  });

  test('blood pressure summary and round trip', () {
    final a = BpReading(id: 'a', at: DateTime(2026, 12, 1, 8), systolic: 120, diastolic: 80, pulse: 60, note: 'x');
    final b = BpReading(id: 'b', at: DateTime(2026, 12, 2, 8), systolic: 130, diastolic: 84);
    final s = BpSummary.of([a, b])!;
    expect((s.systolic, s.diastolic, s.pulse, s.count), (125, 82, 60, 2));
    final back = BpReading.fromMap(a.toMap())!;
    expect((back.systolic, back.diastolic, back.pulse, back.note, back.at), (120, 80, 60, 'x', a.at));
  });

  test('heart days keep the HRV', () {
    final d = HeartDay.fromMap(const HeartDay(min: 50, avg: 70, max: 140, hrv: 42.5).toMap());
    expect(d.hrv, 42.5);
    expect(d.hasRange, isTrue);
  });

  group('stores', () {
    useEmptyStore();

    testWidgets('readings and nights are saved', (tester) async {
      await tester.runAsync(() async {
        await BloodPressure.save(BpReading(id: 'a', at: DateTime(2026, 12, 1), systolic: 120, diastolic: 80));
        await BloodPressure.save(BpReading(id: 'b', at: DateTime(2026, 11, 30), systolic: 130, diastolic: 85));
        await SleepNights.save([nightOn(AppClock.today())]);
      });
      expect(BloodPressure.all().map((r) => r.id), ['b', 'a']);
      expect(BloodPressure.latest!.id, 'a');
      expect(SleepNights.on(AppClock.today()), isNotNull);
      await tester.runAsync(() => BloodPressure.remove('a'));
      expect(BloodPressure.all().map((r) => r.id), ['b']);
    });
  });
}
