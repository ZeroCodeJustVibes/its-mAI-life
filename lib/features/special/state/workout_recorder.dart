// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Live numbers of a running recording.
class RecordingState {
  const RecordingState({
    this.running = false,
    this.elapsed = Duration.zero,
    this.meters = 0,
    this.elevation = 0,
    this.steps = 0,
    this.gpsFix = false,
    this.accuracy = 0,
    this.start,
  });

  final bool running;
  final Duration elapsed;
  final double meters;
  final double elevation;
  final int steps;
  final bool gpsFix;
  final double accuracy;
  final DateTime? start;

  factory RecordingState.fromMap(Map<dynamic, dynamic> map) {
    final start = (map['start'] as num?)?.toInt() ?? 0;
    return RecordingState(
      running: map['running'] == true,
      elapsed: Duration(seconds: (map['seconds'] as num?)?.toInt() ?? 0),
      meters: (map['meters'] as num?)?.toDouble() ?? 0,
      elevation: (map['elevation'] as num?)?.toDouble() ?? 0,
      steps: (map['steps'] as num?)?.toInt() ?? 0,
      gpsFix: map['fix'] == true,
      accuracy: (map['accuracy'] as num?)?.toDouble() ?? 0,
      start: start > 0 ? DateTime.fromMillisecondsSinceEpoch(start) : null,
    );
  }
}

/// Starts and stops a recording in the native WorkoutService. Without the
/// native side (desktop, tests) it falls back to a plain timer.
class WorkoutRecorder extends ChangeNotifier {
  WorkoutRecorder() {
    unawaited(_restore());
  }

  static const _channel = MethodChannel('itsmai/workout');
  static const _storeKey = 'lifeWorkoutRecording';

  Sport? _sport;
  RecordingState _state = const RecordingState();
  Timer? _ticker;
  DateTime? _fallbackStart;
  bool _native = Platform.isAndroid;

  Sport? get sport => _sport;
  RecordingState get state => _state;
  bool get isRecording => _sport != null;

  Future<void> _restore() async {
    final map = LocalStore.settingMap(_storeKey);
    final name = map['sport'] as String?;
    if (name == null) return;
    _sport = Sport.byName(name);
    _fallbackStart = DateTime.tryParse('${map['start'] ?? ''}');
    await _poll();
    if (_native && !_state.running) {
      // The phone restarted or the service was killed: keep what we know.
      _native = false;
    }
    _tick();
  }

  Future<bool> askPermissions({required bool gps, required bool steps}) async {
    if (!_native) return true;
    try {
      return await _channel.invokeMethod<bool>(
            'permissions',
            {'gps': gps, 'steps': steps},
          ) ??
          false;
    } on MissingPluginException {
      _native = false;
      return true;
    } on PlatformException {
      return false;
    }
  }

  Future<void> start(
    Sport sport, {
    required String title,
    required bool gps,
    required bool steps,
    bool keepScreenOn = false,
  }) async {
    if (isRecording) return;
    _sport = sport;
    _fallbackStart = DateTime.now();
    await LocalStore.writeSetting(_storeKey, {
      'sport': sport.name,
      'start': _fallbackStart!.toIso8601String(),
    });
    if (_native) {
      try {
        final ok = await _channel.invokeMethod<bool>('start', {
          'title': title,
          'gps': gps && sport.gps,
          'steps': steps && sport.has(SportMetric.steps),
        });
        if (ok != true) _native = false;
      } on MissingPluginException {
        _native = false;
      } on PlatformException {
        _native = false;
      }
    }
    if (keepScreenOn) unawaited(_wake(true));
    _tick();
    notifyListeners();
  }

  /// Stops and returns a workout prefilled with the recorded numbers.
  Future<Workout?> stop() async {
    final sport = _sport;
    if (sport == null) return null;
    var state = _state;
    if (_native) {
      try {
        final map = await _channel.invokeMethod<Map<dynamic, dynamic>>('stop');
        if (map != null) state = RecordingState.fromMap(map);
      } on MissingPluginException {
        // Fallback timer below.
      } on PlatformException {
        // Keep the last state.
      }
    }
    final start = state.start ?? _fallbackStart ?? DateTime.now();
    final elapsed = state.elapsed > Duration.zero
        ? state.elapsed
        : DateTime.now().difference(start);
    _ticker?.cancel();
    _ticker = null;
    _sport = null;
    _state = const RecordingState();
    _native = Platform.isAndroid;
    await LocalStore.writeSetting(_storeKey, <String, dynamic>{});
    unawaited(_wake(false));
    notifyListeners();
    return Workout(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      sport: sport,
      start: start,
      duration: elapsed,
      source: WorkoutSource.recorded,
      meters: state.meters > 0 ? state.meters : null,
      elevation: state.elevation > 0 ? state.elevation : null,
      steps: state.steps > 0 ? state.steps : null,
    );
  }

  /// Throws the recording away.
  Future<void> discard() async {
    await stop();
  }

  void _tick() {
    _ticker?.cancel();
    if (!isRecording) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  Future<void> _poll() async {
    if (_native) {
      try {
        final map = await _channel.invokeMethod<Map<dynamic, dynamic>>('state');
        if (map != null) {
          _state = RecordingState.fromMap(map);
          notifyListeners();
          return;
        }
      } on MissingPluginException {
        _native = false;
      } on PlatformException {
        // Fall through to the timer.
      }
    }
    final start = _fallbackStart;
    if (start == null) return;
    _state = RecordingState(
      running: true,
      elapsed: DateTime.now().difference(start),
      start: start,
    );
    notifyListeners();
  }

  Future<void> _wake(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (_) {}
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
