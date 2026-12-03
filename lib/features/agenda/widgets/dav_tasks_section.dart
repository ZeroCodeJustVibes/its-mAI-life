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

  /// Whether task lists are picked, so the section shows (even when they
  /// have nothing open, so a picked list never seems to vanish).
  static bool hasTasks(AgendaController agenda) => agenda.hasTasks;

  @override
  State<DavTasksSection> createState() => _DavTasksSectionState();
}

class _DavTasksSectionState extends State<DavTasksSection> {
  final _folded = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final agenda = context.read<AgendaController>();
      if (agenda.hasTasks) {
        agenda.refresh(habits: context.read<HabitsController>());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final agenda = context.watch<AgendaController>();
    if (!DavTasksSection.hasTasks(agenda)) return const SizedBox.shrink();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final scheme = Theme.of(context).colorScheme;
    final muted = context.tokens.muted;

    // One group per picked list, in the order they were picked. Tasks of a
    // list DAVx5 names differently now still show, under that name.
    final byList = <String, List<DavTask>>{
      for (final p in agenda.lists) p.title: [],
    };
    for (final t in agenda.openTasks) {
      final title = agenda.listTitle(t.list);
      (byList[title.isEmpty ? l.dav_tasks_section : title] ??= []).add(t);
    }
    int byDue(DavTask a, DavTask b) {
      final c = (a.due ?? DateTime(9999)).compareTo(b.due ?? DateTime(9999));
      if (c != 0) return c;
      int p(DavTask t) => t.priority == 0 ? 10 : t.priority;
      return p(a).compareTo(p(b));
    }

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

    /// Parents first, each followed by its subtasks (indented). A subtask
    /// whose parent is not open in this list shows on its own.
    List<(DavTask, int)> nested(List<DavTask> tasks) {
      final ids = {for (final t in tasks) t.id};
      final children = <int, List<DavTask>>{};
      final top = <DavTask>[];
      for (final t in tasks) {
        final p = t.parent;
        if (p != null && p != t.id && ids.contains(p)) {
          (children[p] ??= []).add(t);
        } else {
          top.add(t);
        }
      }
      final out = <(DavTask, int)>[];
      final seen = <int>{};
      void add(DavTask t, int depth) {
        if (!seen.add(t.id)) return;
        out.add((t, depth));
        for (final c in children[t.id] ?? const <DavTask>[]) {
          add(c, depth + 1 > 3 ? 3 : depth + 1);
        }
      }

      for (final t in top) {
        add(t, 0);
      }
      return out;
    }

    Widget list(String title, List<DavTask> tasks) {
      tasks.sort(byDue);
      final folded = _folded.contains(title);
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () => setState(
                  () => folded ? _folded.remove(title) : _folded.add(title),
                ),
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
                          '$title (${tasks.length})',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        'DAVx5',
                        style: TextStyle(fontSize: 11, color: muted),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        folded ? LucideIcons.chevronDown : LucideIcons.chevronUp,
                        size: 18,
                        color: muted,
                      ),
                    ],
                  ),
                ),
              ),
              if (!folded && tasks.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 6),
                  child: Text(
                    agenda.refreshedAt == null
                        ? l.dav_tasks_loading
                        : l.dav_tasks_empty,
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                ),
              if (!folded)
                for (final (t, depth) in nested(tasks))
                  Padding(
                    padding: EdgeInsets.only(left: 28.0 * depth),
                    child: AgendaTaskRow(
                      title: t.title,
                      subtitle: when(t),
                      done: false,
                      badges: [
                        if (t.isOverdue(now))
                          agendaBadge(l.today_overdue, scheme.error)
                        else if (t.isDueOn(today))
                          agendaBadge(l.dav_tasks_today, scheme.primary)
                        else if (agenda.isUrgent(t, now))
                          agendaBadge(l.today_urgent, Colors.orange),
                      ],
                      onChanged: (v) => agenda.setDone(
                        t,
                        v,
                        habits: context.read<HabitsController>(),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: title, value: tasks) in byList.entries)
          list(title, tasks),
      ],
    );
  }
}
