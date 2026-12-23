// its mAI life: meals, roughly: what went into them (a dish, or ingredients
// such as pasta, vegetables, meat), not how much, but exactly when. Foods are
// set up once, each marked when it is mostly carbohydrates; a meal is a
// Measurement of type meal: its foods in the tag, 1 in its value when one of
// them was carbs (as marked when it was eaten), a note in the note.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';

class Food {
  const Food(this.name, {this.carbs = false, this.dish = false});

  final String name;

  /// Mostly carbohydrates: pasta, rice, bread, potatoes, sweets.
  final bool carbs;

  /// A whole dish, logged with one tap on the card; else an ingredient.
  final bool dish;

  Map<String, Object> toMap() => {'name': name, if (carbs) 'carbs': true, if (dish) 'dish': true};

  static Food? fromMap(Object? m) {
    if (m is! Map || m['name'] is! String || (m['name'] as String).trim().isEmpty) return null;
    return Food(m['name'] as String, carbs: m['carbs'] == true, dish: m['dish'] == true);
  }
}

class FoodList {
  const FoodList._();

  static const key = 'lifeFoods';

  /// What a meal's foods are joined with in its tag; not allowed in a name.
  static const separator = '|';

  static List<Food> all() => [
    for (final m in LocalStore.setting<List<dynamic>>(key, const [])) ?Food.fromMap(m),
  ];

  static Future<void> save(List<Food> list) async {
    await LocalStore.writeSetting(key, [for (final f in list) f.toMap()]);
    Measurements.revision.value++;
  }

  static Food? byName(String name) {
    for (final f in all()) {
      if (f.name == name) return f;
    }
    return null;
  }

  /// A name as it can be kept: trimmed, without the separator.
  static String clean(String name) => name.replaceAll(separator, '/').trim();
}

/// A meal's foods.
List<String> mealFoods(Measurement m) => [
  for (final f in m.tag.split(FoodList.separator))
    if (f.trim().isNotEmpty) f.trim(),
];

/// Whether the meal had carbohydrates, as marked when it was logged.
bool mealHasCarbs(Measurement m) => m.value >= 1;

/// A meal of [foods] at [at]; carbs when one of them is marked so.
Measurement newMeal(List<String> foods, DateTime at, {String? id, String note = ''}) {
  final known = {for (final f in FoodList.all()) f.name: f};
  return Measurement(
    id: id ?? Measurement.newId(),
    at: at,
    value: foods.any((f) => known[f]?.carbs ?? false) ? 1 : 0,
    tag: [for (final f in foods) FoodList.clean(f)].where((f) => f.isNotEmpty).join(FoodList.separator),
    note: note,
  );
}

/// The meals of [day], oldest first.
List<Measurement> mealsOn(DateTime day) =>
    Measurements.of(MeasureType.meal).where((m) => m.at.atMidnight == day.atMidnight).toList()
      ..sort((a, b) => a.at.compareTo(b.at));

/// The day's last meal and its last meal with carbs, or null.
({DateTime? last, DateTime? lastCarbs}) mealTimes(DateTime day) {
  final meals = mealsOn(day);
  return (
    last: meals.isEmpty ? null : meals.last.at,
    lastCarbs: meals.where(mealHasCarbs).lastOrNull?.at,
  );
}
