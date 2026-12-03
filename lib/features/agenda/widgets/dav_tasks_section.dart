// its mAI life: DAVx5 tasks on the To-Dos tab.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/agenda/data/agenda.dart';
import 'package:its_mai_life/features/agenda/state/agenda_controller.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/today/today_agenda.dart';

/// Open tasks from the picked DAVx5 lists, grouped by when they are due.
/// Ticking one off writes it back to the task app.
class DavTasksSection extends StatefulWidget {
  const DavTasksSection({super.key});

  /// Whether the section has anything to show.
  static bool hasTasks(AgendaController agenda) =>
      agenda.hasTasks && agenda.openTasks.isNotEmpty;

  @override
  State<DavTasksSection> createState() => _DavTasksSectionState();
}

class _DavTasksSectionState extends State<DavTasksSection> {
  bool _folded = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final agenda = context.watch<AgendaController>();
    if (!DavTasksSection.hasTasks(agenda)) return const SizedBox.shrink();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final groups = <String, List<DavTask>>{
      l.today_overdue: [],
      l.dav_tasks_today: [],
      l.dav_tasks_upcoming: [],
      l.dav_tasks_no_date: [],
    };
    final tasks = [...agenda.openTasks]
      ..sort((a, b) {
        final da = a.due ?? DateTime(9999);
        final db = b.due ?? DateTime(9999);
        final c = da.compareTo(db);
        return c != 0
            ? c
            : (a.priority == 0 ? 10 : a.priority).compareTo(
                b.priority == 0 ? 10 : b.priority,
              );
      });
    for (final t in tasks) {
      final key = t.isOverdue(now)
          ? l.today_overdue
          : t.due == null
          ? l.dav_tasks_no_date
          : t.isDueOn(today)
          ? l.dav_tasks_today
          : l.dav_tasks_upcoming;
      groups[key]!.add(t);
    }
    final scheme = Theme.of(context).colorScheme;
    final muted = context.tokens.muted;

    String? when(DavTask t) {
      final d = t.due;
      if (d == null) return null;
      final day = DateTime(d.year, d.month, d.day);
      final date = day == today
          ? null
          : DateFormat.MMMEd(
              Localizations.localeOf(context).toString(),
            ).format(d);
      final time = t.allDay
          ? null
          : formatMinuteOfDay(context, d.hour * 60 + d.minute);
      final parts = [?date, ?time];
      return parts.isEmpty ? null : parts.join(' · ');
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => setState(() => _folded = !_folded),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.listChecks,
                      size: 18,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${l.dav_tasks_section} (${tasks.length})',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Icon(
                      _folded ? LucideIcons.chevronDown : LucideIcons.chevronUp,
                      size: 18,
                      color: muted,
                    ),
                  ],
                ),
              ),
            ),
            if (!_folded)
              for (final MapEntry(key: label, value: list) in groups.entries)
                if (list.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 2, left: 4),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: label == l.today_overdue ? scheme.error : muted,
                      ),
                    ),
                  ),
                  for (final t in list)
                    AgendaTaskRow(
                      title: t.title,
                      subtitle: when(t),
                      done: false,
                      badges: [
                        if (!t.isOverdue(now) && agenda.isUrgent(t, now))
                          agendaBadge(l.today_urgent, Colors.orange),
                      ],
                      onChanged: (v) => agenda.setDone(
                        t,
                        v,
                        habits: context.read<HabitsController>(),
                      ),
                    ),
                ],
          ],
        ),
      ),
    );
  }
}
