import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/blood_pressure.dart';
import 'package:its_mai_life/features/trackers/data/drinks.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/recovery.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart';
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

  Measurement m(String id, DateTime at, double v, [String tag = '']) =>
      Measurement(id: id, at: at, value: v, tag: tag);

  test('daily means, rolling mean and weekly change', () {
    final d = DateTime(2026, 12, 1);
    final list = [
      m('a', d.add(const Duration(hours: 7)), 80),
      m('b', d.add(const Duration(hours: 19)), 82),
      m('c', d.addDays(2).add(const Duration(hours: 7)), 79),
    ];
    expect(dailyMeans(list, d, 3), [81, null, 79]);
    expect(rollingMean([1, null, 3, 5], 2), [1, null, 3, 4]);

    final now = DateTime.now();
    final falling = [
      for (var i = 21; i >= 0; i--) m('w$i', now.subtract(Duration(days: i)), 80 - (21 - i) / 7 * 0.5),
    ];
    expect(weeklyChange(falling), closeTo(-0.5, 1e-6));
    expect(weeklyChange(falling.sublist(falling.length - 3)), isNull, reason: 'under a week');
    expect(weeklyChange(falling.take(2).toList()), isNull);
  });

  test('drinks add up per day', () {
    final d = DateTime(2026, 12, 1);
    final r = drinksOn([
      m('1', d.add(const Duration(hours: 8)), 80, 'coffee'),
      m('2', d.add(const Duration(hours: 15)), 60, 'espresso'),
      m('3', d.add(const Duration(hours: 20)), 1.2, 'wine'),
      m('4', d.add(const Duration(hours: 21)), 1, 'unknown'),
      m('5', d.addDays(1).add(const Duration(hours: 8)), 80, 'coffee'),
    ], d);
    expect(r.caffeine, 140);
    expect(r.alcohol, 1.2);
    expect(r.lastCaffeine, d.add(const Duration(hours: 15)));
  });

  test('glucose meal relations and ranges', () {
    expect(GlucoseContext.fromHealth(2), GlucoseContext.fasting);
    expect(GlucoseContext.fromHealth(4), GlucoseContext.afterMeal);
    expect(GlucoseContext.fromHealth(0), GlucoseContext.general);
    expect(GlucoseContext.byName('nope'), GlucoseContext.general);
    expect(GlucoseContext.fasting.range, (3.9, 5.5));
    expect(GlucoseContext.afterMeal.range.$2, 7.8);
  });

  test('night vitals only count readings inside the night', () {
    final s = DateTime(2026, 12, 1, 23);
    final e = DateTime(2026, 12, 2, 7);
    final v = VitalsNight.of(
      [HealthSample(s.add(const Duration(hours: 1)), 96), HealthSample(s.add(const Duration(hours: 3)), 92), HealthSample(e.add(const Duration(hours: 2)), 80)],
      [HealthSample(s.add(const Duration(hours: 2)), 15)],
      s,
      e,
    );
    expect(v.spo2, 94);
    expect(v.spo2Min, 92);
    expect(v.breathing, 15);
    expect(VitalsNight.fromMap(v.toMap()).spo2Min, 92);
    expect(VitalsNight.of(const [], const [], s, e).isEmpty, isTrue);
  });

  test('recovery against the own baseline, minus alcohol', () {
    final day = DateTime(2026, 12, 7);
    final heart = {
      for (var i = 1; i <= 10; i++) day.addDays(-i).dayKey: const HeartDay(resting: 60, hrv: 50),
      day.dayKey: const HeartDay(resting: 60, hrv: 50),
    };
    final base = Recovery.on(day, nights: {}, heart: heart, goals: goals)!;
    expect(base.score, 50, reason: 'on the baseline is the middle');
    expect(base.sleep, isNull);

    final better = Recovery.on(day,
        nights: {}, heart: {...heart, day.dayKey: const HeartDay(resting: 54, hrv: 60)}, goals: goals)!;
    expect(better.score, 100);
    expect(better.level, RecoveryLevel.high);

    final drunk = Recovery.on(day, nights: {}, heart: heart, goals: goals, drinks: [
      m('b', day.addDays(-1).add(const Duration(hours: 21)), 4, 'beer'),
    ])!;
    expect(drunk.alcohol, 4);
    expect(drunk.score, 35, reason: 'the penalty stops at 15');
    expect(drunk.level, RecoveryLevel.low);

    expect(Recovery.on(day, nights: {}, heart: {day.dayKey: const HeartDay(hrv: 50)}, goals: goals), isNull,
        reason: 'no baseline yet');
  });

  test('hard training on the days before lowers recovery', () {
    final day = DateTime(2026, 12, 7);
    final heart = {
      for (var i = 0; i <= 10; i++) day.addDays(-i).dayKey: const HeartDay(resting: 60, hrv: 50),
    };
    Recovery r(Map<String, double> t) => Recovery.on(day, nights: {}, heart: heart, goals: goals, training: t)!;
    expect(r({day.addDays(-1).dayKey: 50}).score, 50, reason: 'an easy session costs nothing');
    final hard = r({day.addDays(-1).dayKey: 170, day.addDays(-2).dayKey: 60});
    expect(hard.training, 200);
    expect(hard.score, 50 - 13);
    expect(r({day.addDays(-1).dayKey: 400}).score, 35, reason: 'the cost stops at 15');
  });

  test('factor effect needs nights with and without', () {
    final first = DateTime(2026, 11, 1);
    final nights = [
      for (var i = 1; i <= 8; i++) nightOn(first.addDays(i), wake: i.isEven ? 7 * 60 : 5 * 60),
    ];
    final known = {for (var i = 0; i < 8; i++) first.addDays(i).dayKey};
    final factor = {for (var i = 1; i < 8; i += 2) first.addDays(i).dayKey};
    final e = factorEffect(nights, goals, factor, known)!;
    expect(e.n, 8);
    expect(e.withIt, greaterThan(e.without));
    expect(factorEffect(nights.take(4).toList(), goals, factor, known), isNull);
  });

  group('stores', () {
    useEmptyStore();

    test('own drinks and own amounts', () async {
      expect(DrinkSettings.amountOf(DrinkKind.coffee), 80);
      await DrinkSettings.setAmount(DrinkKind.coffee, 120);
      expect(DrinkSettings.byTag('coffee')!.amount, 120);
      const mate = CustomDrink(id: 'm1', name: 'Club-Mate', caffeine: true, amount: 100);
      await DrinkSettings.saveCustom(mate);
      expect(DrinkSettings.onCard, contains('caf:m1'));
      expect(DrinkSettings.card().map((d) => d.tag), contains('caf:m1'));
      final d = DateTime(2026, 12, 1);
      final r = drinksOn([
        m('1', d.add(const Duration(hours: 9)), 100, 'caf:m1'),
        m('2', d.add(const Duration(hours: 20)), 2, 'alc:gone'),
      ], d);
      expect(r.caffeine, 100);
      expect(r.alcohol, 2);
      await DrinkSettings.saveCustom(mate.copyWith(caffeine: false, amount: 1));
      expect(DrinkSettings.onCard, contains('alc:m1'));
      expect(DrinkSettings.onCard, isNot(contains('caf:m1')));
      await DrinkSettings.removeCustom('m1');
      expect(DrinkSettings.custom, isEmpty);
      expect(DrinkSettings.onCard, isNot(contains('alc:m1')));
      await DrinkSettings.resetAmount(DrinkKind.coffee);
      expect(DrinkSettings.amountOf(DrinkKind.coffee), 80);
    });

    testWidgets('health readings replace only their own', (tester) async {
      final d = DateTime(2026, 12, 1, 8);
      await tester.runAsync(() async {
        await Measurements.save(MeasureType.weight, m('hand', d, 80));
        await Measurements.save(MeasureType.weight, m('hc-old', d.addDays(-10), 81));
        await Measurements.save(MeasureType.weight, m('hc-1', d.add(const Duration(hours: 1)), 79));
        await Measurements.mergeHealth(MeasureType.weight, d.addDays(-1), [HealthSample(d.add(const Duration(hours: 2)), 78)]);
      });
      final ids = Measurements.of(MeasureType.weight).map((x) => x.id).toList();
      expect(ids, ['hc-old', 'hand', 'hc-${d.add(const Duration(hours: 2)).millisecondsSinceEpoch}']);
      expect(Measurements.latest(MeasureType.weight)!.value, 78);
      await tester.runAsync(() => Measurements.remove(MeasureType.weight, 'hand'));
      expect(Measurements.of(MeasureType.weight).length, 2);
    });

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
