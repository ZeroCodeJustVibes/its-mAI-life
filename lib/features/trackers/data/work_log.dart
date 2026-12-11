// its mAI life: work time, kept as sessions from checking in to checking
// out. A session still running counts up to now.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';

class WorkSession {
  const WorkSession({required this.id, required this.start, this.end});

  final String id;
  final DateTime start;

  /// Null while you are still checked in.
  final DateTime? end;

  bool get open => end == null;

  DateTime endOr(DateTime now) => end ?? now;

  int minutes(DateTime now) => math.max(0, endOr(now).difference(start).inMinutes);

  /// Minutes of this session that fall on [day].
  int minutesOn(DateTime day, DateTime now) {
    final from = day.atMidnight;
    final to = from.addDays(1);
    final a = start.isAfter(from) ? start : from;
    final e = endOr(now);
    final b = e.isBefore(to) ? e : to;
    return b.isAfter(a) ? b.difference(a).inMinutes : 0;
  }

  /// The days this session touches.
  List<DateTime> days(DateTime now) => [
    for (var d = start.atMidnight; !d.isAfter(endOr(now)); d = d.addDays(1)) d,
  ];

  Map<String, Object> toMap() => {
    'id': id,
    's': start.millisecondsSinceEpoch,
    if (end != null) 'e': end!.millisecondsSinceEpoch,
  };

  factory WorkSession.fromMap(Map<dynamic, dynamic> m) => WorkSession(
    id: '${m['id']}',
    start: DateTime.fromMillisecondsSinceEpoch((m['s'] as num).toInt()),
    end: m['e'] == null ? null : DateTime.fromMillisecondsSinceEpoch((m['e'] as num).toInt()),
  );
}

class WorkLog {
  const WorkLog._();

  static const storeKey = 'lifeWork';
  static final revision = ValueNotifier(0);

  /// Every session, oldest first.
  static List<WorkSession> all() {
    final raw = LocalStore.setting<List<dynamic>>(storeKey, const []);
    return [
      for (final m in raw)
        if (m is Map) WorkSession.fromMap(m),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  /// The session you are checked in to, if any.
  static WorkSession? get current {
    for (final s in all().reversed) {
      if (s.open) return s;
    }
    return null;
  }

  static Future<void> _write(List<WorkSession> list) async {
    list.sort((a, b) => a.start.compareTo(b.start));
    await LocalStore.writeSetting(storeKey, [for (final s in list) s.toMap()]);
    revision.value++;
  }

  static String newId() => 'w${DateTime.now().microsecondsSinceEpoch}';

  /// Adds or replaces [session] by its id.
  static Future<void> save(WorkSession session) => _write([
    for (final s in all())
      if (s.id != session.id) s,
    session,
  ]);

  static Future<void> remove(String id) => _write([
    for (final s in all())
      if (s.id != id) s,
  ]);

  /// Starts a session at [at]; nothing when one is running.
  static Future<WorkSession?> checkIn([DateTime? at]) async {
    if (current != null) return null;
    final s = WorkSession(id: newId(), start: at ?? DateTime.now());
    await save(s);
    return s;
  }

  /// Ends the running session at [at].
  static Future<WorkSession?> checkOut([DateTime? at]) async {
    final open = current;
    if (open == null) return null;
    final end = at ?? DateTime.now();
    final done = WorkSession(id: open.id, start: open.start, end: end.isBefore(open.start) ? open.start : end);
    await save(done);
    return done;
  }

  /// Worked minutes per day key, for every day with work.
  static Map<String, int> byDay(List<WorkSession> sessions, DateTime now) {
    final out = <String, int>{};
    for (final s in sessions) {
      for (final d in s.days(now)) {
        final m = s.minutesOn(d, now);
        if (m > 0) out[d.dayKey] = (out[d.dayKey] ?? 0) + m;
      }
    }
    return out;
  }

  static int minutesOn(DateTime day, [DateTime? now]) {
    final n = now ?? DateTime.now();
    return all().fold(0, (a, s) => a + s.minutesOn(day, n));
  }
}
