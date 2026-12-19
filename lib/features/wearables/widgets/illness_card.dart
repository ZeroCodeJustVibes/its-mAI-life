// its mAI life: the early warning for getting ill, on the Wearables page.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/trackers/data/illness_watch.dart';

Color illnessColor(IllnessLevel l) => switch (l) {
  IllnessLevel.clear => const Color(0xFF30D158),
  IllnessLevel.watch => const Color(0xFFFF9F0A),
  IllnessLevel.likely => const Color(0xFFFF453A),
};

String signalName(BuildContext context, IllnessSignal s) {
  final l = context.l10n;
  return switch (s) {
    IllnessSignal.restingHr => l.heart_resting,
    IllnessSignal.hrv => l.heart_hrv,
    IllnessSignal.skin => l.helio_skin,
    IllnessSignal.breathing => l.wear_breathing,
    IllnessSignal.spo2 => 'SpO₂',
  };
}

String signalDelta(SignalReading r) {
  final d = r.value - r.baseline;
  final sign = d >= 0 ? '+' : '−';
  return switch (r.signal) {
    IllnessSignal.restingHr => '$sign${d.abs().round()} bpm',
    IllnessSignal.hrv => '$sign${d.abs().round()} ms',
    IllnessSignal.skin => '$sign${d.abs().toStringAsFixed(1)} °C',
    IllnessSignal.breathing => '$sign${d.abs().toStringAsFixed(1)} /min',
    IllnessSignal.spo2 => '$sign${d.abs().toStringAsFixed(1)} %',
  };
}

class IllnessCard extends StatelessWidget {
  const IllnessCard({super.key, required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final o = IllnessWatch.on(day);
    if (o == null) return const SizedBox.shrink();
    final l = context.l10n;
    final muted = context.tokens.muted;
    final color = illnessColor(o.level);
    final flagged = o.flagged;
    return Card(
      key: const ValueKey('illness-card'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  o.level == IllnessLevel.clear ? LucideIcons.shieldCheck : LucideIcons.thermometer,
                  color: color,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        switch (o.level) {
                          IllnessLevel.clear => l.ill_clear,
                          IllnessLevel.watch => l.ill_watch,
                          IllnessLevel.likely => l.ill_likely,
                        },
                        style: TextStyle(fontWeight: FontWeight.w800, color: color),
                      ),
                      Text(
                        o.level == IllnessLevel.clear
                            ? l.ill_clear_sub(o.readings.length)
                            : o.days > 1
                            ? l.ill_days(o.days)
                            : l.ill_first_night,
                        style: TextStyle(fontSize: 12.5, color: muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (flagged.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final r in flagged)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    l.ill_signal(signalName(context, r.signal), signalDelta(r)),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
            ],
            if (o.level != IllnessLevel.clear) ...[
              if (o.alcohol || o.hardWorkout) ...[
                const SizedBox(height: 6),
                Text(
                  o.alcohol ? l.ill_alcohol : l.ill_workout,
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
              const SizedBox(height: 6),
              Text(l.ill_advice, style: TextStyle(fontSize: 12.5, color: muted)),
            ],
            const SizedBox(height: 6),
            Text(l.ill_disclaimer, style: TextStyle(fontSize: 11, color: muted.withValues(alpha: 0.8))),
          ],
        ),
      ),
    );
  }
}
