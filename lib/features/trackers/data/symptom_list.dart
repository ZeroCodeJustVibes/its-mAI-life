// its mAI life: which symptoms the symptom tracker offers: your own ones
// and the built-in ones you did not hide.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';

class SymptomList {
  const SymptomList._();

  static const storeKey = 'lifeSymptoms';
  static final revision = ValueNotifier(0);

  /// The built-in symptoms, by id.
  static const builtIn = ['headache', 'back', 'stomach', 'fatigue', 'cold', 'joints', 'allergy'];

  static Map<dynamic, dynamic> get _raw => LocalStore.setting<Map<dynamic, dynamic>>(storeKey, const {});

  static List<String> _list(String key) => [for (final v in (_raw[key] as List? ?? const [])) '$v'];

  /// Your own symptoms, in the order you added them.
  static List<String> get own => _list('own');

  /// Ids of the built-in symptoms you hid.
  static Set<String> get hidden => _list('hidden').toSet();

  static Future<void> _write({List<String>? own, Set<String>? hidden}) async {
    await LocalStore.writeSetting(storeKey, {
      'own': own ?? SymptomList.own,
      'hidden': (hidden ?? SymptomList.hidden).toList(),
    });
    revision.value++;
  }

  /// Adds [name]; false when it is empty or already there.
  static Future<bool> add(String name) async {
    final n = name.trim();
    final list = own;
    if (n.isEmpty || list.any((o) => o.toLowerCase() == n.toLowerCase())) return false;
    await _write(own: [...list, n]);
    return true;
  }

  static Future<void> rename(String from, String to) async {
    final n = to.trim();
    if (n.isEmpty) return;
    await _write(own: [for (final o in own) o == from ? n : o]);
  }

  static Future<void> remove(String name) => _write(
    own: [
      for (final o in own)
        if (o != name) o,
    ],
  );

  static Future<void> setShown(String id, bool shown) =>
      _write(hidden: shown ? (hidden..remove(id)) : (hidden..add(id)));
}
