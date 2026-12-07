// its mAI life: blood pressure readings entered by hand, for the blood
// pressure tracker.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';

/// The European (ESC/ESH) office blood pressure categories.
enum BpCategory { optimal, normal, highNormal, grade1, grade2, grade3 }

class BpReading {
  const BpReading({
    required this.id,
    required this.at,
    required this.systolic,
    required this.diastolic,
    this.pulse,
    this.note = '',
  });

  final String id;
  final DateTime at;

  /// mmHg.
  final int systolic;
  final int diastolic;

  /// Heart rate during the measurement, bpm.
  final int? pulse;
  final String note;

  /// The higher of the two values' categories.
  BpCategory get category {
    final bySys = systolic < 120
        ? 0
        : systolic < 130
        ? 1
        : systolic < 140
        ? 2
        : systolic < 160
        ? 3
        : systolic < 180
        ? 4
        : 5;
    final byDia = diastolic < 80
        ? 0
        : diastolic < 85
        ? 1
        : diastolic < 90
        ? 2
        : diastolic < 100
        ? 3
        : diastolic < 110
        ? 4
        : 5;
    return BpCategory.values[bySys > byDia ? bySys : byDia];
  }

  Map<String, Object> toMap() => {
    'id': id,
    'at': at.millisecondsSinceEpoch,
    'sys': systolic,
    'dia': diastolic,
    if (pulse != null) 'pulse': pulse!,
    if (note.isNotEmpty) 'note': note,
  };

  static BpReading? fromMap(Object? m) {
    if (m is! Map) return null;
    try {
      return BpReading(
        id: '${m['id']}',
        at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
        systolic: (m['sys'] as num).toInt(),
        diastolic: (m['dia'] as num).toInt(),
        pulse: (m['pulse'] as num?)?.toInt(),
        note: '${m['note'] ?? ''}',
      );
    } catch (_) {
      return null;
    }
  }

  /// Plausible values for a reading entered by hand.
  static bool valid(int sys, int dia, int? pulse) =>
      sys >= 60 &&
      sys <= 260 &&
      dia >= 30 &&
      dia <= 160 &&
      dia < sys &&
      (pulse == null || (pulse >= 25 && pulse <= 250));
}

/// Averages of a set of readings.
class BpSummary {
  const BpSummary(this.systolic, this.diastolic, this.pulse, this.count);

  final int systolic;
  final int diastolic;
  final int? pulse;
  final int count;

  static BpSummary? of(Iterable<BpReading> readings) {
    final list = readings.toList();
    if (list.isEmpty) return null;
    final pulses = [for (final r in list) ?r.pulse];
    int avg(Iterable<int> v) => (v.reduce((a, b) => a + b) / v.length).round();
    return BpSummary(
      avg(list.map((r) => r.systolic)),
      avg(list.map((r) => r.diastolic)),
      pulses.isEmpty ? null : avg(pulses),
      list.length,
    );
  }
}

class BloodPressure {
  const BloodPressure._();

  static const key = 'lifeBloodPressure';
  static final revision = ValueNotifier(0);

  /// All readings, oldest first.
  static List<BpReading> all() {
    final raw = LocalStore.setting<List<dynamic>>(key, const []);
    return [for (final m in raw) ?BpReading.fromMap(m)]
      ..sort((a, b) => a.at.compareTo(b.at));
  }

  static BpReading? get latest {
    final list = all();
    return list.isEmpty ? null : list.last;
  }

  static Future<void> _write(List<BpReading> list) async {
    await LocalStore.writeSetting(key, [for (final r in list) r.toMap()]);
    revision.value++;
  }

  static Future<void> save(BpReading reading) => _write([
    for (final r in all())
      if (r.id != reading.id) r,
    reading,
  ]);

  static Future<void> remove(String id) => _write([
    for (final r in all())
      if (r.id != id) r,
  ]);
}
