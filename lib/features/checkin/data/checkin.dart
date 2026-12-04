// its mAI life: the morning check-in (alertness and focus) and how its
// short tasks are scored.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

/// How long a check-in runs: the Pulse alone, Pulse + PVT, or Pulse + PVT
/// + Stroop + 2-Back.
enum CheckinTier { pulse, focus, audit }

extension CheckinTierNumber on CheckinTier {
  int get number => index + 1;
}

/// Reaction times above this count as lapses. 355 ms is the threshold of
/// the short PVT (PVT-B, Basner 2011); 500 ms belongs to the 10-minute PVT
/// and is logged as well.
const pvtLapseMs = 355;
const pvtLapseClassicMs = 500;

/// A tap faster than this after the cue cannot be a reaction.
const pvtFalseStartMs = 100;

/// No tap within this long counts as a lapse at this time.
const pvtTimeoutMs = 3000;

int? _median(List<int> values) {
  if (values.isEmpty) return null;
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : ((sorted[mid - 1] + sorted[mid]) / 2).round();
}

class PvtResult {
  const PvtResult({
    required this.reactions,
    required this.falseStarts,
  });

  /// Reaction time of every cue in ms ([pvtTimeoutMs] when nobody tapped).
  final List<int> reactions;

  /// Taps before a cue or faster than [pvtFalseStartMs].
  final int falseStarts;

  int get stimuli => reactions.length;
  int? get medianMs => _median(reactions);
  int get lapses => reactions.where((r) => r > pvtLapseMs).length;
  int get lapsesClassic =>
      reactions.where((r) => r > pvtLapseClassicMs).length;
}

class StroopTrial {
  const StroopTrial({
    required this.congruent,
    required this.correct,
    required this.ms,
  });

  final bool congruent;
  final bool correct;
  final int ms;
}

class StroopResult {
  const StroopResult(this.trials);

  final List<StroopTrial> trials;

  double? get accuracyPct => trials.isEmpty
      ? null
      : trials.where((t) => t.correct).length / trials.length * 100;

  /// Median time of correct mismatched trials minus correct matched ones.
  int? get interferenceMs {
    final match = _median([
      for (final t in trials)
        if (t.correct && t.congruent) t.ms,
    ]);
    final clash = _median([
      for (final t in trials)
        if (t.correct && !t.congruent) t.ms,
    ]);
    if (match == null || clash == null) return null;
    return clash - match;
  }
}

class NBackResult {
  const NBackResult({
    required this.hits,
    required this.misses,
    required this.falseAlarms,
    required this.correctRejections,
  });

  final int hits;
  final int misses;
  final int falseAlarms;
  final int correctRejections;

  int get trials => hits + misses + falseAlarms + correctRejections;

  double? get accuracyPct =>
      trials == 0 ? null : (hits + correctRejections) / trials * 100;
}

/// One morning's check-in. A later, longer run on the same day adds its
/// fields to the same record.
class Checkin {
  const Checkin({
    required this.date,
    required this.startedAt,
    required this.tier,
    this.minutesAfterWake,
    this.preCaffeine = true,
    this.distractionFree = true,
    this.device = '',
    this.escalated = false,
    this.kss,
    this.clarity,
    this.pvtMedianMs,
    this.pvtLapses,
    this.pvtLapsesClassic,
    this.pvtFalseStarts,
    this.pvtStimuli,
    this.stroopAccuracyPct,
    this.stroopInterferenceMs,
    this.nbackAccuracyPct,
  });

  final String date;
  final DateTime startedAt;
  final CheckinTier tier;
  final int? minutesAfterWake;
  final bool preCaffeine;
  final bool distractionFree;
  final String device;

  /// Tier 3 was recommended that morning.
  final bool escalated;

  final int? kss;
  final int? clarity;
  final int? pvtMedianMs;
  final int? pvtLapses;
  final int? pvtLapsesClassic;
  final int? pvtFalseStarts;
  final int? pvtStimuli;
  final double? stroopAccuracyPct;
  final int? stroopInterferenceMs;
  final double? nbackAccuracyPct;

  /// Taken before caffeine and without distractions.
  bool get clean => preCaffeine && distractionFree;

