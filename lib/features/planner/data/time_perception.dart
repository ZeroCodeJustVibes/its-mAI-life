// its mAI life: the time-perception layer of the day plan. Time feels longer
// in the moment when attention is drawn to its passing, and longer looking
// back when a day holds new, distinct moments. So the plan offers, in its
// own timeline and without new to-dos:
// - prospective stops: a short, deliberate break in a long stretch or a
//   run of like blocks (move, breathe, look);
// - twists on routine entries: the same thing in a slightly different way,
//   which costs no time but leaves a memory anchor;
// - a "first time" in a free gap of an hour or more;
// - an evening anchor: one sentence on what felt new today.
// No suggestion may turn into a routine of its own: each one comes back at
// most twice in 30 days, and the kinds rotate through place, senses,
// social and action.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/planner/data/day_planner.dart';

enum TwistCategory { place, senses, social, action }

/// What a twist fits: a run, other sport, shopping, coffee, a walk, or any
/// task.
enum TwistFor { run, sport, shopping, coffee, walk, any }

class TimeIdea {
  const TimeIdea(this.id, this.category, this.en, this.de, {this.fits = const {}, this.minutes = 0});

  final String id;
  final TwistCategory category;
  final String en;
  final String de;

  /// For twists: the entries it fits. Empty for stops and firsts.
  final Set<TwistFor> fits;

  /// For firsts: the least time it needs.
  final int minutes;

  String text(String language) => language == 'de' ? de : en;
}

const stopIdeas = [
  TimeIdea(
    's-room',
    TwistCategory.place,
    'Change rooms and look out of a window for a minute',
    'Raum wechseln und eine Minute aus dem Fenster schauen',
  ),
  TimeIdea(
    's-outside',
    TwistCategory.place,
    'Step outside for two minutes, even just to the door',
    'Zwei Minuten raus, und sei es nur vor die Tür',
  ),
  TimeIdea(
    's-breath',
    TwistCategory.senses,
    'Three deep breaths, phone out of reach',
    'Drei tiefe Atemzüge, Handy außer Reichweite',
  ),
  TimeIdea(
    's-sounds',
    TwistCategory.senses,
    'Close your eyes and count five sounds around you',
    'Augen zu und fünf Geräusche um dich zählen',
  ),
  TimeIdea(
    's-taste',
    TwistCategory.senses,
    'Drink a glass of water slowly, noticing how it tastes',
    'Ein Glas Wasser langsam trinken und bewusst schmecken',
  ),
  TimeIdea('s-stairs', TwistCategory.action, 'One flight of stairs up and down', 'Eine Treppe hoch und wieder runter'),
  TimeIdea(
    's-stretch',
    TwistCategory.action,
    'Stand up, stretch and roll the shoulders',
    'Aufstehen, strecken, Schultern kreisen',
  ),
  TimeIdea(
    's-desk',
    TwistCategory.action,
    'Rearrange one thing on your desk',
    'Eine Sache auf dem Schreibtisch umstellen',
  ),
  TimeIdea(
    's-message',
    TwistCategory.social,
    'Send someone a short kind message',
    'Jemandem eine kurze nette Nachricht schicken',
  ),
  TimeIdea(
    's-ask',
    TwistCategory.social,
    'Ask someone nearby how their day is going',
    'Jemanden in der Nähe fragen, wie sein Tag läuft',
  ),
];

