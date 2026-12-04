// its mAI life: today's weather in a few words on Today, from Open-Meteo
// (no account, no key). Off until turned on; the place is rounded to about
// a kilometre before it is sent.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/core/database/local_store.dart';

class WeatherPlace {
  const WeatherPlace({required this.name, required this.lat, required this.lon});

  final String name;
  final double lat;
  final double lon;

  Map<String, Object> toMap() => {'name': name, 'lat': lat, 'lon': lon};

  static WeatherPlace? fromMap(Object? m) {
    if (m is! Map) return null;
    final lat = (m['lat'] as num?)?.toDouble();
    final lon = (m['lon'] as num?)?.toDouble();
    if (lat == null || lon == null) return null;
    return WeatherPlace(name: '${m['name'] ?? ''}', lat: lat, lon: lon);
  }
}

class WeatherToday {
  const WeatherToday({
    required this.temp,
    required this.code,
    required this.isDay,
    required this.min,
    required this.max,
    required this.rainPct,
    required this.at,
  });

  final double temp;
  final int code;
  final bool isDay;
  final double min;
  final double max;
  final int rainPct;
  final DateTime at;

  Map<String, Object> toMap() => {
        'temp': temp,
        'code': code,
        'isDay': isDay,
        'min': min,
        'max': max,
        'rain': rainPct,
        'at': at.millisecondsSinceEpoch,
      };

  static WeatherToday? fromMap(Object? m) {
    if (m is! Map) return null;
    try {
      return WeatherToday(
        temp: (m['temp'] as num).toDouble(),
        code: (m['code'] as num).toInt(),
        isDay: m['isDay'] == true,
        min: (m['min'] as num).toDouble(),
        max: (m['max'] as num).toDouble(),
        rainPct: (m['rain'] as num?)?.toInt() ?? 0,
        at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
      );
    } catch (_) {
      return null;
    }
  }

  /// Open-Meteo's forecast answer.
  static WeatherToday? fromForecast(Map<String, dynamic> json, DateTime now) {
    try {
      final current = json['current'] as Map<String, dynamic>;
      final daily = json['daily'] as Map<String, dynamic>;
      return WeatherToday(
        temp: (current['temperature_2m'] as num).toDouble(),
        code: (current['weather_code'] as num).toInt(),
        isDay: (current['is_day'] as num?)?.toInt() != 0,
        min: ((daily['temperature_2m_min'] as List).first as num).toDouble(),
        max: ((daily['temperature_2m_max'] as List).first as num).toDouble(),
        rainPct:
            ((daily['precipitation_probability_max'] as List?)?.first as num?)
                    ?.toInt() ??
                0,
        at: now,
      );
    } catch (_) {
      return null;
    }
  }
}

enum WeatherKind { clear, partly, cloudy, fog, drizzle, rain, snow, storm }

/// WMO weather codes as Open-Meteo sends them.
WeatherKind weatherKind(int code) => switch (code) {
      0 => WeatherKind.clear,
      1 || 2 => WeatherKind.partly,
      3 => WeatherKind.cloudy,
      45 || 48 => WeatherKind.fog,
      >= 51 && <= 57 => WeatherKind.drizzle,
      >= 61 && <= 67 || >= 80 && <= 82 => WeatherKind.rain,
      >= 71 && <= 77 || 85 || 86 => WeatherKind.snow,
      >= 95 => WeatherKind.storm,
      _ => WeatherKind.cloudy,
    };

IconData weatherIcon(WeatherToday w) => switch (weatherKind(w.code)) {
      WeatherKind.clear => w.isDay ? LucideIcons.sun : LucideIcons.moon,
      WeatherKind.partly => w.isDay ? LucideIcons.cloudSun : LucideIcons.cloudMoon,
      WeatherKind.cloudy => LucideIcons.cloud,
      WeatherKind.fog => LucideIcons.cloudFog,
      WeatherKind.drizzle => LucideIcons.cloudDrizzle,
      WeatherKind.rain => LucideIcons.cloudRain,
      WeatherKind.snow => LucideIcons.cloudSnow,
      WeatherKind.storm => LucideIcons.cloudLightning,
    };

/// Settings and the cached forecast.
class Weather {
  const Weather._();

  static const onKey = 'weatherOn';
  static const placeKey = 'weatherPlace';
  static const cacheKey = 'weatherCache';
  static const fresh = Duration(hours: 1);

  /// Bumped when the forecast or settings change, so Today redraws.
  static final revision = ValueNotifier(0);

  static bool get on => LocalStore.setting(onKey, false);
  static WeatherPlace? get place => WeatherPlace.fromMap(LocalStore.setting<Object?>(placeKey, null));
  static WeatherToday? get cached =>
      WeatherToday.fromMap(LocalStore.setting<Object?>(cacheKey, null));

  static Future<void> setOn(bool value) async {
    await LocalStore.writeSetting(onKey, value);
    revision.value++;
  }

  static Future<void> setPlace(WeatherPlace place) async {
    await LocalStore.writeSetting(placeKey, place.toMap());
    await LocalStore.writeSetting(cacheKey, const <String, Object>{});
    revision.value++;
  }

  static double _round(double v) => (v * 100).round() / 100;

  static Future<Map<String, dynamic>?> _get(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final body = await response.transform(utf8.decoder).join();
      return json.decode(body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void>? _loading;

  /// Today's weather, fetched at most once an hour, the same calendar day.
  static Future<void> refresh({bool force = false}) =>
      _loading ??= _refresh(force).whenComplete(() => _loading = null);

  static Future<void> _refresh(bool force) async {
    final where = place;
    if (!on || where == null) return;
    final now = DateTime.now();
    final old = cached;
    if (!force &&
        old != null &&
        now.difference(old.at) < fresh &&
        old.at.day == now.day) {
      return;
    }
    final data = await _get(Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': '${_round(where.lat)}',
      'longitude': '${_round(where.lon)}',
      'current': 'temperature_2m,weather_code,is_day',
      'daily': 'temperature_2m_max,temperature_2m_min,precipitation_probability_max',
      'timezone': 'auto',
      'forecast_days': '1',
    }));
    final today = data == null ? null : WeatherToday.fromForecast(data, now);
    if (today == null) return;
    await LocalStore.writeSetting(cacheKey, today.toMap());
    revision.value++;
  }

  /// Places matching [name], for picking one by hand.
  static Future<List<WeatherPlace>> search(String name, String language) async {
    if (name.trim().length < 2) return const [];
    final data = await _get(Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
      'name': name.trim(),
      'count': '6',
      'language': language,
    }));
    final results = data?['results'] as List? ?? const [];
    return [
      for (final r in results)
        if (r is Map && r['latitude'] is num && r['longitude'] is num)
          WeatherPlace(
            name: [r['name'], r['admin1'], r['country']]
                .whereType<String>()
                .where((s) => s.isNotEmpty)
                .toSet()
                .join(', '),
            lat: (r['latitude'] as num).toDouble(),
            lon: (r['longitude'] as num).toDouble(),
          ),
    ];
  }
}
