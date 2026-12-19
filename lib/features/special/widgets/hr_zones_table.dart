// its mAI life: the heart rate zones as they are worked out, in bpm.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/pages/workout_detail_page.dart';

/// The bpm range of zone [z] (1–5): from its lower bound to just under the
/// next; zone 5 runs to the maximum.
(int, int) zoneRange(int z, int maxHr, int restHr) => (
  zoneBpm(0.4 + z * 0.1, maxHr, restHr: restHr).round(),
  z == 5 ? maxHr : zoneBpm(0.5 + z * 0.1, maxHr, restHr: restHr).round() - 1,
);

/// Zones 5 to 1 with their bpm, and what they come from.
class HrZonesTable extends StatelessWidget {
  const HrZonesTable({super.key, required this.maxHr, required this.restHr});

  final int maxHr;

  /// The resting heart rate the zones count from (Karvonen); 0 for a share
  /// of the maximum.
  final int restHr;

  @override
  Widget build(BuildContext context) {
    final rest = restHr;
    final l = context.l10n;
    final muted = context.tokens.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var z = 5; z >= 1; z--)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 22,
                  decoration: BoxDecoration(color: hrZoneColors[z], borderRadius: BorderRadius.circular(3)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Z$z ${zoneName(context, z)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  switch (zoneRange(z, maxHr, rest)) {
                    (final a, _) when z == 5 => '≥ $a bpm',
                    (final a, final b) => '$a–$b bpm',
                  },
                  style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Text(
          rest > 0 ? l.zones_from_reserve(rest, maxHr) : l.zones_from_max(maxHr),
          style: TextStyle(fontSize: 12, color: muted),
        ),
      ],
    );
  }
}