const twistIdeas = [
  TimeIdea(
    't-reverse',
    TwistCategory.place,
    'Run your usual loop the other way round',
    'Lauf die gewohnte Runde andersherum',
    fits: {TwistFor.run, TwistFor.walk},
  ),
  TimeIdea(
    't-turn',
    TwistCategory.place,
    'Take one turn you have never taken',
    'Nimm eine Abzweigung, die du nie nimmst',
    fits: {TwistFor.run, TwistFor.walk},
  ),
  TimeIdea(
    't-nowatch',
    TwistCategory.senses,
    'Go by feel: no looking at the watch',
    'Nach Gefühl: kein Blick auf die Uhr',
    fits: {TwistFor.run, TwistFor.sport},
  ),
  TimeIdea(
    't-genre',
    TwistCategory.senses,
    'A music genre you never listen to, or none at all',
    'Ein Musikgenre, das du nie hörst, oder gar keine Musik',
    fits: {TwistFor.run, TwistFor.sport, TwistFor.any},
  ),
  TimeIdea(
    't-light',
    TwistCategory.senses,
    'Go at a different time of light: earlier or at dusk',
    'Zu anderem Licht gehen: früher oder in der Dämmerung',
    fits: {TwistFor.run, TwistFor.walk},
  ),
  TimeIdea(
    't-together',
    TwistCategory.social,
    'Ask someone to come along',
    'Frag jemanden, ob er mitkommt',
    fits: {TwistFor.run, TwistFor.sport, TwistFor.walk, TwistFor.coffee},
  ),
  TimeIdea(
    't-order',
    TwistCategory.action,
    'Turn the order of the exercises around',
    'Dreh die Reihenfolge der Übungen um',
    fits: {TwistFor.sport},
  ),
  TimeIdea(
    't-newmove',
    TwistCategory.action,
    'Try one exercise or route you have never done',
    'Probier eine Übung oder Route, die du noch nie gemacht hast',
    fits: {TwistFor.sport},
  ),
  TimeIdea(
    't-outdoors',
    TwistCategory.place,
    'Take it outdoors or to another place',
    'Verleg es nach draußen oder an einen anderen Ort',
    fits: {TwistFor.sport, TwistFor.any},
  ),
  TimeIdea(
    't-shop',
    TwistCategory.place,
    'A shop you have never been to',
    'Ein Laden, in dem du noch nie warst',
    fits: {TwistFor.shopping},
  ),
  TimeIdea(
    't-product',
    TwistCategory.action,
    'Buy one thing you have never bought',
    'Kauf eine Sache, die du noch nie gekauft hast',
    fits: {TwistFor.shopping},
  ),
  TimeIdea(
    't-walkthere',
    TwistCategory.action,
    'Get there on foot or by bike this time',
    'Diesmal zu Fuß oder mit dem Rad hin',
    fits: {TwistFor.shopping, TwistFor.coffee},
  ),
  TimeIdea(
    't-cafe',
    TwistCategory.place,
    'A café you have never been to',
    'Ein Café, in dem du noch nie warst',
    fits: {TwistFor.coffee},
  ),
  TimeIdea(
    't-drink',
    TwistCategory.senses,
    'Order something you have never had',
    'Bestell etwas, das du noch nie hattest',
    fits: {TwistFor.coffee},
  ),
  TimeIdea(
    't-stand',
    TwistCategory.action,
    'Do it standing or somewhere else in the room',
    'Im Stehen oder an einem anderen Platz erledigen',
    fits: {TwistFor.any},
  ),
  TimeIdea(
    't-talk',
    TwistCategory.social,
    'Tell someone about it afterwards',
    'Erzähl danach jemandem davon',
    fits: {TwistFor.any, TwistFor.sport},
  ),
];

