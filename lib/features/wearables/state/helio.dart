// its mAI life: the Amazfit Helio Strap. Talks to the native connector
// (built on unstrap's protocol, github.com/sayed0am/unstrap, MIT) and keeps
// the strap's address and key on this phone only: they are not in backups.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:its_mai_life/core/database/local_store.dart';

/// What the strap and its link are doing.
@immutable
class HelioState {
  const HelioState({
    this.status = 'idle',
    this.step = '',
    this.progress = 0,
    this.error,
    this.connected = false,
    this.battery,
    this.charging = false,
    this.firmware,
    this.hardware,
    this.serial,
    this.hr,
    this.live = false,
    this.canFind = false,
    this.finding = false,
  });

  final String status;
  final String step;
  final double progress;
  final String? error;
  final bool connected;
  final int? battery;
  final bool charging;
  final String? firmware;
  final String? hardware;
  final String? serial;
  final int? hr;
  final bool live;
  final bool canFind;

  /// Find strap is buzzing now.
  final bool finding;

  bool get busy => status == 'connecting' || status == 'syncing';

  factory HelioState.fromMap(Map<dynamic, dynamic> m) => HelioState(
    status: '${m['status'] ?? 'idle'}',
    step: '${m['step'] ?? ''}',
    progress: (m['progress'] as num?)?.toDouble() ?? 0,
    error: m['error'] as String?,
    connected: m['connected'] == true,
    battery: (m['battery'] as num?)?.toInt(),
    charging: m['charging'] == true,
    firmware: m['firmware'] as String?,
    hardware: m['hardware'] as String?,
    serial: m['serial'] as String?,
    hr: (m['hr'] as num?)?.toInt(),
    live: m['live'] == true,
    canFind: m['find'] == true,
    finding: m['finding'] == true,
  );
}

/// The strap's health settings that the app offers, by their key.
class HelioSetting {
  const HelioSetting._();

  static const hrInterval = 0x01;
  static const highHrAlert = 0x02;
  static const lowHrAlert = 0x03;
  static const activityHr = 0x04;
  static const stress = 0x13;
  static const smartSpo2 = 0x31;
  static const lowSpo2Alert = 0x32;
  static const calorieTarget = 0x53;

  /// Heart rate interval value for measuring all the time; 0 is off.
  static const continuous = 0xFE;
}

/// One alarm on the strap. [days]: Monday 0x01 to Sunday 0x40, 0 rings once.
@immutable
class HelioAlarm {
  const HelioAlarm({
    required this.index,
    required this.hour,
    required this.minute,
    this.days = 0x7F,
    this.enabled = true,
    this.smart = false,
  });

  final int index;
  final int hour;
  final int minute;
  final int days;
  final bool enabled;
  final bool smart;

  Map<String, Object> toMap() => {
    'index': index,
    'hour': hour,
    'minute': minute,
    'days': days,
    'enabled': enabled,
    'smart': smart,
  };

  factory HelioAlarm.fromMap(Map<dynamic, dynamic> m) => HelioAlarm(
    index: (m['index'] as num).toInt(),
    hour: (m['hour'] as num).toInt(),
    minute: (m['minute'] as num).toInt(),
    days: (m['days'] as num?)?.toInt() ?? 0,
    enabled: m['enabled'] == true,
    smart: m['smart'] == true,
  );

  HelioAlarm copyWith({int? hour, int? minute, int? days, bool? enabled, bool? smart}) => HelioAlarm(
    index: index,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    days: days ?? this.days,
    enabled: enabled ?? this.enabled,
    smart: smart ?? this.smart,
  );
}

class Helio {
  const Helio._();

  static const _channel = MethodChannel('itsmai/helio');

  /// Device-local: not in backupSettingKeys, so the key stays on the phone.
  static const storeKey = 'lifeHelio';

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Map<dynamic, dynamic> get _store => LocalStore.settingMap(storeKey);

  static String get address => '${_store['address'] ?? ''}';
  static String get key => '${_store['key'] ?? ''}';
  static bool get paired => address.isNotEmpty && key.isNotEmpty;

  static DateTime? get lastSync => switch (_store['synced']) {
    final num ms when ms > 0 => DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
    _ => null,
  };

