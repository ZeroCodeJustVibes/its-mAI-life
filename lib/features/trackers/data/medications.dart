// its mAI life: the medications you take, each with its dose and how often
// a day it is planned (0 when taken as needed). Every intake is a
// Measurement of type medication: the name in its tag, the count in its
// value, the dose in its note.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';

class Medication {
  const Medication(this.name, {this.dose = '', this.perDay = 0});

  final String name;

  /// As written, e.g. "400 mg" or "1 tablet".
  final String dose;

  /// Intakes planned a day; 0 when taken as needed.
  final int perDay;

  Map<String, Object> toMap() => {'name': name, if (dose.isNotEmpty) 'dose': dose, if (perDay > 0) 'perDay': perDay};

  static Medication? fromMap(Object? m) {
    if (m is! Map || m['name'] is! String || (m['name'] as String).trim().isEmpty) return null;
    return Medication(
      m['name'] as String,
      dose: '${m['dose'] ?? ''}',
      perDay: (m['perDay'] as num?)?.toInt() ?? 0,
    );
  }
}

class MedicationList {
  const MedicationList._();

  static const key = 'lifeMedications';

  static List<Medication> all() => [
    for (final m in LocalStore.setting<List<dynamic>>(key, const [])) ?Medication.fromMap(m),
  ];

  static Future<void> save(List<Medication> list) async {
    await LocalStore.writeSetting(key, [for (final m in list) m.toMap()]);
    Measurements.revision.value++;
  }

  static Medication? byName(String name) {
    for (final m in all()) {
      if (m.name == name) return m;
    }
    return null;
  }
}

/// The intakes of [day], oldest first.
List<Measurement> intakesOn(DateTime day) =>
    Measurements.of(MeasureType.medication).where((m) => m.at.atMidnight == day.atMidnight).toList()
      ..sort((a, b) => a.at.compareTo(b.at));

/// Planned intakes of a day, of all medications taken on a schedule.
int plannedPerDay([List<Medication>? list]) => (list ?? MedicationList.all()).fold(0, (a, m) => a + m.perDay);
