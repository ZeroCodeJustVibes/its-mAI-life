// its mAI life: where check-ins live (a setting, so backups and restores
// carry them) and the check-in settings.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/features/checkin/data/checkin.dart';

class CheckinPrefs {
  const CheckinPrefs({
    this.pvtFocusSeconds = 75,
    this.pvtAuditSeconds = 90,
    this.stroopSeconds = 45,
    this.nbackSeconds = 45,
    this.triggerHabits = const {},
    this.triggerHour = 20,
    this.sleepHours = 6.5,
    this.efficiencyPct = 85,
    this.lateWorkoutHour = 19,
    this.hardHr = 140,
    this.cleanOnly = true,
  });

  final int pvtFocusSeconds;
  final int pvtAuditSeconds;
  final int stroopSeconds;
  final int nbackSeconds;

  /// Habits that, logged the evening before, recommend the deep dive
  /// (drinks, a late heavy meal, ...). Chosen by the user.
  final Set<String> triggerHabits;

  /// A trigger habit logged with a time counts from this hour on.
  final int triggerHour;

  /// Below this much sleep the deep dive is recommended.
  final double sleepHours;

  /// Below this share of time in bed asleep the night counts as poor.
  final int efficiencyPct;

  /// A hard workout that ended after this hour counts as late.
  final int lateWorkoutHour;

  /// Average heart rate from which a workout counts as hard.
  final int hardHr;

  /// Charts and correlations leave out check-ins taken after caffeine or
  /// with distractions.
  final bool cleanOnly;

  CheckinPrefs copyWith({
    int? pvtFocusSeconds,
    int? pvtAuditSeconds,
    int? stroopSeconds,
    int? nbackSeconds,
    Set<String>? triggerHabits,
    int? triggerHour,
    double? sleepHours,
    int? efficiencyPct,
    int? lateWorkoutHour,
    int? hardHr,
    bool? cleanOnly,
  }) =>
      CheckinPrefs(
        pvtFocusSeconds: pvtFocusSeconds ?? this.pvtFocusSeconds,
        pvtAuditSeconds: pvtAuditSeconds ?? this.pvtAuditSeconds,
        stroopSeconds: stroopSeconds ?? this.stroopSeconds,
        nbackSeconds: nbackSeconds ?? this.nbackSeconds,
        triggerHabits: triggerHabits ?? this.triggerHabits,
        triggerHour: triggerHour ?? this.triggerHour,
        sleepHours: sleepHours ?? this.sleepHours,
        efficiencyPct: efficiencyPct ?? this.efficiencyPct,
        lateWorkoutHour: lateWorkoutHour ?? this.lateWorkoutHour,
        hardHr: hardHr ?? this.hardHr,
        cleanOnly: cleanOnly ?? this.cleanOnly,
      );

  Map<String, Object?> toMap() => {
        'pvtFocusSeconds': pvtFocusSeconds,
        'pvtAuditSeconds': pvtAuditSeconds,
        'stroopSeconds': stroopSeconds,
        'nbackSeconds': nbackSeconds,
        'triggerHabits': triggerHabits.toList(),
        'triggerHour': triggerHour,
        'sleepHours': sleepHours,
        'efficiencyPct': efficiencyPct,
        'lateWorkoutHour': lateWorkoutHour,
        'hardHr': hardHr,
        'cleanOnly': cleanOnly,
      };

  factory CheckinPrefs.fromMap(Map<dynamic, dynamic> map) {
    int i(String k, int fallback) => (map[k] as num?)?.toInt() ?? fallback;
    const base = CheckinPrefs();
    return CheckinPrefs(
      pvtFocusSeconds: i('pvtFocusSeconds', base.pvtFocusSeconds),
      pvtAuditSeconds: i('pvtAuditSeconds', base.pvtAuditSeconds),
      stroopSeconds: i('stroopSeconds', base.stroopSeconds),
      nbackSeconds: i('nbackSeconds', base.nbackSeconds),
      triggerHabits: {
        for (final id in map['triggerHabits'] as List? ?? const []) '$id',
      },
      triggerHour: i('triggerHour', base.triggerHour),
      sleepHours: (map['sleepHours'] as num?)?.toDouble() ?? base.sleepHours,
      efficiencyPct: i('efficiencyPct', base.efficiencyPct),
      lateWorkoutHour: i('lateWorkoutHour', base.lateWorkoutHour),
      hardHr: i('hardHr', base.hardHr),
      cleanOnly: map['cleanOnly'] as bool? ?? base.cleanOnly,
    );
  }
}

class CheckinStore {
  const CheckinStore._();

  static const storeKey = 'lifeCheckins';
  static const prefsKey = 'lifeCheckinPrefs';

  /// The first sessions are practice: scores improve just from learning
  /// the tasks, so they stay out of the baseline.
  static const calibrationSessions = 10;

  /// Bumped on every change so cards can rebuild.
  static final revision = ValueNotifier<int>(0);

  static List<Checkin> all() {
    final list = [
      for (final m in LocalStore.settingMap(storeKey)['sessions'] as List? ??
          const [])
        if (m is Map) Checkin.fromMap(m),
    ]..sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  static Checkin? on(String dayKey) {
    for (final c in all()) {
      if (c.date == dayKey) return c;
    }
    return null;
  }

  /// Saves [checkin], adding it to an earlier run of the same day.
  static Future<Checkin> save(Checkin checkin) async {
    final list = all();
    final at = list.indexWhere((c) => c.date == checkin.date);
    final merged = at < 0 ? checkin : list[at].merge(checkin);
    if (at < 0) {
      list.add(merged);
    } else {
      list[at] = merged;
    }
    await _write(list);
    return merged;
  }

  static Future<void> remove(String dayKey) async {
    await _write([
      for (final c in all())
        if (c.date != dayKey) c,
    ]);
  }

  static Future<void> _write(List<Checkin> list) async {
    list.sort((a, b) => a.date.compareTo(b.date));
    await LocalStore.writeSetting(storeKey, {
      'sessions': [for (final c in list) c.toMap()],
    });
    revision.value++;
  }

  /// Whether [checkin] is one of the first [calibrationSessions] that ran
  /// a reaction task.
  static bool calibrating(Checkin checkin, List<Checkin> all) {
    var seen = 0;
    for (final c in all) {
      if (c.pvtMedianMs == null) continue;
      if (c.date == checkin.date) return seen < calibrationSessions;
      seen++;
    }
    return checkin.pvtMedianMs != null && seen < calibrationSessions;
  }

  static CheckinPrefs prefs() =>
      CheckinPrefs.fromMap(LocalStore.settingMap(prefsKey));

  static Future<void> savePrefs(CheckinPrefs prefs) async {
    await LocalStore.writeSetting(prefsKey, prefs.toMap());
    revision.value++;
  }

  static String csv() {
    final list = all();
    return [
      Checkin.csvHeader.join(','),
      for (final c in list)
        c.csvRow(calibrating: calibrating(c, list)).join(','),
    ].join('\n');
  }
}
