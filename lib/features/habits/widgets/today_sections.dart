// its mAI life: Today's sections (every day / when it happens) and groups.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';

typedef TodayLayout = ({List<Habit> habits, Map<int, Widget> breaks});

/// Orders [habits] into the daily section first, then the occasional one,
/// and gives the header to show before each group's first habit. Within a
/// section the incoming order is kept; with [byCategory] habits are also
/// grouped by category, in [categories] order, uncategorised last.
TodayLayout todayLayout(
  BuildContext context,
  List<Habit> habits, {
  required bool sections,
  required bool byCategory,
  List<String> categories = const [],
}) {
  if (!sections && !byCategory) return (habits: habits, breaks: const {});
  final l = context.l10n;
  String sectionOf(Habit h) => !sections
      ? ''
      : h.todaySection == HabitSection.occasional
      ? l.today_head_occasional
      : l.today_head_daily;
  String groupOf(Habit h) => !byCategory
      ? ''
      : h.category.isEmpty
      ? l.today_group_none
      : h.category;
  int rank(String group) {
    if (group == l.today_group_none) return 1 << 20;
    final i = categories.indexOf(group);
    return i < 0 ? 1 << 19 : i;
  }

  final index = {for (var i = 0; i < habits.length; i++) habits[i].id: i};
  int sectionRank(Habit h) =>
      sections && h.todaySection == HabitSection.occasional ? 1 : 0;
  final ordered = [...habits]
    ..sort((a, b) {
      final s = sectionRank(a).compareTo(sectionRank(b));
      if (s != 0) return s;
      final g = rank(groupOf(a)).compareTo(rank(groupOf(b)));
      if (g != 0) return g;
      final n = groupOf(a).compareTo(groupOf(b));
      if (n != 0) return n;
      return index[a.id]!.compareTo(index[b.id]!);
    });

  final distinctSections = {for (final h in ordered) sectionOf(h)};
  final showSections = sections && distinctSections.length > 1;
  final breaks = <int, Widget>{};
  String? lastSection;
  String? lastGroup;
  for (var i = 0; i < ordered.length; i++) {
    final section = sectionOf(ordered[i]);
    final group = groupOf(ordered[i]);
    final newSection = section != lastSection;
    if (newSection) lastGroup = null;
    final title = showSections && newSection ? section : null;
    final sub = byCategory && group != lastGroup ? group : null;
    if (title != null || sub != null) {
      breaks[i] = TodaySectionHeader(title: title, group: sub);
    }
    lastSection = section;
    lastGroup = group;
  }
  return (habits: ordered, breaks: breaks);
}

class TodaySectionHeader extends StatelessWidget {
  const TodaySectionHeader({super.key, this.title, this.group});

  final String? title;
  final String? group;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Semantics(
              header: true,
              child: Text(
                title!.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          if (group != null)
            Padding(
              padding: EdgeInsets.only(top: title == null ? 0 : 6),
              child: Text(
                group!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
