import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/services/health_connect.dart';

enum HealthAccess { unsupported, denied, granted }

class HealthSteps {
  const HealthSteps._();

  static const _channel = MethodChannel('streak/health');
  static const _days = 7;
  static Future<void>? _running;

  static Future<HealthAccess> access() async {
    if (!Platform.isAndroid) return HealthAccess.unsupported;
    if (!HealthConnect.enabled) return HealthAccess.denied;
    try {
      final status = await _channel.invokeMethod<String>('status');
      return HealthAccess.values.asNameMap()[status] ?? HealthAccess.unsupported;
    } on PlatformException {
      return HealthAccess.unsupported;
    } on MissingPluginException {
      return HealthAccess.unsupported;
    }
  }

  static Future<bool> request() async {
    if (!HealthConnect.enabled) await HealthConnect.setEnabled(true);
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('request') ?? false;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> openSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openSettings') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Reads the last [days] days. With [history] the habit's start moves
  /// back to the oldest day with steps.
  static Future<void> sync(
    HabitsController habits, {
    int days = _days,
    bool history = false,
  }) => _running ??= _sync(
    habits,
    days,
    history,
  ).whenComplete(() => _running = null);

  static Future<void> _sync(
    HabitsController habits,
    int count,
    bool history,
  ) async {
    final linked = habits.habits.where((h) => h.readsSteps).toList();
    if (linked.isEmpty || await access() != HealthAccess.granted) return;
    final today = AppClock.today();
    final days = [for (var i = count - 1; i >= 0; i--) today.addDays(-i)];
    final now = DateTime.now().millisecondsSinceEpoch;
    final ranges = [
      for (final day in days)
        [_start(day), math.max(_start(day) + 1, math.min(_start(day.addDays(1)), now))],
    ];
    List<int>? counts;
    try {
      counts = await _channel.invokeListMethod<int>('readSteps', {'ranges': ranges});
    } on PlatformException {
      return;
    }
    if (counts == null || counts.length != days.length) return;
    for (final habit in linked) {
      if (history) {
        final first = counts.indexWhere((c) => c > 0);
        if (first >= 0) await habits.extendStart(habit.id, days[first]);
      }
      final floor = (habits.byId(habit.id) ?? habit).createdAt.atMidnight;
      await habits.logSteps(habit.id, {
        for (var i = 0; i < days.length; i++)
          if (counts[i] > 0 && !days[i].isBefore(floor)) days[i]: counts[i].toDouble(),
      });
    }
  }

  /// Steps of each of [days], read from Health Connect; null without
  /// access.
  static Future<List<int>?> counts(List<DateTime> days) async {
    if (!Platform.isAndroid || await access() != HealthAccess.granted) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      final counts = await _channel.invokeListMethod<int>('readSteps', {
        'ranges': [
          for (final day in days)
            [_start(day), math.max(_start(day) + 1, math.min(_start(day.addDays(1)), now))],
        ],
      });
      return counts == null || counts.length != days.length ? null : counts;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static int _start(DateTime day) =>
      DateTime(day.year, day.month, day.day, AppClock.cutoffHour)
          .millisecondsSinceEpoch;
}
