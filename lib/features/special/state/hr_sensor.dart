// its mAI life: talks to the Bluetooth heart rate sensor on the native
// side: find it, test it, and read what it sends while recording.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';

import 'package:flutter/services.dart';

/// What the sensor sends right now.
class SensorState {
  const SensorState({
    this.address,
    this.connected = false,
    this.ready = false,
    this.name = '',
    this.manufacturer = '',
    this.model = '',
    this.firmware = '',
    this.location = -1,
    this.battery = -1,
    this.hr = 0,
    this.contact = -1,
    this.energyKj = -1,
    this.hasRr = false,
    this.rmssd,
    this.hasRsc = false,
    this.speed = -1,
    this.cadence = -1,
    this.strideCm = -1,
    this.hasCsc = false,
    this.bikeRpm = -1,
    this.services = const [],
    this.hrFlags = -1,
    this.packets = 0,
    this.rrPackets = 0,
    this.batteryRead = '',
    this.band = false,
  });

  /// A screenless band with its own protocol (H59 and the like), which
  /// keeps a heart rate log and steps of its own.
  final bool band;

  /// The GATT services the sensor offers, short (0x180D) where standard.
  final List<String> services;

  /// Flags of the last heart rate packet: bit 0 16-bit rate, bits 1-2 skin
  /// contact, bit 3 energy, bit 4 beat intervals. -1 before the first.
  final int hrFlags;

  /// Heart rate packets since connecting, and of them with beat intervals.
  final int packets;
  final int rrPackets;

  /// The battery read: '' not yet, 'ok', 'failed' or 'none' (no service).
  final String batteryRead;

  bool get hasBattery => services.contains('0x180F');

  final String? address;
  final bool connected;

  /// Services found and notifications on.
  final bool ready;
  final String name;
  final String manufacturer;
  final String model;
  final String firmware;

  /// Body Sensor Location: 1 chest, 2 wrist, 3 finger, 4 hand, 5 ear lobe,
  /// 6 foot; -1 unknown.
  final int location;

  /// %, -1 unknown.
  final int battery;
  final int hr;

  /// -1 the sensor does not tell, 0 no skin contact, 1 good contact.
  final int contact;
  final int energyKj;
  final bool hasRr;

  /// Heart rate variability of the last minute, ms.
  final double? rmssd;
  final bool hasRsc;

  /// m/s and steps per minute from a sensor with running dynamics.
  final double speed;
  final int cadence;
  final int strideCm;
  final bool hasCsc;
  final double bikeRpm;

  bool get noContact => contact == 0;

  factory SensorState.fromMap(Map<dynamic, dynamic> m) {
    int i(Object? v, [int f = -1]) => (v as num?)?.toInt() ?? f;
    double d(Object? v, [double f = -1]) => (v as num?)?.toDouble() ?? f;
    return SensorState(
      address: m['address'] as String?,
      connected: m['connected'] == true,
      ready: m['ready'] == true,
      name: '${m['name'] ?? ''}',
      manufacturer: '${m['manufacturer'] ?? ''}',
      model: '${m['model'] ?? ''}',
      firmware: '${m['firmware'] ?? ''}',
      location: i(m['location']),
      battery: i(m['battery']),
      hr: i(m['hr'], 0),
      contact: i(m['contact']),
      energyKj: i(m['energy']),
      hasRr: m['rr'] == true,
      rmssd: (m['rmssd'] as num?)?.toDouble(),
      hasRsc: m['rsc'] == true,
      speed: d(m['speed']),
      cadence: i(m['cadence']),
      strideCm: i(m['stride']),
      hasCsc: m['csc'] == true,
      bikeRpm: d(m['bikeRpm']),
      services: [for (final s in (m['services'] as List? ?? const [])) '$s'],
      hrFlags: i(m['hrFlags']),
      packets: i(m['packets'], 0),
      rrPackets: i(m['rrPackets'], 0),
      batteryRead: '${m['batteryRead'] ?? ''}',
      band: m['band'] == true,
    );
  }
}

