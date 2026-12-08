// its mAI life: reads a screenless band (H59 and the like): sets its
// clock, reads its battery, turns its own heart rate measurement on or off
// and takes in its heart rate log and steps of the last days.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/wearables/data/band_protocol.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';
import 'package:its_mai_life/services/health_connect.dart' show ActivityDay;

/// What a band sync brought.
typedef BandResult = ({int heartReadings, int stepDays, int? battery});

class BandSync {
  const BandSync._();

  static const _bandKey = 'lifeBandAddress';
  static const _lastKey = 'lifeBandSynced';

  static final busy = ValueNotifier(false);

  /// The paired sensor, if it is a band.
  static String? get address {
    final paired = WorkoutPrefs.fromMap(
      LocalStore.settingMap(WorkoutsController.prefsKey),
    ).sensorAddress;
    final band = LocalStore.setting<String>(_bandKey, '');
    return paired.isNotEmpty && paired == band ? paired : null;
  }

  static bool isBand(String address) =>
      LocalStore.setting<String>(_bandKey, '') == address;

  /// Notes that the sensor at [address] is a band.
  static Future<void> remember(String address) async {
    if (!isBand(address)) await LocalStore.writeSetting(_bandKey, address);
  }

  static DateTime? get lastSync {
    final ms = LocalStore.setting<int>(_lastKey, 0);
    return ms == 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Waits until the band is connected and ready; false if it is not a
  /// band or does not answer.
  static Future<bool> _ready(String address) async {
    final state = await HrSensor.state();
    if (state == null || state.address != address || !state.connected) {
      await HrSensor.connect(address);
    }
    for (var i = 0; i < 60; i++) {
      final s = await HrSensor.state();
      if (s != null && s.ready) return s.band;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return false;
  }

  /// Sends [packet] and feeds the answers to [add] until [done] or the
  /// band stays quiet for [quiet].
  static Future<void> _ask(
    List<int> packet,
    void Function(List<int>) add,
    bool Function() done, {
    Duration quiet = const Duration(seconds: 4),
  }) async {
    await HrSensor.bandTake();
    if (!await HrSensor.bandWrite(packet)) return;
    var last = DateTime.now();
    while (!done() && DateTime.now().difference(last) < quiet) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final got = await HrSensor.bandTake();
      for (final p in got) {
        if (bandValid(p)) add(p);
      }
      if (got.isNotEmpty) last = DateTime.now();
    }
  }

  /// Turns the band's own measurement on (every five minutes) or off.
  static Future<bool> setLogging(String address, bool on) async {
    if (busy.value) return false;
    busy.value = true;
    try {
      if (!await _ready(address)) return false;
      ({bool on, int minutes})? answer;
      await _ask(
        heartSettingsPacket(on: on),
        (p) => answer ??= parseHeartSettings(p),
        () => answer != null,
        quiet: const Duration(seconds: 2),
      );
      return true;
    } finally {
      await HrSensor.disconnect();
      busy.value = false;
    }
  }

  /// Reads the last [days] days from the band at [address].
  static Future<BandResult?> sync(String address, {int days = 7}) async {
    if (busy.value) return null;
    busy.value = true;
    try {
      if (!await _ready(address)) return null;
      await remember(address);
      await HrSensor.bandWrite(setTimePacket(DateTime.now()));
      int? battery;
      await _ask(
        batteryPacket,
        (p) => battery ??= parseBattery(p)?.percent,
        () => battery != null,
        quiet: const Duration(seconds: 2),
      );
      final logs = <HeartLog>[];
      final today = DateTime.now().toUtc();
      for (var d = 0; d < days; d++) {
        final reader = HeartLogReader();
        await _ask(heartLogPacket(today.subtract(Duration(days: d))), reader.add, () => reader.done);
        if (reader.log case final log?) logs.add(log);
      }
      final slots = <StepSlot>[];
      for (var d = 0; d < days; d++) {
        final reader = StepsReader();
        await _ask(stepsPacket(d), reader.add, () => reader.done);
        slots.addAll(reader.slots);
      }
      final result = await store(logs, slots);
      await LocalStore.writeSetting(_lastKey, DateTime.now().millisecondsSinceEpoch);
      return (heartReadings: result.$1, stepDays: result.$2, battery: battery);
    } finally {
      await HrSensor.disconnect();
      busy.value = false;
    }
  }

  /// Keeps heart rate readings as the day's own minutes and steps and
  /// distance per day; returns how many readings and days.
  @visibleForTesting
  static Future<(int, int)> store(List<HeartLog> logs, List<StepSlot> slots) async {
    final rows = <List<num>>[
      for (final log in logs)
        for (final (t, bpm) in log.readings)
          [t.millisecondsSinceEpoch ~/ 60000, bpm, bpm, bpm, -1],
    ];
    if (rows.isNotEmpty) {
      final days = await HrMinutes.addOwn(rows);
      await WearableSync.heartDaysOf(days);
    }
    final steps = <String, int>{};
    final meters = <String, int>{};
    for (final s in slots) {
      final day = s.start.toLocal().atMidnight.dayKey;
      steps[day] = (steps[day] ?? 0) + s.steps;
      meters[day] = (meters[day] ?? 0) + s.meters;
    }
    if (steps.isNotEmpty) {
      // The band counts every step it felt; Health Connect may know more
      // (a phone in the pocket), so the higher count stays.
      final kept = stepDays.all();
      await stepDays.save({
        for (final e in steps.entries)
          if (e.value > (kept[e.key] ?? 0)) e.key: e.value,
      });
      final activity = activityDays.all();
      await activityDays.save({
        for (final e in meters.entries)
          if (e.value > 0 && (activity[e.key]?.meters ?? 0) < e.value)
            e.key: ActivityDay(
              kcal: activity[e.key]?.kcal,
              meters: e.value.toDouble(),
              floors: activity[e.key]?.floors,
            ),
      });
    }
    return (rows.length, steps.length);
  }
}
