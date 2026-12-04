// its mAI life: screen time and a rough location, read on the phone.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AppUsage {
  const AppUsage(this.package, this.label, this.time);

  final String package;
  final String label;
  final Duration time;
}

class ScreenTime {
  const ScreenTime({required this.total, required this.unlocks, this.apps = const []});

  final Duration total;
  final int unlocks;

  /// The apps used longest, longest first.
  final List<AppUsage> apps;

  factory ScreenTime.fromMap(Map<dynamic, dynamic> m) => ScreenTime(
        total: Duration(milliseconds: (m['ms'] as num?)?.toInt() ?? 0),
        unlocks: (m['unlocks'] as num?)?.toInt() ?? 0,
        apps: [
          for (final a in (m['apps'] as List? ?? const []))
            if (a is Map)
              AppUsage(
                '${a['package']}',
                '${a['label']}',
                Duration(milliseconds: (a['ms'] as num?)?.toInt() ?? 0),
              ),
        ],
      );
}

class LifeBridge {
  const LifeBridge._();

  static const _channel = MethodChannel('itsmai/life');

  static Future<T?> _call<T>(String method, [Object? args]) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Lets tests and previews act as if usage access were on or off.
  @visibleForTesting
  static bool? debugScreenAccess;

  /// Whether usage access is turned on for the app.
  static Future<bool> hasScreenAccess() async =>
      debugScreenAccess ?? await _call<bool>('screenAccess') ?? false;

  /// Opens the system's usage access list, where the user turns it on.
  static Future<bool> openScreenAccess() async =>
      await _call<bool>('openScreenAccess') ?? false;

  static Future<ScreenTime?> screenTime(DateTime start, DateTime end) async {
    final map = await _call<Map<dynamic, dynamic>>('screenTime', {
      'start': start.millisecondsSinceEpoch,
      'end': end.millisecondsSinceEpoch,
    });
    return map == null ? null : ScreenTime.fromMap(map);
  }

  /// A rough position, asking for coarse location first. Null when denied
  /// or unknown.
  static Future<({double lat, double lon})?> location() async {
    final map = await _call<Map<dynamic, dynamic>>('location');
    final lat = (map?['lat'] as num?)?.toDouble();
    final lon = (map?['lon'] as num?)?.toDouble();
    return lat == null || lon == null ? null : (lat: lat, lon: lon);
  }
}
