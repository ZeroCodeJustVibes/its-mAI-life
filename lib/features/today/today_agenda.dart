// its mAI life: today's events and tasks on Today.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/agenda/data/agenda.dart';
import 'package:its_mai_life/features/agenda/state/agenda_controller.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/todos/data/todo.dart';
import 'package:its_mai_life/features/todos/state/todos_controller.dart';
import 'package:its_mai_life/features/weather/weather_widgets.dart';

class TodayAgenda extends StatelessWidget {
  const TodayAgenda({super.key, this.embedded = false});

  /// Shown inside the day's progress card: no card or heading of its own.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final agenda = context.watch<AgendaController>();
    final todos = context.watch<TodosController>();
    final today = AppClock.today();
    final now = DateTime.now();
    final events = agenda.eventsOn(today);
    final tasks = agenda.dueToday(now);
    final local = [
      for (final t in todos.all)
        if (!t.done && t.due != null && !t.due!.isAfter(today)) t,
    ];
    if (!agenda.isSetUp && local.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 12, color: context.tokens.muted);

    Widget badge(String text, Color color) => agendaBadge(text, color);

    final rows = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!embedded) Row(
              children: [
                Icon(LucideIcons.calendarDays, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  l.today_agenda,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                const WeatherChip(),
              ],
            ),
            if (events.isEmpty && tasks.isEmpty && local.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(l.today_nothing, style: muted),
              ),
            for (final e in events) _EventRow(event: e),
            for (final t in tasks)
              AgendaTaskRow(
                title: t.title,
                subtitle: t.due == null
                    ? null
                    : t.allDay
                    ? null
                    : formatMinuteOfDay(
                        context,
                        t.due!.hour * 60 + t.due!.minute,
                      ),
                done: t.done,
                badges: [
                  if (t.isOverdue(now))
                    badge(l.today_overdue, scheme.error)
                  else if (agenda.isUrgent(t, now))
                    badge(l.today_urgent, Colors.orange),
                ],
                onChanged: (v) => agenda.setDone(
                  t,
                  v,
                  habits: context.read<HabitsController>(),
                ),
              ),
            for (final t in local)
              AgendaTaskRow(
                title: t.title,
                subtitle: t.time == null
                    ? null
                    : formatMinuteOfDay(
                        context,
                        t.time!.hour * 60 + t.time!.minute,
                      ),
                done: false,
                badges: [
                  if (t.due!.isBefore(today))
                    badge(l.today_overdue, scheme.error)
                  else if (t.priority == TodoPriority.high)
                    badge(l.today_urgent, Colors.orange),
                ],
                onChanged: (_) => todos.toggle(t.id),
              ),
          ],
        );
    if (embedded) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.4)),
            const SizedBox(height: 4),
            rows,
          ],
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: rows,
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});

  final CalendarEvent event;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final e = event;
    final time = e.allDay
        ? l.today_all_day
        : '${formatMinuteOfDay(context, e.start.hour * 60 + e.start.minute)}–${formatMinuteOfDay(context, e.end.hour * 60 + e.end.minute)}';
    final past = !e.allDay && e.end.isBefore(DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Opacity(
        opacity: past ? 0.5 : 1,
        child: Row(
          children: [
            Container(
              width: 4,
              height: 30,
              decoration: BoxDecoration(
                color: e.color == null
                    ? Theme.of(context).colorScheme.primary
                    : Color(e.color!),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    [time, if (e.location.isNotEmpty) e.location].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: context.tokens.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AgendaTaskRow extends StatelessWidget {
  const AgendaTaskRow({
    super.key,
    required this.title,
    required this.done,
    required this.onChanged,
    this.subtitle,
    this.badges = const [],
  });

  final String title;
  final String? subtitle;
  final bool done;
  final List<Widget> badges;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!done),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Checkbox(value: done, onChanged: (v) => onChanged(v ?? false)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            decoration: done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                      ...badges,
                    ],
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 12,
                        color: context.tokens.muted,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget agendaBadge(String text, Color color) => Container(
  margin: const EdgeInsets.only(left: 6),
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
  decoration: BoxDecoration(
    color: color.withValues(alpha: 0.14),
    borderRadius: BorderRadius.circular(8),
  ),
  child: Text(
    text,
    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
  ),
);
