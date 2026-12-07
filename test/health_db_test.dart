import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/health_codec.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('rows keep their decimals and nulls in two bytes a value', () {
    const codec = RowCodec([1, 10, 1, 1, 10]);
    final bytes = codec.encode([
      [0, 58.3, 55, 61, 42.7],
      [1439, 172.0, 168, 180, null],
    ]);
    expect(bytes.length, 2 + 2 * 5 * 2);
    expect(codec.decode(bytes), [
      [0, 58.3, 55, 61, 42.7],
      [1439, 172.0, 168, 180, null],
    ]);
    // A day of minutes stays small.
    final day = codec.encode([for (var m = 0; m < 1440; m++) [m, 60.5, 58, 63, 40.1]]);
    expect(day.length, lessThan(15 * 1024));
    // A record with fewer columns reads with nulls for the rest.
    expect(const RowCodec([1, 10, 1]).decode(const RowCodec([1, 10]).encode([[5, 6.5]])), [
      [5, 6.5, null],
    ]);
    expect(codec.decode(Uint8List.fromList([9, 9])), isEmpty);
  });

  test('series keep their kinds as floats', () {
    final bytes = SeriesCodec.encode({
      'hr': [0, 120, 10, 131.5],
      'speed': [0, 3.25],
    });
    final back = SeriesCodec.decode(bytes);
    expect(back.keys, ['hr', 'speed']);
    expect(back['hr'], [0, 120, 10, 131.5]);
    expect(back['speed']![1], closeTo(3.25, 1e-6));
    // A cut-off record keeps what was whole.
    expect(SeriesCodec.decode(bytes.sublist(0, 30)).keys, ['hr']);
  });

  test('everything is kept: no day or minute is dropped with age', () async {
    final today = AppClock.today();
    final old = today.addDays(-2000);
    await HeartDays.save({old.dayKey: const HeartDay(min: 44, max: 150)});
    await vitalsNights.save({old.dayKey: const VitalsNight(spo2: 96)});
    await HrMinutes.setHealth(old, [const HrMinute(600, 61)]);
    await HeartDays.save({today.dayKey: const HeartDay(min: 50, max: 120)});
    expect(HeartDays.on(old)!.min, 44);
    expect(vitalsNights.on(old)!.spo2, 96);
    expect(HrMinutes.dayKeys(), contains(old.dayKey));
    // After a restart the minutes are read from disk.
    await coldStart();
    expect(HrMinutes.course(old), isEmpty, reason: 'not read yet');
    await HrMinutes.load(old);
    expect(HrMinutes.course(old).single.avg, 61);
    expect(HeartDays.on(old)!.max, 150);
  });

  test('what was kept in settings moves into the database', () async {
    final today = AppClock.today();
    await LocalStore.writeSetting('lifeHeartDays', {
      today.dayKey: {'min': 48, 'max': 140, 'resting': 52},
    });
    await LocalStore.writeSetting('lifeSleepNights', {
      today.dayKey: SleepNight(
        day: today.dayKey,
        start: today.subtract(const Duration(hours: 1)),
        end: today.add(const Duration(hours: 7)),
        asleepMinutes: 450,
      ).toMap(),
    });
    await LocalStore.writeSetting('lifeHrMinutes', {
      today.dayKey: {
        'own': [600, 58.5, 55, 62, 41.0, 601, 59.0, 56, 63, -1],
        'hc': [10, 70.0],
      },
    });
    await LocalStore.writeSetting('lifeWorkoutSeries', {
      'w1': {'hr': [0, 120, 30, 140.25]},
    });
    await coldStart();
    expect(LocalStore.setting<Object?>('lifeHeartDays', null), isNull);
    expect(LocalStore.setting<Object?>('lifeHrMinutes', null), isNull);
    expect(HeartDays.on(today)!.resting, 52);
    expect(SleepNights.on(today)!.asleepMinutes, 450);
    await HrMinutes.load(today);
    expect(HrMinutes.own(today).map((m) => m.avg), [58.5, 59.0]);
    expect(HrMinutes.own(today).first.hrv, 41.0);
    expect(HrMinutes.own(today).last.hrv, isNull);
    expect(HrMinutes.health(today).single.avg, 70);
    final series = await WorkoutSeriesStore.load('w1');
    expect(series!.hr, const [Pt(0, 120), Pt(30, 140.25)]);
  });

  test('a workout course is dropped with its workout only', () async {
    const s = WorkoutSeries(hr: [Pt(0, 100), Pt(5, 110)]);
    await WorkoutSeriesStore.save('a', s);
    await WorkoutSeriesStore.save('b', s);
    expect(WorkoutSeriesStore.ids(), {'a', 'b'});
    await WorkoutSeriesStore.remove('a');
    expect(WorkoutSeriesStore.ids(), {'b'});
    expect(WorkoutSeriesStore.of('b')!.hr.length, 2);
  });

  test('a backup carries the health data and brings it back', () async {
    final today = AppClock.today();
    await HeartDays.save({today.dayKey: const HeartDay(resting: 51)});
    await stepsLike(today);
    await HrMinutes.setHealth(today, [const HrMinute(5, 66)]);
    final exported = await HealthDb.export();
    final size = await HealthDb.size();
    expect(size.records, 1);
    expect(size.bytes, greaterThan(0));
    await HealthDb.wipe();
    expect(HeartDays.on(today), isNull);
    expect(HrMinutes.dayKeys(), isEmpty);
    await HealthDb.import(exported);
    expect(HeartDays.on(today)!.resting, 51);
    expect(activityDays.on(today)!.kcal, 400);
    await HrMinutes.load(today);
    expect(HrMinutes.health(today).single.avg, 66);
    // Backups from before the database still bring their days.
    await HealthDb.wipe();
    await HealthDb.importLegacy({
      'lifeHeartDays': {today.dayKey: {'resting': 49}},
    });
    expect(HeartDays.on(today)!.resting, 49);
  });
}

Future<void> stepsLike(DateTime day) =>
    activityDays.save({day.dayKey: const ActivityDay(kcal: 400)});