/// A sensor found while scanning.
class FoundSensor {
  const FoundSensor({
    required this.name,
    required this.address,
    required this.rssi,
    required this.heartRate,
  });

  final String name;
  final String address;
  final int rssi;

  /// Advertises the heart rate service.
  final bool heartRate;

  /// The straps this app knows best come first, then any heart rate
  /// sensor, then other named devices; closer ones first within a group.
  int get rank => preferredSensor(name)
      ? 0
      : heartRate
      ? 1
      : 2;
}

/// The Amazfit Helio Strap and the H59 are the sensors this app is tuned
/// for.
bool preferredSensor(String name) {
  final n = name.toLowerCase();
  return n.contains('helio') || n.contains('h59') || n.contains('amazfit');
}

List<FoundSensor> sortSensors(Iterable<FoundSensor> list) =>
    list.toList()..sort((a, b) {
      final r = a.rank.compareTo(b.rank);
      return r != 0 ? r : b.rssi.compareTo(a.rssi);
    });

class HrSensor {
  const HrSensor._();

  static const _channel = MethodChannel('itsmai/sensor');

  static Future<T?> _call<T>(String method, [Object? args]) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<bool> permissions() async =>
      await _call<bool>('permissions') ?? false;

  static Future<bool> enabled() async => await _call<bool>('enabled') ?? false;

  static Future<void> openBluetooth() => _call<bool>('openBluetooth');

  static Future<bool> scanStart() async =>
      await _call<bool>('scanStart') ?? false;

  static Future<void> scanStop() => _call<bool>('scanStop');

  static Future<List<FoundSensor>> scanResults() async {
    final list = await _call<List<dynamic>>('scanResults') ?? const [];
    return sortSensors([
      for (final m in list)
        if (m is Map)
          FoundSensor(
            name: '${m['name'] ?? ''}',
            address: '${m['address']}',
            rssi: (m['rssi'] as num?)?.toInt() ?? -100,
            heartRate: m['hr'] == true,
          ),
    ]);
  }

  static Future<bool> connect(String address) async =>
      await _call<bool>('connect', {'address': address}) ?? false;

  static Future<void> disconnect() => _call<bool>('disconnect');

  /// Starts all-day monitoring of the sensor at [address] in a background
  /// service; [title] and [waiting] are its notification's texts.
  static Future<bool> monitorStart(
    String address, {
    required String title,
    required String waiting,
  }) async =>
      await _call<bool>('monitorStart', {
        'address': address,
        'title': title,
        'waiting': waiting,
      }) ??
      false;

  static Future<void> monitorStop() => _call<bool>('monitorStop');

  static Future<bool> monitorActive() async =>
      await _call<bool>('monitorActive') ?? false;

  /// The minutes monitored since the last call: [epoch minute, mean, low,
  /// high, rmssd or -1].
  static Future<List<List<num>>> monitorTake() async {
    final list = await _call<List<dynamic>>('monitorTake') ?? const [];
    return [
      for (final r in list)
        if (r is List && r.every((x) => x is num)) r.cast<num>(),
    ];
  }

  /// Sends a 16-byte packet to a band.
  static Future<bool> bandWrite(List<int> bytes) async =>
      await _call<bool>('bandWrite', {'bytes': bytes}) ?? false;

  /// The band's packets since the last call.
  static Future<List<List<int>>> bandTake() async {
    final list = await _call<List<dynamic>>('bandTake') ?? const [];
    return [
      for (final p in list)
        if (p is List && p.length == 16) p.cast<int>(),
    ];
  }

  /// Asks a band for live heart rate (it sends it only when asked).
  static Future<void> bandLive(bool on) => _call<bool>('bandLive', {'on': on});

  static Future<SensorState?> state() async {
    final m = await _call<Map<dynamic, dynamic>>('state');
    return m == null ? null : SensorState.fromMap(m);
  }
}
