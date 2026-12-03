// its mAI life: the smart "Finish tasks" card on Today.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/home_shell.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/agenda/pages/agenda_page.dart';
import 'package:its_mai_life/features/agenda/state/agenda_controller.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/todos/state/todos_controller.dart';

/// Counts the tasks finished today, from the To-Do tab and from DAVx5.
/// The count fills itself in; the card shows what is still open.
class TasksCard extends StatelessWidget {
  const TasksCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final agenda = context.watch<AgendaController>();
    final todos = context.watch<TodosController>();
    final today = AppClock.today();
    final now = DateTime.now();
    final done = habit.amountOn(today) ?? 0;
    final goal = habit.perDayTarget;

    final localOpen = [for (final t in todos.all) if (!t.done) t];
    final localDue = [
      for (final t in localOpen)
        if (t.due != null && !t.due!.isAfter(today)) t,
    ];
    final davDue = agenda.hasTasks ? agenda.dueToday(now) : const [];
    final davOpen = agenda.hasTasks ? agenda.openTasks.length : 0;
    final dueCount = localDue.length + davDue.length;
    final open = localOpen.length + davOpen;
    final muted = context.tokens.muted;

    return SpecialCard(
      habit: habit,
      icon: LucideIcons.listChecks,
      title: habit.name,
      subtitle: l.tasks_card_done(done.round(), goal.round()),
      progress: goal <= 0 ? null : (done / goal).clamp(0, 1).toDouble(),
      menu: [
        (
          LucideIcons.calendarSync,
          l.agenda_title,
          () => AppNavigator.push(const AgendaPage()),
        ),
      ],
      child: Row(
        children: [
          Expanded(
            child: Text(
              dueCount > 0
                  ? l.tasks_card_due(dueCount, open)
                  : l.tasks_card_open(open),
              style: TextStyle(fontSize: 13, color: muted),
            ),
          ),
          TextButton.icon(
            onPressed: HomeShell.showTodos,
            icon: const Icon(LucideIcons.arrowRight, size: 16),
            label: Text(l.tasks_card_open_todos),
          ),
        ],
      ),
    );
  }
}