  Checkin withPvt(PvtResult r) => _copy(
        pvtMedianMs: r.medianMs,
        pvtLapses: r.lapses,
        pvtLapsesClassic: r.lapsesClassic,
        pvtFalseStarts: r.falseStarts,
        pvtStimuli: r.stimuli,
      );

  Checkin withPulse(int kss, int clarity) =>
      _copy(kss: kss, clarity: clarity);

  Checkin withStroop(StroopResult r) => _copy(
        stroopAccuracyPct: r.accuracyPct,
        stroopInterferenceMs: r.interferenceMs,
      );

  Checkin withNBack(NBackResult r) =>
      _copy(nbackAccuracyPct: r.accuracyPct);

  Checkin withTier(CheckinTier t) =>
      t.index > tier.index ? _copy(tier: t) : this;

  /// Adds a later run on the same day: its values win where it has them.
  Checkin merge(Checkin later) => Checkin(
        date: date,
        startedAt: startedAt,
        tier: later.tier.index > tier.index ? later.tier : tier,
        minutesAfterWake: minutesAfterWake ?? later.minutesAfterWake,
        preCaffeine: preCaffeine && later.preCaffeine,
        distractionFree: distractionFree && later.distractionFree,
        device: later.device.isNotEmpty ? later.device : device,
        escalated: escalated || later.escalated,
        kss: later.kss ?? kss,
        clarity: later.clarity ?? clarity,
        pvtMedianMs: later.pvtMedianMs ?? pvtMedianMs,
        pvtLapses: later.pvtLapses ?? pvtLapses,
        pvtLapsesClassic: later.pvtLapsesClassic ?? pvtLapsesClassic,
        pvtFalseStarts: later.pvtFalseStarts ?? pvtFalseStarts,
        pvtStimuli: later.pvtStimuli ?? pvtStimuli,
        stroopAccuracyPct: later.stroopAccuracyPct ?? stroopAccuracyPct,
        stroopInterferenceMs:
            later.stroopInterferenceMs ?? stroopInterferenceMs,
        nbackAccuracyPct: later.nbackAccuracyPct ?? nbackAccuracyPct,
      );

  Checkin _copy({
    CheckinTier? tier,
    int? kss,
    int? clarity,
    int? pvtMedianMs,
    int? pvtLapses,
    int? pvtLapsesClassic,
    int? pvtFalseStarts,
    int? pvtStimuli,
    double? stroopAccuracyPct,
    int? stroopInterferenceMs,
    double? nbackAccuracyPct,
  }) =>
      Checkin(
        date: date,
        startedAt: startedAt,
        tier: tier ?? this.tier,
        minutesAfterWake: minutesAfterWake,
        preCaffeine: preCaffeine,
        distractionFree: distractionFree,
        device: device,
        escalated: escalated,
        kss: kss ?? this.kss,
        clarity: clarity ?? this.clarity,
        pvtMedianMs: pvtMedianMs ?? this.pvtMedianMs,
        pvtLapses: pvtLapses ?? this.pvtLapses,
        pvtLapsesClassic: pvtLapsesClassic ?? this.pvtLapsesClassic,
        pvtFalseStarts: pvtFalseStarts ?? this.pvtFalseStarts,
        pvtStimuli: pvtStimuli ?? this.pvtStimuli,
        stroopAccuracyPct: stroopAccuracyPct ?? this.stroopAccuracyPct,
        stroopInterferenceMs: stroopInterferenceMs ?? this.stroopInterferenceMs,
        nbackAccuracyPct: nbackAccuracyPct ?? this.nbackAccuracyPct,
      );

