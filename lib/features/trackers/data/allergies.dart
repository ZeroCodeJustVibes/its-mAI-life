// its mAI life: allergy reactions as a combination of what set them off (an
// allergen: birch pollen, grass, house dust, cats…) and what it did (a symptom:
// sneezing, itchy eyes…), each with how bad it was. A reaction is a
// Measurement of type allergy: "allergen|symptom" in its tag, the severity
// (1 to 10) in its value, a note in its note. The allergens and symptoms to
// pick from are set up once; built-in ones can be hidden.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';

class AllergyLists {
  const AllergyLists._();

  static const storeKey = 'lifeAllergy';

  /// What joins an allergen and a symptom in a reaction's tag; not allowed in a name.
  static const separator = '|';

  static Map<String, dynamic> get _map => LocalStore.settingMap(storeKey);

  static List<String> _list(String key, List<String> fallback) => switch (_map[key]) {
    final List l => [for (final v in l) '$v'],
    _ => fallback,
  };

  /// What usually sets allergies off, in the app's language.
  static List<String> defaultAllergens(bool german) => german
      ? const ['Birke', 'Gräser', 'Hasel', 'Hausstaub', 'Katze', 'Hund', 'Schimmel', 'Nahrungsmittel']
      : const ['Birch', 'Grass', 'Hazel', 'House dust', 'Cat', 'Dog', 'Mould', 'Food'];

  static List<String> defaultSymptoms(bool german) => german
      ? const [
          'Niesen',
          'Laufende Nase',
          'Verstopfte Nase',
          'Juckende Augen',
          'Tränende Augen',
          'Husten',
          'Atemnot',
          'Juckreiz',
          'Hautausschlag',
        ]
      : const [
          'Sneezing',
          'Runny nose',
          'Blocked nose',
          'Itchy eyes',
          'Watery eyes',
          'Cough',
          'Short of breath',
          'Itching',
          'Rash',
        ];

  static List<String> allergens({bool german = false}) => _list('allergens', defaultAllergens(german));
  static List<String> symptoms({bool german = false}) => _list('symptoms', defaultSymptoms(german));

  static Future<void> save({List<String>? allergens, List<String>? symptoms, bool german = false}) async {
    await LocalStore.writeSetting(storeKey, {
      'allergens': [for (final a in allergens ?? AllergyLists.allergens(german: german)) clean(a)],
      'symptoms': [for (final s in symptoms ?? AllergyLists.symptoms(german: german)) clean(s)],
    });
    Measurements.revision.value++;
  }

  static String clean(String name) => name.replaceAll(separator, '/').trim();
}

/// A reaction's allergen and symptom.
({String allergen, String symptom}) reactionOf(Measurement m) {
  final i = m.tag.indexOf(AllergyLists.separator);
  return i < 0 ? (allergen: m.tag, symptom: '') : (allergen: m.tag.substring(0, i), symptom: m.tag.substring(i + 1));
}

Measurement newReaction(
  String allergen,
  String symptom,
  double severity,
  DateTime at, {
  String? id,
  String note = '',
}) => Measurement(
  id: id ?? Measurement.newId(),
  at: at,
  value: severity.clamp(1, 10).toDouble(),
  tag: '${AllergyLists.clean(allergen)}${AllergyLists.separator}${AllergyLists.clean(symptom)}',
  note: note,
);

/// The reactions of [day], oldest first.
List<Measurement> reactionsOn(DateTime day) =>
    Measurements.of(MeasureType.allergy).where((m) => m.at.atMidnight == day.atMidnight).toList()
      ..sort((a, b) => a.at.compareTo(b.at));

/// The combinations logged most lately first, each once: for one-tap logging.
List<({String allergen, String symptom, double severity})> recentCombos({int max = 6}) {
  final all = [...Measurements.of(MeasureType.allergy)]..sort((a, b) => b.at.compareTo(a.at));
  final seen = <String>{};
  final out = <({String allergen, String symptom, double severity})>[];
  for (final m in all) {
    if (!seen.add(m.tag)) continue;
    final r = reactionOf(m);
    out.add((allergen: r.allergen, symptom: r.symptom, severity: m.value));
    if (out.length >= max) break;
  }
  return out;
}

/// Counts and mean severity by allergen, by symptom and by the combination, over [reactions].
({
  Map<String, ({int n, double mean})> allergens,
  Map<String, ({int n, double mean})> symptoms,
  Map<String, ({int n, double mean})> combos,
})
reactionBreakdown(Iterable<Measurement> reactions) {
  Map<String, ({int n, double mean})> group(String Function(Measurement m) key) {
    final sums = <String, (int, double)>{};
    for (final m in reactions) {
      final k = key(m);
      if (k.isEmpty) continue;
      final (n, s) = sums[k] ?? (0, 0.0);
      sums[k] = (n + 1, s + m.value);
    }
    final entries = sums.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1));
    return {for (final e in entries) e.key: (n: e.value.$1, mean: e.value.$2 / e.value.$1)};
  }

  return (
    allergens: group((m) => reactionOf(m).allergen),
    symptoms: group((m) => reactionOf(m).symptom),
    combos: group((m) => '${reactionOf(m).allergen} · ${reactionOf(m).symptom}'),
  );
}
