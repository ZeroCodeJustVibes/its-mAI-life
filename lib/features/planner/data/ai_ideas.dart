// its mAI life: first-time ideas written by an AI model through OpenRouter,
// fitted to the free time, the place, the weather and the training goals.
// Opt-in, with your own OpenRouter key. The key stays on this device and out
// of backups. At most one request a day; without a key, offline, or on any
// error the plan keeps to the app's own ideas.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:io';

import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/planner/data/time_perception.dart';

class AiIdeas {
  const AiIdeas._();

  /// Device-local: not in the backup list, so the key never leaves the phone
  /// except to OpenRouter.
  static const key = 'lifeOpenRouter';

  /// Claude Haiku 5.5: $0.10 / $0.50 per million tokens; one short request a
  /// day stays far below a cent a month.
  static const defaultModel = 'anthropic/claude-haiku-5.5';

  static Map<String, dynamic> get _map => LocalStore.settingMap(key);

  static bool get on => _map['on'] == true && apiKey.isNotEmpty;
  static bool get wanted => _map['on'] == true;
  static String get apiKey => '${_map['key'] ?? ''}';
  static String get model => '${_map['model'] ?? ''}'.trim().isEmpty ? defaultModel : '${_map['model']}'.trim();

  static Future<void> setOn(bool v) => LocalStore.writeSetting(key, {..._map, 'on': v});
  static Future<void> setApiKey(String v) => LocalStore.writeSetting(key, {..._map, 'key': v.trim()});
  static Future<void> setModel(String v) => LocalStore.writeSetting(key, {..._map, 'model': v.trim()});

  /// Day key of the last request, so there is one a day at most.
  static String get _asked => '${_map['asked'] ?? ''}';

  /// For tests: replaces the request.
  static Future<String?> Function(String body)? send;

  static Future<String?> _post(String body) async {
    if (send != null) return send!(body);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.postUrl(Uri.https('openrouter.ai', '/api/v1/chat/completions'));
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      req.headers.set('X-Title', 'its mAI life');
      req.add(utf8.encode(body));
      final res = await req.close().timeout(const Duration(seconds: 25));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw HttpException('${res.statusCode}: $text');
      return text;
    } finally {
      client.close(force: true);
    }
  }

  /// The request body: what the model is asked, with only what it needs.
  static String requestBody({
    required String language,
    required int minutes,
    required int startMinute,
    required bool weekend,
    String? place,
    String? weather,
    List<String> goals = const [],
    List<String> avoid = const [],
  }) => jsonEncode({
    'model': model,
    'max_tokens': 300,
    'messages': [
      {
        'role': 'system',
        'content':
            'You suggest one small "first time" for a person\'s free time: something they have likely never '
            'done, or a familiar thing in a new place, so the day leaves a distinct memory. It must fit the '
            'time available, the time of day and the weather, be safe, cheap or free, and need no booking. '
            'Answer only with JSON: {"idea": "<one sentence, at most 20 words, in the requested language>", '
            '"category": "place" | "senses" | "social" | "action", "minutes": <minutes it needs>}.',
      },
      {
        'role': 'user',
        'content': jsonEncode({
          'language': language,
          'free_minutes': minutes,
          'starts_at': '${startMinute ~/ 60}:${(startMinute % 60).toString().padLeft(2, '0')}',
          'weekend': weekend,
          'place': ?place,
          'weather': ?weather,
          if (goals.isNotEmpty) 'interests': goals,
          if (avoid.isNotEmpty) 'not_again': avoid,
        }),
      },
    ],
  });

  /// The idea from a reply, or null when it holds none.
  static ({String text, TwistCategory category, int minutes})? parse(String reply) {
    try {
      final content = (((jsonDecode(reply) as Map)['choices'] as List).first as Map)['message']['content'] as String;
      final start = content.indexOf('{');
      final end = content.lastIndexOf('}');
      if (start < 0 || end <= start) return null;
      final m = jsonDecode(content.substring(start, end + 1)) as Map;
      final text = '${m['idea'] ?? ''}'.trim();
      if (text.isEmpty || text.length > 200) return null;
      return (
        text: text,
        category: TwistCategory.values.asNameMap()['${m['category']}'] ?? TwistCategory.place,
        minutes: ((m['minutes'] as num?)?.toInt() ?? 60).clamp(15, 600),
      );
    } catch (_) {
      return null;
    }
  }

  /// Asks for the idea of [day] once; keeps it for the plan. Returns whether
  /// there is a new one.
  static Future<bool> fetchFor(
    DateTime day, {
    required String language,
    required int minutes,
    required int startMinute,
    String? place,
    String? weather,
    List<String> goals = const [],
  }) async {
    if (!on || TimeLayerStore.aiIdea(day) != null || _asked == day.dayKey) return false;
    await LocalStore.writeSetting(key, {..._map, 'asked': day.dayKey});
    try {
      final reply = await _post(
        requestBody(
          language: language,
          minutes: minutes,
          startMinute: startMinute,
          weekend: day.weekday >= 6,
          place: place,
          weather: weather,
          goals: goals,
          avoid: TimeLayerStore.recentFirsts(day),
        ),
      );
      final idea = reply == null ? null : parse(reply);
      if (idea == null) return false;
      await TimeLayerStore.setAiIdea(day, idea.text, idea.category, idea.minutes);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// A test request: the idea, or the error to show.
  static Future<String> test(String language) async {
    try {
      final reply = await _post(
        requestBody(language: language, minutes: 90, startMinute: 15 * 60, weekend: true),
      );
      return parse(reply ?? '')?.text ?? 'No idea in the reply: ${reply ?? ''}';
    } catch (e) {
      return '$e';
    }
  }

  /// Forgets the day's request, so the next plan asks again (after a change
  /// of key or model).
  static Future<void> resetToday() => LocalStore.writeSetting(key, {..._map, 'asked': ''});

  /// When a day was last asked, for the settings page.
  static String get lastAsked => _asked.isEmpty ? '' : _asked;

  static DateTime? get lastAskedDay => _asked.isEmpty ? null : epochDayDate(dayKeyEpoch(_asked));
}