const firstIdeas = [
  TimeIdea(
    'f-quarter',
    TwistCategory.place,
    'Walk through a part of town you have never been to',
    'Durch ein Viertel laufen, in dem du noch nie warst',
    minutes: 60,
  ),
  TimeIdea(
    'f-recipe',
    TwistCategory.senses,
    'Cook a dish you have never cooked',
    'Ein Gericht kochen, das du noch nie gekocht hast',
    minutes: 60,
  ),
  TimeIdea(
    'f-shop',
    TwistCategory.place,
    'Go into a shop or place you always walk past',
    'In einen Laden oder Ort gehen, an dem du immer vorbeigehst',
    minutes: 60,
  ),
  TimeIdea(
    'f-sketch',
    TwistCategory.senses,
    'Draw or photograph one thing closely for half an hour',
    'Eine halbe Stunde lang eine Sache genau zeichnen oder fotografieren',
    minutes: 60,
  ),
  TimeIdea(
    'f-call',
    TwistCategory.social,
    'Call someone you have not spoken to in a year',
    'Jemanden anrufen, mit dem du seit einem Jahr nicht gesprochen hast',
    minutes: 60,
  ),
  TimeIdea(
    'f-skill',
    TwistCategory.action,
    'Try a small new skill: juggling, a knot, a chord',
    'Eine kleine neue Fähigkeit ausprobieren: jonglieren, ein Knoten, ein Akkord',
    minutes: 60,
  ),
  TimeIdea(
    'f-museum',
    TwistCategory.place,
    'A museum, gallery or library you have never visited',
    'Ein Museum, eine Galerie oder Bibliothek, die du nie besucht hast',
    minutes: 120,
  ),
  TimeIdea(
    'f-trail',
    TwistCategory.place,
    'A hiking or running route you have never done',
    'Eine Wander- oder Laufroute, die du noch nie gemacht hast',
    minutes: 120,
  ),
  TimeIdea(
    'f-class',
    TwistCategory.action,
    'A trial class: dance, climbing, pottery …',
    'Eine Probestunde: Tanzen, Klettern, Töpfern …',
    minutes: 120,
  ),
  TimeIdea(
    'f-meet',
    TwistCategory.social,
    'Join a meetup or event you would not usually go to',
    'Zu einem Treffen oder Event gehen, zu dem du sonst nicht gehst',
    minutes: 120,
  ),
  TimeIdea(
    'f-trip',
    TwistCategory.place,
    'A trip to a nearby town you do not know',
    'Ein Ausflug in einen Ort in der Nähe, den du nicht kennst',
    minutes: 180,
  ),
];

/// What a routine entry is, by words in its title; null when it is not one.
TwistFor? twistFor(PlanItem item) {
  if (item.kind == PlanKind.workout) {
    final t = item.title.toLowerCase();
    return RegExp('lauf|run|zone|tempo|interval|hill|berg').hasMatch(t) ? TwistFor.run : TwistFor.sport;
  }
  if (item.kind != PlanKind.task && item.kind != PlanKind.event) return null;
  final t = item.title.toLowerCase();
  if (RegExp('einkauf|supermarkt|shopping|groceries|edeka|rewe|aldi|lidl|migros|coop').hasMatch(t)) {
    return TwistFor.shopping;
  }
  if (RegExp('kaffee|café|cafe|coffee').hasMatch(t)) return TwistFor.coffee;
  if (RegExp('spazier|walk|gassi').hasMatch(t)) return TwistFor.walk;
  if (RegExp('lauf|joggen|run').hasMatch(t)) return TwistFor.run;
  if (RegExp('gym|training|workout|yoga|kraft|boulder|kletter').hasMatch(t)) return TwistFor.sport;
  return null;
}

/// A suggestion placed in a day: where, what, and for which entry.
class TimeSuggestion {
  const TimeSuggestion({required this.slot, required this.idea, required this.kind, required this.at, this.forItem});

  /// Stable for the day: what it is attached to.
  final String slot;
  final TimeIdea idea;
  final PlanKind kind;

  /// Minute of the day it shows at.
  final int at;

  /// The entry a twist belongs to.
  final PlanItem? forItem;
}

/// What was offered when, and what came of it. Kept in settings.
class TimeLayerStore {
  const TimeLayerStore._();

  static const key = 'lifeTimeLayer';

  static Map<String, dynamic> get _map => LocalStore.settingMap(key);

  static bool get enabled => _map['on'] != false;
  static Future<void> setEnabled(bool on) => _write({..._map, 'on': on});

  /// Each kind of suggestion on or off.
  static bool kindOn(PlanKind k) => (_map['kinds'] as Map?)?[k.name] != false;
  static Future<void> setKindOn(PlanKind k, bool on) => _write({
    ..._map,
    'kinds': {...((_map['kinds'] as Map?) ?? const {}), k.name: on},
  });