  static int? get lastBattery => (_store['battery'] as num?)?.toInt();

  /// Whether the Wearables refresh syncs the strap too.
  static bool get auto => _store['auto'] != false;

  static Future<void> setAuto(bool on) => _write({'auto': on});

  static final revision = ValueNotifier(0);

  static Future<void> _write(Map<String, Object?> changes) async {
    await LocalStore.writeSetting(storeKey, {..._store, ...changes});
    revision.value++;
  }

  /// "aa:bb:…" as Android wants it; null when it is not an address.
  static String? normalizeAddress(String raw) {
    final hex = raw.toUpperCase().replaceAll(RegExp('[^0-9A-F]'), '');
    if (hex.length != 12) return null;
    return [for (var i = 0; i < 12; i += 2) hex.substring(i, i + 2)].join(':');
  }

  /// 32 hex digits, lower case; null when it is not a key.
  static String? normalizeKey(String raw) {
    var s = raw.trim();
    if (s.startsWith('0x') || s.startsWith('0X')) s = s.substring(2);
    final hex = s.toLowerCase().replaceAll(RegExp('[^0-9a-f]'), '');
    return hex.length == 32 && hex.length == s.replaceAll(RegExp(r'[\s:\-]'), '').length ? hex : null;
  }

  static Future<void> pair(String address, String key) => _write({'address': address, 'key': key, 'synced': 0});

  static Future<void> forget() async {
    final a = address;
    try {
      await _channel.invokeMethod<Object?>('forget', {'address': a});
    } on PlatformException {
      // Nothing to close.
    } on MissingPluginException {
      // Tests.
    }
    await LocalStore.writeSetting(storeKey, <String, Object>{});
    revision.value++;
  }

  static Future<void> noteSynced(int? battery) => _write({
    'synced': DateTime.now().millisecondsSinceEpoch,
    'battery': ?battery,
  });

  static Map<String, Object> get _args => {'address': address, 'key': key};

  static Future<T?> _call<T>(String method, [Map<String, Object?> extra = const {}]) =>
      _channel.invokeMethod<T>(method, {..._args, ...extra});

  static Future<HelioState> state() async {
    try {
      final m = await _channel.invokeMethod<Map<dynamic, dynamic>>('state');
      return m == null ? const HelioState() : HelioState.fromMap(m);
    } on MissingPluginException {
      return const HelioState();
    }
  }

  static Future<String> log() async => await _channel.invokeMethod<String>('log') ?? '';

  /// Opens Zepp's sign-in; the strap's address and key, or an error
  /// ('noStrap', 'noKey' or a message), or null when closed.
  static Future<Map<dynamic, dynamic>?> signIn({
    required String title,
    required String note,
    required String close,
    required String fetching,
    required String thirdParty,
  }) => _channel.invokeMethod<Map<dynamic, dynamic>>('signIn', {
    'title': title,
    'note': note,
    'close': close,
    'fetching': fetching,
    'thirdParty': thirdParty,
  });

  static Future<HelioState> connect() async =>
      HelioState.fromMap(await _call<Map<dynamic, dynamic>>('connect') ?? const {});

  static Future<void> disconnect() => _channel.invokeMethod<Object?>('disconnect');

  /// The history since the last sync; [commit] once it is stored.
  static Future<Map<dynamic, dynamic>?> pull() => _call<Map<dynamic, dynamic>>('sync');

  /// Moves the night types' cursors (HRV, breathing, SpO2, sleep) back three days, so the next sync reads them again.
  static Future<bool> rereadNights() async => await _call<bool>('rereadNights') ?? false;

  /// Pulls the stay-connected service made while the app was closed: name and JSON text, oldest first.
  static Future<List<({String name, String json})>> queued() async {
    try {
      final l = await _channel.invokeMethod<List<dynamic>>('queued') ?? const [];
      return [
        for (final m in l)
          if (m is Map && m['name'] is String && m['json'] is String)
            (name: m['name'] as String, json: m['json'] as String),
      ];
    } on MissingPluginException {
      return const [];
    }
  }

  static Future<void> dropQueued(List<String> names) => _channel.invokeMethod<Object?>('dropQueued', {'names': names});

  static Future<void> commit() => _channel.invokeMethod<Object?>('commit');

