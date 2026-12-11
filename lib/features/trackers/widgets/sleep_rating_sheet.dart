// its mAI life: rate a night with a face.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/trackers/data/sleep_rating.dart';

/// The name of rating [r], 1 to 5.
String sleepRatingName(BuildContext context, int r) {
  final l = context.l10n;
  return switch (r) {
    1 => l.sleep_face_1,
    2 => l.sleep_face_2,
    3 => l.sleep_face_3,
    4 => l.sleep_face_4,
    _ => l.sleep_face_5,
  };
}

/// Asks how the night that ended on [day] felt and keeps the answer.
Future<void> rateSleep(BuildContext context, DateTime day) async {
  final current = sleepRatings.on(day);
  final picked = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final l = context.l10n;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.sleep_rate_title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                l.sleep_rate_sub,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: context.tokens.muted),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  for (var r = 1; r <= 5; r++)
                    Expanded(
                      child: InkWell(
                        key: ValueKey('sleep-face-$r'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.pop(context, r),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: r == current ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.14) : null,
                          ),
                          child: Column(
                            children: [
                              Text(sleepRatingFaces[r - 1], style: const TextStyle(fontSize: 32)),
                              const SizedBox(height: 4),
                              Text(
                                sleepRatingName(context, r),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: context.tokens.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  if (picked == null) return;
  await sleepRatings.save({day.dayKey: picked});
}