  /// Most stops a day.
  static int get stopsPerDay => (_map['stops'] as num?)?.toInt() ?? 3;
  static Future<void> setStopsPerDay(int n) => _write({..._map, 'stops': n});

  /// A stretch this long, in minutes, ends with a stop.
  static int get stopAfter => (_map['stopAfter'] as num?)?.toInt() ?? 90;
  static Future<void> setStopAfter(int m) => _write({..._map, 'stopAfter': m});

  /// Most twists a day.
  static int get twistsPerDay => (_map['twists'] as num?)?.toInt() ?? 2;
  static Future<void> setTwistsPerDay(int n) => _write({..._map, 'twists': n});

  /// A first time only on weekends.
  static bool get firstsWeekendsOnly => _map['firstsWeekends'] == true;
  static Future<void> setFirstsWeekendsOnly(bool on) => _write({..._map, 'firstsWeekends': on});

  /// How often one suggestion may come back in 30 days: 1 or 2.
  static int get repeats => (_map['repeats'] as num?)?.toInt() ?? 2;
  static Future<void> setRepeats(int n) => _write({..._map, 'repeats': n});

  /// A first-time idea an AI model wrote for [day], if one was.
  static TimeIdea? aiIdea(DateTime day) {
    final m = ((_map['ai'] as Map?) ?? const {})[day.dayKey];
    if (m is! Map || '${m['text'] ?? ''}'.trim().isEmpty) return null;
    final text = '${m['text']}';
    return TimeIdea(
      'ai-${day.dayKey}',
      TwistCategory.values.asNameMap()['${m['category']}'] ?? TwistCategory.place,
      text,
      text,
      minutes: (m['minutes'] as num?)?.toInt() ?? 60,
    );
  }

  static Future<void> setAiIdea(DateTime day, String text, TwistCategory category, int minutes) {
    final from = AppClock.today().addDays(-60).epochDay;
    final ai = {
      for (final e in ((_map['ai'] as Map?) ?? const {}).entries)
        if (dayKeyEpoch('${e.key}') >= from) '${e.key}': e.value,
      day.dayKey: {'text': text, 'category': category.name, 'minutes': minutes},
    };
    return _write({..._map, 'ai': ai});
  }

  /// The first-time ideas of the last 30 days, to keep an AI from repeating.
  static List<String> recentFirsts(DateTime day) {
    final from = day.addDays(-30).epochDay;
    final out = <String>[];
    for (final e in ((_map['ai'] as Map?) ?? const {}).entries) {
      if (dayKeyEpoch('${e.key}') >= from && e.value is Map) out.add('${(e.value as Map)['text']}');
    }
    for (final e in _picked.entries) {
      if (dayKeyEpoch(e.key) < from) continue;
      final id = e.value['first'];
      for (final f in firstIdeas) {
        if (f.id == id) out.add(f.en);
      }
    }
    return out;
  }

  /// Minute of the day of the evening anchor.
  static int get eveningAt => (_map['evening'] as num?)?.toInt() ?? 21 * 60;
  static Future<void> setEveningAt(int m) => _write({..._map, 'evening': m});

  static Future<void> _write(Map<String, dynamic> m) => LocalStore.writeSetting(key, m);

  /// Day key → slot → idea id: what was picked, so a day stays as it was.
  static Map<String, Map<String, String>> get _picked => {
    for (final e in ((_map['picked'] as Map?) ?? const {}).entries)
      '${e.key}': {for (final s in (e.value as Map).entries) '${s.key}': '${s.value}'},
  };

  /// Day key → slot → 'yes' or 'no'.
  static Map<String, Map<String, String>> get _answers => {
    for (final e in ((_map['answers'] as Map?) ?? const {}).entries)
      '${e.key}': {for (final s in (e.value as Map).entries) '${s.key}': '${s.value}'},
  };

  static String? answer(DateTime day, String slot) => _answers[day.dayKey]?[slot];

  static Future<void> setAnswer(DateTime day, String slot, String? answer) {
    final all = _answers;
    final today = {...?all[day.dayKey]};
    if (answer == null) {
      today.remove(slot);
    } else {
      today[slot] = answer;
    }
    return _write({
      ..._map,
      'answers': _trim({...all, day.dayKey: today}),
    });
  }

