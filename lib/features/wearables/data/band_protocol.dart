// its mAI life: the protocol of screenless bands such as the H59 (the same
// as Colmi-style smart rings): 16-byte packets with the command in byte 0
// and a checksum in byte 15. Written from the protocol notes of the
// MIT-licensed colmi_r02_client project.
// SPDX-License-Identifier: GPL-3.0-only

/// Commands.
abstract final class BandCmd {
  static const setTime = 0x01;
  static const battery = 0x03;
  static const heartLog = 0x15;
  static const heartSettings = 0x16;
  static const steps = 0x43;
  static const live = 0x69;
  static const liveStop = 0x6A;
}

/// A 16-byte packet: [cmd], up to 14 bytes of [data], the checksum.
List<int> bandPacket(int cmd, [List<int> data = const []]) {
  assert(data.length <= 14);
  final p = List<int>.filled(16, 0);
  p[0] = cmd & 0xFF;
  for (var i = 0; i < data.length && i < 14; i++) {
    p[i + 1] = data[i] & 0xFF;
  }
  p[15] = bandChecksum(p);
  return p;
}

int bandChecksum(List<int> p) {
  var sum = 0;
  for (var i = 0; i < 15; i++) {
    sum += p[i];
  }
  return sum & 0xFF;
}

bool bandValid(List<int> p) => p.length == 16 && p[15] == bandChecksum(p);

int _bcd(int v) => ((v ~/ 10) << 4) | (v % 10);
int _fromBcd(int b) => ((b >> 4) & 0x0F) * 10 + (b & 0x0F);

int _u16(List<int> p, int i) => p[i] | (p[i + 1] << 8);
int _i32(List<int> p, int i) {
  final v = p[i] | (p[i + 1] << 8) | (p[i + 2] << 16) | (p[i + 3] << 24);
  return v >= 0x80000000 ? v - 0x100000000 : v;
}

/// Sets the band's clock; the band keeps UTC.
List<int> setTimePacket(DateTime now) {
  final t = now.toUtc();
  return bandPacket(BandCmd.setTime, [
    _bcd(t.year % 100),
    _bcd(t.month),
    _bcd(t.day),
    _bcd(t.hour),
    _bcd(t.minute),
    _bcd(t.second),
    1, // English
  ]);
}

final batteryPacket = bandPacket(BandCmd.battery);

/// Battery percent and whether it charges, from a battery answer.
({int percent, bool charging})? parseBattery(List<int> p) =>
    p[0] == BandCmd.battery ? (percent: p[1], charging: p[2] != 0) : null;

/// Turns the band's own heart rate measurement on or off, every
/// [minutes].
List<int> heartSettingsPacket({required bool on, int minutes = 5}) =>
    bandPacket(BandCmd.heartSettings, [2, on ? 1 : 2, minutes.clamp(1, 255)]);

final readHeartSettingsPacket = bandPacket(BandCmd.heartSettings, [1]);

/// Whether the band measures by itself, and how often.
({bool on, int minutes})? parseHeartSettings(List<int> p) =>
    p[0] == BandCmd.heartSettings ? (on: p[2] == 1, minutes: p[3]) : null;

/// Asks for the heart rate log of the UTC day starting at [dayUtc].
List<int> heartLogPacket(DateTime dayUtc) {
  final ts = DateTime.utc(dayUtc.year, dayUtc.month, dayUtc.day)
          .millisecondsSinceEpoch ~/
      1000;
  return bandPacket(BandCmd.heartLog, [
    ts & 0xFF,
    (ts >> 8) & 0xFF,
    (ts >> 16) & 0xFF,
    (ts >> 24) & 0xFF,
  ]);
}

/// One day's heart rate log: a reading every five minutes from [start].
class HeartLog {
  const HeartLog(this.start, this.values);

  final DateTime start;

  /// 288 slots of five minutes, 0 where the band measured nothing.
  final List<int> values;

  /// The readings with their times.
  List<(DateTime, int)> get readings => [
    for (final (i, v) in values.indexed)
      if (v > 0) (start.add(Duration(minutes: 5 * i)), v),
  ];
}

/// Puts a heart rate log together from its packets.
class HeartLogReader {
  int? _size;
  DateTime? _start;
  final _values = List<int>.filled(288, 0);
  bool _empty = false;
  bool _done = false;

  /// Whether the log is complete (or the band has none for the day).
  bool get done => _done;

  /// The log, null for a day without data.
  HeartLog? get log => _empty || _start == null ? null : HeartLog(_start!, List.unmodifiable(_values));

  void add(List<int> p) {
    if (p[0] != BandCmd.heartLog || _done) return;
    final sub = p[1];
    if (sub == 0xFF) {
      _empty = true;
      _done = true;
      return;
    }
    if (sub == 0) {
      _size = p[2];
      if (_size! <= 1) {
        _empty = true;
        _done = true;
      }
      return;
    }
    if (sub == 1) {
      _start = DateTime.fromMillisecondsSinceEpoch(_i32(p, 2) * 1000, isUtc: true);
      _put(0, p.sublist(6, 15));
    } else {
      _put(9 + 13 * (sub - 2), p.sublist(2, 15));
    }
    if (_size != null && sub >= _size! - 1) _done = true;
  }

  void _put(int from, List<int> bytes) {
    for (var i = 0; i < bytes.length; i++) {
      if (from + i < 288) _values[from + i] = bytes[i];
    }
  }
}

/// Asks for the steps of the day [daysAgo] days back on the band's clock.
List<int> stepsPacket(int daysAgo) =>
    bandPacket(BandCmd.steps, [daysAgo, 0x0F, 0x00, 0x5F, 0x01]);

/// A quarter of an hour of movement.
class StepSlot {
  const StepSlot(this.start, this.steps, this.meters, this.calories);

  final DateTime start;
  final int steps;
  final int meters;

  /// As the band counts them; their unit is not documented.
  final int calories;
}

/// Puts a day's step slots together from their packets.
class StepsReader {
  final slots = <StepSlot>[];
  bool _x10 = false;
  bool _done = false;

  bool get done => _done;

  void add(List<int> p) {
    if (p[0] != BandCmd.steps || _done) return;
    if (p[1] == 0xFF) {
      _done = true;
      return;
    }
    if (p[1] == 0xF0) {
      _x10 = p[3] == 1;
      return;
    }
    final slot = p[4];
    final start = DateTime.utc(
      2000 + _fromBcd(p[1]),
      _fromBcd(p[2]),
      _fromBcd(p[3]),
      slot ~/ 4,
      (slot % 4) * 15,
    );
    slots.add(StepSlot(start, _u16(p, 9), _u16(p, 11), _u16(p, 7) * (_x10 ? 10 : 1)));
    if (p[5] >= p[6] - 1) _done = true;
  }
}

/// Whether a list of GATT services is a band of this kind.
bool isBandServices(Iterable<String> services) =>
    services.any((s) => s.toLowerCase() == '6e40fff0-b5a3-f393-e0a9-e50e24dcca9e');
