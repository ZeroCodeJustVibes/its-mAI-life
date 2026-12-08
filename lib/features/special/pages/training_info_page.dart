// its mAI life: how the numbers on the Workout tab are worked out.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';

class TrainingInfoPage extends StatelessWidget {
  const TrainingInfoPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final sections = [
      (LucideIcons.flame, l.tinfo_load_t, l.tinfo_load_b),
      (LucideIcons.heartPulse, l.tinfo_zones_t, l.tinfo_zones_b),
      (LucideIcons.chartColumn, l.tinfo_ratio_t, l.tinfo_ratio_b),
      (LucideIcons.calendarClock, l.tinfo_start_t, l.tinfo_start_b),
      (LucideIcons.batteryCharging, l.tinfo_recovery_t, l.tinfo_recovery_b),
      (LucideIcons.lightbulb, l.tinfo_plan_t, l.tinfo_plan_b),
      (LucideIcons.timer, l.tinfo_pace_t, l.tinfo_pace_b),
      (LucideIcons.mountain, l.tinfo_climb_t, l.tinfo_climb_b),
      (LucideIcons.watch, l.tinfo_hr_t, l.tinfo_hr_b),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l.tinfo_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          for (final (icon, title, body) in sections)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 20, color: const Color(0xFFFF6D00)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(body, style: const TextStyle(fontSize: 13.5, height: 1.35)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              l.tinfo_note,
              style: TextStyle(fontSize: 12, color: context.tokens.muted),
            ),
          ),
        ],
      ),
    );
  }
}