  static String note(DateTime day) => '${((_map['notes'] as Map?) ?? const {})[day.dayKey] ?? ''}';

  static Future<void> setNote(DateTime day, String text) => _write({
    ..._map,
    'notes': {...((_map['notes'] as Map?) ?? const {}), day.dayKey: text.trim()},
  });

  /// The evening notes, newest first.
  static List<(DateTime, String)> notes() {
    final out = [
      for (final e in ((_map['notes'] as Map?) ?? const {}).entries)
        if ('${e.value}'.trim().isNotEmpty) (epochDayDate(dayKeyEpoch('${e.key}')), '${e.value}'),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return out;
  }

  /// Only the last 60 days of picks and answers are kept.
  static Map<String, Map<String, String>> _trim(Map<String, Map<String, String>> m) {
    final from = AppClock.today().addDays(-60).epochDay;
    return {
      for (final e in m.entries)
        if (dayKeyEpoch(e.key) >= from) e.key: e.value,
    };
  }

  /// Picks the idea for [slot] on [day] from [ideas]: the one picked before
  /// if there was one, else one not offered twice in the 30 days before,
  /// of another category than the last of its kind, the day as the seed.
  static TimeIdea? pick(DateTime day, String slot, List<TimeIdea> ideas) {
    if (ideas.isEmpty) return null;
    final picked = _picked;
    if (picked[day.dayKey]?[slot] case final id?) {
      for (final i in ideas) {
        if (i.id == id) return i;
      }
    }
    final from = day.addDays(-30).epochDay;
    final to = day.epochDay;
    final counts = <String, int>{};
    String? lastCategory;
    var lastDay = -1;
    final prefix = ideas.first.id.substring(0, 2);
    for (final e in picked.entries) {
      final d = dayKeyEpoch(e.key);
      for (final id in e.value.values) {
        if (d >= from && d < to) counts[id] = (counts[id] ?? 0) + 1;
        if (d < to && d > lastDay && id.startsWith(prefix)) {
          final idea = ideas.where((i) => i.id == id).firstOrNull;
          if (idea != null) {
            lastDay = d;
            lastCategory = idea.category.name;
          }
        }
      }
      // Ideas already picked this day for other slots are not offered again.
      if (d == to) {
        for (final id in e.value.values) {
          counts[id] = 99;
        }
      }
    }
    var pool = [
      for (final i in ideas)
        if ((counts[i.id] ?? 0) < repeats) i,
    ];
    if (pool.isEmpty) return null;
    final other = [
      for (final i in pool)
        if (i.category.name != lastCategory) i,
    ];
    if (other.isNotEmpty) pool = other;
    final idea = pool[(day.epochDay * 7 + slot.hashCode.abs()) % pool.length];
    // Remembered, so the day keeps it and later days count it.
    LocalStore.writeSetting(key, {
      ..._map,
      'picked': _trim({
        ...picked,
        day.dayKey: {...?picked[day.dayKey], slot: idea.id},
      }),
    });
    return idea;
  }
}

/// The suggestions of a day for its [plan]: stops after long stretches and
/// runs of like blocks, twists on routine entries, a first time in a free
/// gap of an hour or more, and the evening anchor.
List<TimeSuggestion> timeSuggestions(DateTime day, DayPlan plan, {int? now}) {
  if (!TimeLayerStore.enabled) return const [];
  final out = <TimeSuggestion>[];
  final blocks = [
    for (final i in plan.items)
      if (i.kind == PlanKind.event || i.kind == PlanKind.work || i.kind == PlanKind.task) i,
  ];

  // Prospective stops: at the end of a stretch of 90 min or more, every two
  // hours inside a long work block, after three like blocks in a row.
  var stops = 0;
  final stopAfter = TimeLayerStore.stopAfter;
  void stop(int at, String slot) {
    if (!TimeLayerStore.kindOn(PlanKind.stop) || stops >= TimeLayerStore.stopsPerDay) return;
    if (now != null && at < now - 30) return;
    final idea = TimeLayerStore.pick(day, slot, stopIdeas);
    if (idea == null) return;
    out.add(TimeSuggestion(slot: slot, idea: idea, kind: PlanKind.stop, at: at));
    stops++;
  }

  for (final b in blocks) {
    if (b.kind == PlanKind.work && b.minutes >= 180) {
      for (var t = b.start + 120; t < b.end - 30; t += 120) {
        stop(t, 'stop-work-$t');
      }
    } else if (b.minutes >= stopAfter && b.kind != PlanKind.work) {
      stop(b.end, 'stop-${b.start}');
    } else if (b.kind == PlanKind.work && b.minutes >= stopAfter) {
      stop(b.end, 'stop-${b.start}');
    }
  }
  for (var i = 2; i < blocks.length; i++) {
    final a = blocks[i - 2];
    final b = blocks[i - 1];
    final c = blocks[i];
    final alike = a.kind == b.kind && b.kind == c.kind && a.kind != PlanKind.work;
    if (alike && b.start - a.end <= 15 && c.start - b.end <= 15) stop(c.end, 'stop-run-${c.start}');
  }

  // Twists: at most two a day, on workouts and routine entries.
  var twists = 0;
  for (final i in plan.items) {
    if (!TimeLayerStore.kindOn(PlanKind.task) || twists >= TimeLayerStore.twistsPerDay || i.done) continue;
    final f = twistFor(i);
    if (f == null) continue;
    final slot = 'twist-${i.kind.name}-${i.title}';
    final idea = TimeLayerStore.pick(day, slot, [
      for (final t in twistIdeas)
        if (t.fits.contains(f)) t,
    ]);
    if (idea == null) continue;
    out.add(TimeSuggestion(slot: slot, idea: idea, kind: PlanKind.task, at: i.start, forItem: i));
    twists++;
  }

  // A first time in the biggest free gap of an hour or more.
  final gaps = [
    for (final g in plan.gaps)
      if (g.$2 - g.$1 >= 60 && (now == null || g.$2 > now + 60)) g,
  ]..sort((a, b) => (b.$2 - b.$1).compareTo(a.$2 - a.$1));
  final firstsToday = TimeLayerStore.kindOn(PlanKind.first) && (!TimeLayerStore.firstsWeekendsOnly || day.weekday >= 6);
  if (gaps.isNotEmpty && firstsToday) {
    final g = gaps.first;
    // An idea an AI model wrote for the day comes first, when it fits.
    final ai = TimeLayerStore.aiIdea(day);
    final idea = ai != null && ai.minutes <= g.$2 - g.$1
        ? ai
        : TimeLayerStore.pick(day, 'first', [
            for (final f in firstIdeas)
              if (f.minutes <= g.$2 - g.$1) f,
          ]);
    if (idea != null) out.add(TimeSuggestion(slot: 'first', idea: idea, kind: PlanKind.first, at: g.$1));
  }

  // The evening anchor, before winding down at the latest.
  if (!TimeLayerStore.kindOn(PlanKind.evening)) return out;
  final windDown = plan.items.where((i) => i.kind == PlanKind.windDown).firstOrNull;
  final evening = windDown == null
      ? TimeLayerStore.eveningAt
      : (TimeLayerStore.eveningAt < windDown.start ? TimeLayerStore.eveningAt : windDown.start);
  out.add(
    TimeSuggestion(
      slot: 'evening',
      idea: const TimeIdea('e', TwistCategory.senses, '', ''),
      kind: PlanKind.evening,
      at: evening,
    ),
  );
  return out;
}

/// The day's time factor: twists taken, stops done, firsts tried, and an
/// evening note written.
int timeFactor(DateTime day) {
  final answers = TimeLayerStore._answers[day.dayKey] ?? const {};
  return answers.values.where((a) => a == 'yes').length + (TimeLayerStore.note(day).isNotEmpty ? 1 : 0);
}
