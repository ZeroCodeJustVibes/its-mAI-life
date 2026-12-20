import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';
import 'package:its_mai_life/services/backup_archive.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('addresses and keys are read in the usual spellings', () {
    expect(Helio.normalizeAddress('aa:bb:cc:dd:ee:ff'), 'AA:BB:CC:DD:EE:FF');
    expect(Helio.normalizeAddress('AABBCCDDEEFF'), 'AA:BB:CC:DD:EE:FF');
    expect(Helio.normalizeAddress('AA:BB:CC'), isNull);
    expect(Helio.normalizeKey('0x0123456789ABCDEF0123456789abcdef'), '0123456789abcdef0123456789abcdef');
    expect(Helio.normalizeKey('01 23 45 67 89 ab cd ef 01 23 45 67 89 ab cd ef'), '0123456789abcdef0123456789abcdef');
    expect(Helio.normalizeKey('0123'), isNull);
    expect(Helio.normalizeKey('zz23456789abcdef0123456789abcdef'), isNull);
  });

  test('the key stays out of backups', () async {
    await Helio.pair('AA:BB:CC:DD:EE:FF', '0123456789abcdef0123456789abcdef');
    expect(Helio.paired, isTrue);
    expect(backupSettingKeys, isNot(contains(Helio.storeKey)));
    await Helio.forget();
    expect(Helio.paired, isFalse);
  });

  test("Zepp's sport types map to the app's sports", () {
    expect(HelioSync.sportOf(1), Sport.running);
    expect(HelioSync.sportOf(2), Sport.running);
    expect(HelioSync.sportOf(4), Sport.cycling);
    expect(HelioSync.sportOf(52), Sport.strength);
    expect(HelioSync.sportOf(999), Sport.other);
  });

  test("a strap's history lands in the day streams", () async {
    final day = AppClock.today().addDays(-1);
    int sec(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
    int ms(DateTime t) => t.millisecondsSinceEpoch;
    final nine = day.add(const Duration(hours: 9));
    final bed = day.subtract(const Duration(hours: 1)); // 23:00 the evening before
    final wake = day.add(const Duration(hours: 7));
    final data = <String, Object?>{
      'minutes': [
        for (var i = 0; i < 10; i++) [sec(nine.add(Duration(minutes: i))), 100, 60 + i, 1, 20],
      ],
      'hrMinutes': [
        [sec(nine) ~/ 60, 70, 65, 75],
      ],
      'sleep': [
        {
          'main': true,
          'start': ms(bed),
          'end': ms(wake),
          'score': 81,
          'stages': [
            [ms(bed), ms(bed.add(const Duration(hours: 3))), 4],
            [ms(bed.add(const Duration(hours: 3))), ms(bed.add(const Duration(hours: 5))), 5],
            [ms(bed.add(const Duration(hours: 5))), ms(wake), 6],
          ],
          'naps': <Object>[],
        },
      ],
      'spo2': [
        [sec(bed.add(const Duration(hours: 2))), 96, 2],
        [sec(bed.add(const Duration(hours: 4))), 94, 2],
      ],
      'breath': [
        [sec(bed.add(const Duration(hours: 2))), 14],
      ],
      'hrv': [
        [sec(bed.add(const Duration(hours: 4))), 48.0],
      ],
      'resting': [
        [sec(day.add(const Duration(hours: 8))), 52],
      ],
      'stress': [
        [sec(nine), 30, 1],
        [sec(nine.add(const Duration(hours: 1))), 50, 1],
      ],
      'pai': [
        [sec(day.add(const Duration(hours: 12))), 12.5, 80.0, 52, 190],
      ],
      'temp': [
        [sec(bed.add(const Duration(hours: 2))), 34.0],
        [sec(bed.add(const Duration(hours: 3))), 35.0],
      ],
      'effects': [
        {'t': sec(nine), 'vo2max': 47.0},
      ],
      'readiness': [
        {'day': sec(day), 'score': 72, 'hrv': 70, 'resting': 75},
      ],
      'workouts': <Object>[],
      'battery': 64,
      'failed': 0,
    };
    await LocalStore.writeHabit(
      testHabit(id: 'heart', name: 'Heart', kind: HabitKind.quantitative).copyWith(special: 'heart'),
    );
    await LocalStore.writeHabit(
      testHabit(id: 'sleep', name: 'Sleep', kind: HabitKind.quantitative).copyWith(special: 'sleep'),
    );
    final habits = HabitsController();
    final r = await HelioSync.store(data, habits: habits);
    expect(r.minutes, 10);
    expect(r.nights, 1);
    expect(r.battery, 64);

    await HrMinutes.load(day);
    final own = HrMinutes.own(day);
    expect(own.length, 10);
    // The per-second readings win over the minute sample.
    expect(own.first.avg, 70);
    expect(own.first.low, 65);
    expect(stepDays.on(day), 1000);
    // A later sync brings the next minutes and one already read again: the
    // day adds up, the repeated minute counts once.
    await HelioSync.store({
      'minutes': [
        for (var i = 9; i < 14; i++) [sec(nine.add(Duration(minutes: i))), 100, 70, 1, 20],
      ],
      'extended': [
        [sec(nine), 0, 5, 8000, 0],
        [sec(nine.add(const Duration(minutes: 1))), 0, 6, 9000, 1],
        [sec(nine.add(const Duration(minutes: 1))), 0, 6, 9000, 1],
      ],
    });
    expect(stepDays.on(day), 1400);
    final act = StrapActivity.on(day.dayKey)!;
    expect(act.steps, 1400);
    expect(act.kcal, 11);
    expect(act.meters, 170);
    expect(activityOn(day)!.kcal, 11);

    final night = SleepNights.on(day)!;
    expect(night.start, bed);
    expect(night.end, wake);
    final vitals = vitalsNights.on(day)!;
    expect(vitals.spo2, 95);
    expect(vitals.spo2Min, 94);
    expect(vitals.breathing, 14);

    final heart = HeartDays.on(day)!;
    expect(heart.hrv, 48);
    expect(heart.resting, 52);

    final strap = strapDays.on(day)!;
    expect(strap.stress, 40);
    expect(strap.stressMax, 50);
    expect(strap.pai, 12.5);
    expect(strap.paiTotal, 80);
    // A later sync with only the last hours keeps the whole day's stress.
    await HelioSync.store({
      'stress': [
        [sec(nine.add(const Duration(hours: 2))), 70, 1],
      ],
    });
    expect(strapDays.on(day)!.stress, 50);
    expect(strapDays.on(day)!.stressMax, 70);
    expect(strapDays.on(day)!.pai, 12.5);
    expect(strap.readiness, 72);
    expect(strap.sleepScore, 81);
    expect(strap.skin, 34.5);

    expect(Measurements.latest(MeasureType.vo2max)!.value, 47);

    // The heart and sleep trackers get the strap's resting rate and night.
    expect(habits.byId('heart')!.amountOn(day), 52);
    expect(habits.byId('sleep')!.amountOn(day), 8 * 60);
  });

  testWidgets('pulls the service made while the app was closed are stored, then dropped', (tester) async {
    final night = AppClock.today().add(const Duration(hours: 2));
    final sec = night.millisecondsSinceEpoch ~/ 1000;
    // As the native queue keeps it: JSON, whole numbers without a fraction.
    final json = jsonEncode({
      'stress': [
        [sec, 30, 1],
      ],
      'hrv': [
        [sec, 52],
      ],
      'breath': [
        [sec, 15],
      ],
    });
    final dropped = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('itsmai/helio'), (call) async {
      switch (call.method) {
        case 'queued':
          return [
            {'name': '1.json', 'json': json},
          ];
        case 'dropQueued':
          dropped.addAll(((call.arguments as Map)['names'] as List).cast<String>());
          return true;
        case 'sync':
          throw PlatformException(code: 'helio', message: 'out of reach');
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('itsmai/helio'), null),
    );
    await tester.runAsync(() async {
      await Helio.pair('AA:BB:CC:DD:EE:FF', '0123456789abcdef0123456789abcdef');
      await expectLater(HelioSync.sync(), throwsA(isA<PlatformException>()));
    });
    expect(dropped, ['1.json']);
    expect(StrapSeriesStore.on(AppClock.today())!.hrv.single.value, 52);
    expect(StrapSeriesStore.on(AppClock.today())!.stress.single.value, 30);
  });
}
