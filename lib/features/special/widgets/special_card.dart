// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/settings/state/settings_controller.dart';

typedef SpecialMenuEntry = (IconData icon, String label, VoidCallback onTap);

/// The shell of a smart habit card (Workout, Sleep): header with the habit's
/// colour, an optional progress bar and the card's own content.
class SpecialCard extends StatelessWidget {
  const SpecialCard({
    super.key,
    required this.habit,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.progress,
    this.menu = const [],
  });

  final Habit habit;
  final IconData icon;
  final String title;
  final String subtitle;
  final double? progress;
  final List<SpecialMenuEntry> menu;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final color = habit.color;
    final radius = settings.isExpressStyle ? 28.0 : 20.0;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: settings.isNeonStyle
          ? null
          : RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 19, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              context.l10n.special_card_badge,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: color,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<int>(
                  icon: const Icon(LucideIcons.ellipsisVertical, size: 18),
                  onSelected: (i) => i < menu.length
                      ? menu[i].$3()
                      : AppNavigator.push(HabitDetailsPage(habitId: habit.id)),
                  itemBuilder: (context) => [
                    for (var i = 0; i < menu.length; i++)
                      PopupMenuItem(
                        value: i,
                        child: Row(
                          children: [
                            Icon(menu[i].$1, size: 18),
                            const SizedBox(width: 10),
                            Text(menu[i].$2),
                          ],
                        ),
                      ),
                    PopupMenuItem(
                      value: menu.length,
                      child: Row(
                        children: [
                          const Icon(LucideIcons.chartColumn, size: 18),
                          const SizedBox(width: 10),
                          Text(context.l10n.statistics),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (progress != null) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 6,
                    color: color,
                    backgroundColor: color.withValues(alpha: 0.14),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}
