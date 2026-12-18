// its mAI life: debug data. The raw recordings of the last workouts are kept
// on the device, and on request everything a bug report needs is put into
// one zip to share: workouts, their courses, the raw recordings, the strap's
// day series and the heart profile. Keys, passwords and notes stay out.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/services/health_sync.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class DebugExport {
  const DebugExport._();

  /// Raw recordings kept.
  static const keep = 10;

  static Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/debug');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Keeps what the phone recorded for the workout started at [start]: the
  /// GPS fixes, barometer and steps as they came, before any smoothing.
  static Future<void> keepRecording(DateTime start, Map<String, Object?> raw) async {
    try {
      final dir = await _dir();
      final bytes = GZipEncoder().encode(utf8.encode(jsonEncode({'start': start.toIso8601String(), ...raw})));
      if (bytes == null) return;
      await File('${dir.path}/rec_${start.millisecondsSinceEpoch}.json.gz').writeAsBytes(bytes);
      final files = dir.listSync().whereType<File>().where((f) => f.path.contains('/rec_')).toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final f in files.skip(keep)) {
        f.deleteSync();
      }
    } catch (_) {
      // Debug data only: a recording is never held up by it.
    }
  }

  /// How many raw recordings are kept.
  static Future<int> recordings() async {
    try {
      return (await _dir()).listSync().whereType<File>().where((f) => f.path.contains('/rec_')).length;
    } catch (_) {
      return 0;
    }
  }

  /// The zip's entries, by name.
  static Future<Map<String, List<int>>> entries({
    required UserProfile profile,
    required List<Workout> workouts,
    int days = 90,
    String version = '',
  }) async {
    final today = AppClock.today();
    final since = today.addDays(-days);
    List<int> json(Object? v) => utf8.encode(const JsonEncoder.withIndent(' ').convert(v));
    bool recent(String dayKey) => dayKeyEpoch(dayKey) >= since.epochDay;

    final out = <String, List<int>>{};
    final hp = heartProfileOf(profile, workouts, today);
    out['info.json'] = json({
      'exported': DateTime.now().toIso8601String(),
      'version': version,
      'platform': Platform.operatingSystem,
      'os': Platform.operatingSystemVersion,
      'days': days,
    });
    // Only what the numbers are worked out from: no name, no notes.
    out['profile.json'] = json({
      'birthYear': profile.birthDate?.year,
      'sex': profile.sex.name,
      'heightCm': profile.heightCm,
      'weightKg': profile.weightKg,
      'restingHeartRate': profile.restingHeartRate,
      'maxHeartRate': profile.maxHeartRate,
      'hrManual': profile.hrManual,
      'hrZonesKarvonen': profile.hrZonesReserve,
      'heartProfile': {
        'maxHr': hp.maxHr,
        'maxSource': hp.maxSource.name,
        'maxWorkouts': hp.maxWorkouts,
        'restHr': hp.restHr,
        'restSource': hp.restSource.name,
        'restDays': hp.restDays,
      },
    });
    final kept = [
      for (final w in workouts)
        if (!w.start.isBefore(since)) w,
    ];
    out['workouts.json'] = json([for (final w in kept) w.toMap()]);
    for (final w in kept) {
      final s = await WorkoutSeriesStore.load(w.id);
      if (s != null) out['series/${w.id}.json'] = json(s.toMap());
    }
    out['heart_days.json'] = json({
      for (final e in HeartDays.all().entries)
        if (recent(e.key)) e.key: e.value.toMap(),
    });
    out['strap_days.json'] = json({
      for (final e in strapDays.all().entries)
        if (recent(e.key)) e.key: e.value.toMap(),
    });
    out['strap_series.json'] = json({
      for (final e in StrapSeriesStore.all().entries)
        if (recent(e.key)) e.key: e.value.toMap(),
    });
    try {
      for (final f in (await _dir()).listSync().whereType<File>()) {
        out['raw/${f.uri.pathSegments.last}'] = await f.readAsBytes();
      }
    } catch (_) {}
    return out;
  }

  /// Puts the debug data into a zip and opens the share sheet for it.
  static Future<bool> share({
    required UserProfile profile,
    required List<Workout> workouts,
    String version = '',
  }) async {
    final files = await entries(profile: profile, workouts: workouts, version: version);
    final archive = Archive();
    for (final e in files.entries) {
      archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    final bytes = ZipEncoder().encode(archive);
    if (bytes == null) return false;
    final tmp = await getTemporaryDirectory();
    final stamp = DateTime.now().toIso8601String().substring(0, 16).replaceAll(':', '-');
    final path = '${tmp.path}/its-mai-life-debug-$stamp.zip';
    await File(path).writeAsBytes(bytes);
    final result = await Share.shareXFiles([
      XFile(path, mimeType: 'application/zip'),
    ], subject: 'its mAI life debug data');
    return result.status != ShareResultStatus.unavailable;
  }
}
