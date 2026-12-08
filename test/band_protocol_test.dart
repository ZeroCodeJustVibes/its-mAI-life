import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/wearables/data/band_protocol.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/state/band_sync.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';

import 'support/app_harness.dart';

List<int> hex(String s) => [for (final b in s.split(' ')) int.parse(b, radix: 16)];

void main() {
  useEmptyStore();

  test('packets are 16 bytes with a checksum', () {
    expect(batteryPacket, hex('03 00 00 00 00 00 00 00 00 00 00 00 00 00 00 03'));
    expect(stepsPacket(0), hex('43 00 0f 00 5f 01 00 00 00 00 00 00 00 00 00 b2'));
    expect(readHeartSettingsPacket.last, 0x17);
    expect(bandValid(hex('03 40 00 00 00 00 00 00 00 00 00 00 00 00 00 43')), isTrue);
    expect(bandValid(hex('03 40 00 00 00 00 00 00 00 00 00 00 00 00 00 44')), isFalse);
  });

  test('the clock is set in UTC, as BCD', () {
    expect(
      setTimePacket(DateTime.utc(2026, 12, 8, 10, 30, 45)),
      hex('01 26 12 08 10 30 45 01 00 00 00 00 00 00 00 c7'),
    );
  });

  test('battery and heart rate settings answers', () {
    expect(parseBattery(hex('03 40 00 00 00 00 00 00 00 00 00 00 00 00 00 43'))!.percent, 64);
    final s = parseHeartSettings(hex('16 01 01 3c 00 00 00 00 00 00 00 00 00 00 00 54'))!;
    expect(s.on, isTrue);
    expect(s.minutes, 60);
    expect(heartSettingsPacket(on: true).sublist(0, 4), [0x16, 2, 1, 5]);
    expect(heartSettingsPacket(on: false)[2], 2);
  });

  test('a heart rate log is put together from its packets', () {
    final day = DateTime.utc(2026, 12, 7);
    final ts = day.millisecondsSinceEpoch ~/ 1000;
    final req = heartLogPacket(day.add(const Duration(hours: 15)));
    expect(req.sublist(1, 5), [ts & 0xFF, (ts >> 8) & 0xFF, (ts >> 16) & 0xFF, (ts >> 24) & 0xFF]);

    final reader = HeartLogReader()..add(bandPacket(0x15, [0, 4, 5]));
    expect(reader.done, isFalse);
    reader.add(bandPacket(0x15, [1, ts & 0xFF, (ts >> 8) & 0xFF, (ts >> 16) & 0xFF, (ts >> 24) & 0xFF, 60, 0, 62, 0, 0, 0, 0, 0, 0]));
    reader.add(bandPacket(0x15, [2, 70, ...List.filled(12, 0)]));
    expect(reader.done, isFalse);
    reader.add(bandPacket(0x15, [3, ...List.filled(12, 0), 80]));
    expect(reader.done, isTrue);
    final log = reader.log!;
    expect(log.start, day);
    expect(log.readings, [
      (day, 60),
      (day.add(const Duration(minutes: 10)), 62),
      (day.add(const Duration(minutes: 45)), 70),
      (day.add(const Duration(minutes: 5 * 34)), 80),
    ]);
    final none = HeartLogReader()..add(bandPacket(0x15, [0xFF]));
    expect(none.done, isTrue);
    expect(none.log, isNull);
  });

  test('steps come as quarter hours', () {
    final reader = StepsReader()
      ..add(bandPacket(0x43, [0xF0, 5, 1]))
      // The documented example record, here the first of two.
      ..add(hex('43 23 08 13 10 00 02 c8 00 30 00 1b 00 00 00 a6'));
    expect(bandValid(hex('43 23 08 13 10 00 05 c8 00 30 00 1b 00 00 00 a9')), isTrue);
    expect(reader.slots.single.start, DateTime.utc(2023, 8, 13, 4));
    expect(reader.slots.single.steps, 48);
    expect(reader.slots.single.meters, 27);
    expect(reader.slots.single.calories, 2000, reason: 'the new protocol counts in tens');
    expect(reader.done, isFalse);
    reader.add(bandPacket(0x43, [0x23, 0x08, 0x13, 17, 1, 2, 0, 0, 100, 0, 70, 0]));
    expect(reader.done, isTrue);
    expect(reader.slots.last.start, DateTime.utc(2023, 8, 13, 4, 15));
    final none = StepsReader()..add(bandPacket(0x43, [0xFF]));
    expect(none.done, isTrue);
    expect(isBandServices(['0x180D', '6E40FFF0-B5A3-F393-E0A9-E50E24DCCA9E']), isTrue);
    expect(isBandServices(['0x180D']), isFalse);
  });

  test('what a band brings is kept as own minutes and daily steps', () async {
    final day = AppClock.today().addDays(-1);
    final start = day.toUtc();
    final log = HeartLog(start, [for (var i = 0; i < 288; i++) i < 12 ? 55 + i : 0]);
    final slots = [
      StepSlot(day.add(const Duration(hours: 9)).toUtc(), 1200, 900, 0),
      StepSlot(day.add(const Duration(hours: 9, minutes: 15)).toUtc(), 800, 600, 0),
    ];
    await stepDays.save({day.dayKey: 500});
    final (readings, days) = await BandSync.store([log], slots);
    expect(readings, 12);
    expect(days, 1);
    await HrMinutes.load(day);
    expect(HrMinutes.own(day).length, 12);
    expect(HrMinutes.own(day).first.avg, 55);
    expect(stepDays.on(day), 2000);
    expect(activityDays.on(day)!.meters, 1500);
  });
}
