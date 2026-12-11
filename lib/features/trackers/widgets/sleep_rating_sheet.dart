// its mAI life: rate a night with the same faces as scale habits.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/widgets/scale_faces.dart';
import 'package:its_mai_life/features/trackers/data/sleep_rating.dart';

/// Asks how the night that ended on [day] felt and keeps the answer.
Future<void> rateSleep(BuildContext context, DateTime day) async {
  final current = sleepRatings.on(day) ?? 0;
  final picked = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              sheet.l10n.sleep_rate_title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              sheet.l10n.sleep_rate_sub,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: sheet.tokens.muted),
            ),
            const SizedBox(height: 18),
            ScaleFaceRow(selected: current, onPick: (level) => Navigator.of(sheet).pop(level)),
          ],
        ),
      ),
    ),
  );
  if (picked == null || picked < 1) return;
  await sleepRatings.save({day.dayKey: picked});
}
