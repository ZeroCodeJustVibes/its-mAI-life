// its mAI life: your drinks for the caffeine and alcohol tracker. The
// built-in drinks with how much caffeine yours really have, drinks of your
// own (an energy drink, mate, a strong cold brew), and which of them sit
// on the card as quick buttons.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';

/// A day's caffeine above this is more than health agencies advise (mg).
const caffeineLimit = 400.0;

/// The alcohol tracker's limit until you set one: one standard drink a day.
const alcoholLimit = 1.0;

/// Caffeine after this hour tends to cost sleep.
const caffeineCutoffHour = 14;

/// A drink of your own.
class CustomDrink {
  const CustomDrink({required this.id, required this.name, required this.caffeine, required this.amount});

  final String id;
  final String name;

  /// Caffeine (amount in mg) or alcohol (amount in standard drinks).
  final bool caffeine;
  final double amount;

  /// What the drink is logged as.
  String get tag => '${caffeine ? 'caf' : 'alc'}:$id';

  Map<String, Object> toMap() => {'id': id, 'name': name, 'caffeine': caffeine, 'amount': amount};

  static CustomDrink? fromMap(Object? m) {
    if (m is! Map || m['id'] is! String || m['amount'] is! num) return null;
    return CustomDrink(
      id: m['id'] as String,
      name: '${m['name'] ?? ''}',
      caffeine: m['caffeine'] != false,
      amount: (m['amount'] as num).toDouble(),
    );
  }

  CustomDrink copyWith({String? name, bool? caffeine, double? amount}) => CustomDrink(
    id: id,
    name: name ?? this.name,
    caffeine: caffeine ?? this.caffeine,
    amount: amount ?? this.amount,
  );
}

/// A drink to pick: one of the built-in kinds or one of your own.
class DrinkChoice {
  const DrinkChoice._({required this.tag, required this.caffeine, required this.amount, this.kind, this.custom});

  final String tag;
  final bool caffeine;

  /// What one usually holds, with your own amounts.
  final double amount;
  final DrinkKind? kind;
  final CustomDrink? custom;
}

class DrinkSettings {
  const DrinkSettings._();

  static const storeKey = 'lifeDrinks';
  static final revision = ValueNotifier(0);

  /// On the card until you choose: three coffees and two drinks.
  static const defaultCard = ['coffee', 'espresso', 'tea', 'beer', 'wine'];

  static Map<dynamic, dynamic> get _raw => LocalStore.setting<Map<dynamic, dynamic>>(storeKey, const {});

  static double amountOf(DrinkKind k) => switch (_raw['amounts']) {
    final Map m when m[k.name] is num => (m[k.name] as num).toDouble(),
    _ => k.amount,
  };

  static List<CustomDrink> get custom => [
    for (final m in (_raw['custom'] as List? ?? const [])) ?CustomDrink.fromMap(m),
  ];

  /// The tags shown as buttons on the card, in order.
  static List<String> get onCard => switch (_raw['card']) {
    final List l => [for (final v in l) '$v'],
    _ => defaultCard,
  };

  /// Every drink, built-in first, then your own.
  static List<DrinkChoice> all() => [
    for (final k in DrinkKind.values) DrinkChoice._(tag: k.name, caffeine: k.caffeine, amount: amountOf(k), kind: k),
    for (final c in custom) DrinkChoice._(tag: c.tag, caffeine: c.caffeine, amount: c.amount, custom: c),
  ];

  static DrinkChoice? byTag(String tag) => all().where((d) => d.tag == tag).firstOrNull;

  /// The card's buttons.
  static List<DrinkChoice> card() => [
    for (final tag in onCard) ?byTag(tag),
  ];

  static Future<void> _write(Map<String, Object?> changes) async {
    await LocalStore.writeSetting(storeKey, {..._raw, ...changes});
    revision.value++;
  }

  static Future<void> setAmount(DrinkKind k, double amount) {
    final amounts = {...(_raw['amounts'] as Map? ?? const {})};
    amounts[k.name] = amount;
    return _write({'amounts': amounts});
  }

  static Future<void> resetAmount(DrinkKind k) {
    final amounts = {...(_raw['amounts'] as Map? ?? const {})}..remove(k.name);
    return _write({'amounts': amounts});
  }

  static Future<void> saveCustom(CustomDrink drink) {
    final list = custom;
    final i = list.indexWhere((c) => c.id == drink.id);
    final old = i >= 0 ? list[i] : null;
    i >= 0 ? list[i] = drink : list.add(drink);
    var card = onCard;
    if (old == null) {
      card = [...card, drink.tag];
    } else if (old.tag != drink.tag) {
      card = [for (final t in card) t == old.tag ? drink.tag : t];
    }
    return _write({
      'custom': [for (final c in list) c.toMap()],
      'card': card,
    });
  }

  static Future<void> removeCustom(String id) {
    final list = custom;
    final gone = list.where((c) => c.id == id).map((c) => c.tag).toSet();
    return _write({
      'custom': [
        for (final c in list)
          if (c.id != id) c.toMap(),
      ],
      'card': [
        for (final t in onCard)
          if (!gone.contains(t)) t,
      ],
    });
  }

  static Future<void> setOnCard(String tag, bool on) {
    final card = onCard.where((t) => t != tag).toList();
    if (on) card.add(tag);
    return _write({'card': card});
  }
}
