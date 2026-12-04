// its mAI life: how check-in tiers, reasons and results read.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/widgets.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/checkin/data/checkin.dart';
import 'package:its_mai_life/features/checkin/data/checkin_advice.dart';
import 'package:its_mai_life/features/checkin/data/checkin_store.dart';

String tierName(BuildContext context, CheckinTier tier) => switch (tier) {
      CheckinTier.pulse => context.l10n.checkin_tier_pulse,
      CheckinTier.focus => context.l10n.checkin_tier_focus,
      CheckinTier.audit => context.l10n.checkin_tier_audit,
    };

String reasonText(BuildContext context, (CheckinReason, String) reason) {
  final l = context.l10n;
  final (kind, detail) = reason;
  return switch (kind) {
    CheckinReason.shortSleep => l.checkin_reason_short_sleep(
        formatDuration(Duration(minutes: int.tryParse(detail) ?? 0)),
      ),
    CheckinReason.poorSleep => l.checkin_reason_poor_sleep(detail),
    CheckinReason.lateTrigger => l.checkin_reason_trigger(detail),
    CheckinReason.lateWorkout => l.checkin_reason_workout(detail),
  };
}

String _pct(double v) => v.toStringAsFixed(0);

List<String> resultLines(BuildContext context, Checkin c) {
  final l = context.l10n;
  return [
    if (c.kss != null && c.clarity != null)
      l.checkin_result_pulse(c.kss!, c.clarity!),
    if (c.pvtMedianMs != null)
      l.checkin_result_pvt(
        '${c.pvtMedianMs}',
        c.pvtLapses ?? 0,
        c.pvtFalseStarts ?? 0,
      ),
    if (c.stroopAccuracyPct != null)
      l.checkin_result_stroop(
        _pct(c.stroopAccuracyPct!),
        c.stroopInterferenceMs == null ? '–' : '${c.stroopInterferenceMs}',
      ),
    if (c.nbackAccuracyPct != null)
      l.checkin_result_nback(_pct(c.nbackAccuracyPct!)),
  ];
}

/// Check-ins that count for trends: past the practice sessions and, when
/// the settings say so, taken before caffeine and without distractions.
List<Checkin> baselineCheckins(List<Checkin> all, CheckinPrefs prefs) => [
      for (final c in all)
        if ((!prefs.cleanOnly || c.clean) &&
            !(c.pvtMedianMs != null && CheckinStore.calibrating(c, all)))
          c,
    ];

/// The last 7 days' average lapses and median reaction, if there is any.
String? averageLine(
  BuildContext context,
  List<Checkin> all,
  CheckinPrefs prefs,
) {
  final from = AppClock.today().addDays(-6).dayKey;
  final week = [
    for (final c in baselineCheckins(all, prefs))
      if (c.date.compareTo(from) >= 0 && c.pvtMedianMs != null) c,
  ];
  if (week.isEmpty) return null;
  final lapses =
      week.fold(0, (s, c) => s + (c.pvtLapses ?? 0)) / week.length;
  final median =
      week.fold(0, (s, c) => s + c.pvtMedianMs!) / week.length;
  return context.l10n.checkin_avg7(
    lapses.toStringAsFixed(1),
    median.round().toString(),
  );
}