  Map<String, Object?> toMap() => {
        'date': date,
        'startedAt': startedAt.toIso8601String(),
        'tier': tier.number,
        if (minutesAfterWake != null) 'minutesAfterWake': minutesAfterWake,
        'preCaffeine': preCaffeine,
        'distractionFree': distractionFree,
        if (device.isNotEmpty) 'device': device,
        if (escalated) 'escalated': true,
        if (kss != null) 'kss': kss,
        if (clarity != null) 'clarity': clarity,
        if (pvtMedianMs != null) 'pvtMedianMs': pvtMedianMs,
        if (pvtLapses != null) 'pvtLapses': pvtLapses,
        if (pvtLapsesClassic != null) 'pvtLapses500': pvtLapsesClassic,
        if (pvtFalseStarts != null) 'pvtFalseStarts': pvtFalseStarts,
        if (pvtStimuli != null) 'pvtStimuli': pvtStimuli,
        if (stroopAccuracyPct != null) 'stroopAccuracy': stroopAccuracyPct,
        if (stroopInterferenceMs != null)
          'stroopInterferenceMs': stroopInterferenceMs,
        if (nbackAccuracyPct != null) 'nbackAccuracy': nbackAccuracyPct,
      };

  factory Checkin.fromMap(Map<dynamic, dynamic> map) {
    int? i(String k) => (map[k] as num?)?.toInt();
    double? d(String k) => (map[k] as num?)?.toDouble();
    final tier = (i('tier') ?? 1).clamp(1, 3);
    return Checkin(
      date: map['date'] as String,
      startedAt: DateTime.tryParse(map['startedAt'] as String? ?? '') ??
          DateTime.now(),
      tier: CheckinTier.values[tier - 1],
      minutesAfterWake: i('minutesAfterWake'),
      preCaffeine: map['preCaffeine'] as bool? ?? true,
      distractionFree: map['distractionFree'] as bool? ?? true,
      device: map['device'] as String? ?? '',
      escalated: map['escalated'] as bool? ?? false,
      kss: i('kss'),
      clarity: i('clarity'),
      pvtMedianMs: i('pvtMedianMs'),
      pvtLapses: i('pvtLapses'),
      pvtLapsesClassic: i('pvtLapses500'),
      pvtFalseStarts: i('pvtFalseStarts'),
      pvtStimuli: i('pvtStimuli'),
      stroopAccuracyPct: d('stroopAccuracy'),
      stroopInterferenceMs: i('stroopInterferenceMs'),
      nbackAccuracyPct: d('nbackAccuracy'),
    );
  }

  static const csvHeader = [
    'Date',
    'Started_At',
    'Tier',
    'Minutes_After_Wake',
    'Pre_Caffeine',
    'Distraction_Free',
    'Calibrating',
    'Escalated',
    'Device',
    'KSS_Score',
    'Clarity_Score',
    'PVT_Median_RT_ms',
    'PVT_Lapses_Count',
    'PVT_Lapses_500ms',
    'PVT_False_Starts',
    'PVT_Stimuli',
    'Stroop_Accuracy_Pct',
    'Stroop_Interference_Delay_ms',
    '2Back_Accuracy_Pct',
  ];

  List<String> csvRow({required bool calibrating}) {
    String v(Object? x) => switch (x) {
          null => '',
          final double d => d.toStringAsFixed(1),
          final bool b => b ? '1' : '0',
          _ => '$x',
        };
    return [
      date,
      startedAt.toIso8601String(),
      v(tier.number),
      v(minutesAfterWake),
      v(preCaffeine),
      v(distractionFree),
      v(calibrating),
      v(escalated),
      device.contains(',') ? '"$device"' : device,
      v(kss),
      v(clarity),
      v(pvtMedianMs),
      v(pvtLapses),
      v(pvtLapsesClassic),
      v(pvtFalseStarts),
      v(pvtStimuli),
      v(stroopAccuracyPct),
      v(stroopInterferenceMs),
      v(nbackAccuracyPct),
    ];
  }
}

/// Pearson's r of paired values (null below three pairs or without spread).
double? pearson(List<(double, double)> pairs) {
  if (pairs.length < 3) return null;
  final n = pairs.length;
  final mx = pairs.fold(0.0, (s, p) => s + p.$1) / n;
  final my = pairs.fold(0.0, (s, p) => s + p.$2) / n;
  var sxy = 0.0, sxx = 0.0, syy = 0.0;
  for (final (x, y) in pairs) {
    sxy += (x - mx) * (y - my);
    sxx += (x - mx) * (x - mx);
    syy += (y - my) * (y - my);
  }
  if (sxx == 0 || syy == 0) return null;
  return sxy / math.sqrt(sxx * syy);
}