  static Future<bool> find({bool on = true}) async => await _call<bool>('find', {'on': on}) ?? false;

  static Future<bool> restart() async => await _call<bool>('restart') ?? false;

  /// The health settings: key → (value, choices).
  static Future<Map<int, ({int? value, List<int>? choices, int type})>> health() async =>
      _settings(await _call<Map<dynamic, dynamic>>('health'));

  static Future<Map<int, ({int? value, List<int>? choices, int type})>> setHealth(
    int setting,
    int value,
  ) async => _settings(await _call<Map<dynamic, dynamic>>('setHealth', {'setting': setting, 'value': value}));

  static Map<int, ({int? value, List<int>? choices, int type})> _settings(Map<dynamic, dynamic>? m) {
    final raw = m?['settings'];
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (int.tryParse('${e.key}') case final k? when e.value is Map)
          k: (
            value: ((e.value as Map)['value'] as num?)?.toInt(),
            choices: switch ((e.value as Map)['choices']) {
              final List<dynamic> l => [for (final c in l) (c as num).toInt()],
              _ => null,
            },
            type: ((e.value as Map)['type'] as num?)?.toInt() ?? 0,
          ),
    };
  }

  static Future<bool> setProfile({int? birthYear, String? gender, int? heightCm, double? weightKg}) async =>
      await _call<bool>('profile', {
        'birthYear': birthYear,
        'gender': gender,
        'heightCm': heightCm,
        'weightKg': weightKg,
      }) ??
      false;

  static Future<({List<HelioAlarm> alarms, int max, bool smart})> alarms() async {
    final m = await _call<Map<dynamic, dynamic>>('alarms') ?? const {};
    return (
      alarms: [
        for (final a in (m['alarms'] as List? ?? const []))
          if (a is Map) HelioAlarm.fromMap(a),
      ],
      max: (m['max'] as num?)?.toInt() ?? 0,
      smart: m['smart'] == true,
    );
  }

  static Future<bool> saveAlarm(HelioAlarm alarm, {required bool isNew}) async =>
      await _call<bool>('saveAlarm', {'alarm': alarm.toMap(), 'isNew': isNew}) ?? false;

  static Future<bool> deleteAlarm(int index) async => await _call<bool>('deleteAlarm', {'index': index}) ?? false;

  static Future<void> live(bool on) => _call<Object?>('live', {'on': on});

  /// What the strap does in the background: stay connected, buzzes, alerts. Kept natively, see HelioLink.kt.
  static Future<Map<dynamic, dynamic>> link() async {
    try {
      return await _channel.invokeMethod<Map<dynamic, dynamic>>('link') ?? const {};
    } on MissingPluginException {
      return const {};
    }
  }

  static Future<Map<dynamic, dynamic>> setLink(Map<String, Object?> changes) async {
    try {
      return await _channel.invokeMethod<Map<dynamic, dynamic>>('setLink', {...changes, ..._args}) ?? const {};
    } on MissingPluginException {
      return const {};
    }
  }

  /// The firmware update: status, progress, part, error and the last check.
  static Future<Map<dynamic, dynamic>> firmware() async {
    try {
      return await _channel.invokeMethod<Map<dynamic, dynamic>>('firmware') ?? const {};
    } on MissingPluginException {
      return const {};
    }
  }

  /// Reads the strap, then Zepp's sign-in asks the update server. The check, an error, or null when closed.
  static Future<Map<dynamic, dynamic>?> checkFirmware({
    required String title,
    required String note,
    required String close,
    required String fetching,
    required String thirdParty,
  }) => _call<Map<dynamic, dynamic>>('firmwareCheck', {
    'title': title,
    'note': note,
    'close': close,
    'fetching': fetching,
    'thirdParty': thirdParty,
    'purpose': 'firmware',
  });

  /// Starts downloading and installing the last check's parts; follow it with [firmware].
  static Future<void> installFirmware() => _call<Object?>('firmwareInstall');

  /// Android's notification access screen.
  static Future<void> openNotificationAccess() => _channel.invokeMethod<Object?>('openAccess');

  static Future<void> testBuzz(String pattern) => _call<Object?>('testBuzz', {'pattern': pattern});
}
