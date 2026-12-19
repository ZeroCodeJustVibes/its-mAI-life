// its mAI life: start-of-day and end-of-day cards. They stay pinned on top
// of Today until the user ticks them off.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/features/planner/data/day_planner.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/agenda/state/agenda_controller.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/todos/state/todos_controller.dart';

class DayCardsController extends ChangeNotifier {
  DayCardsController() {
    reload();
    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => notifyListeners(),
    );
  }

  static const storeKey = 'lifeDayCards';

  bool _start = true;
  bool _end = true;
  int _endMinute = 20 * 60;
  String _startAck = '';
  String _endAck = '';
  Timer? _timer;

  bool get startEnabled => _start;
  bool get endEnabled => _end;
  int get endMinute => _endMinute;

  void reload() {
    final m = LocalStore.settingMap(storeKey);
    _start = m['start'] as bool? ?? true;
    _end = m['end'] as bool? ?? true;
    _endMinute = (m['endMinute'] as num?)?.toInt() ?? 20 * 60;
    _startAck = '${m['startAck'] ?? ''}';
    _endAck = '${m['endAck'] ?? ''}';
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    await LocalStore.writeSetting(storeKey, {
      'start': _start,
      'end': _end,
      'endMinute': _endMinute,
      'startAck': _startAck,
      'endAck': _endAck,
    });
  }

  Future<void> setStart(bool v) async {
    _start = v;
    await _save();
  }

  Future<void> setEnd(bool v) async {
    _end = v;
    await _save();
  }

  Future<void> setEndMinute(int v) async {
    _endMinute = v;
    await _save();
  }

  static int _minuteOf(DateTime t) => t.hour * 60 + t.minute;

  /// From the wake-up time until ticked off, but not once the end-of-day
  /// card has taken over.
  bool showStart(DateTime now, int wakeMinute) {
    final day = AppClock.today().dayKey;
    final minute = _minuteOf(now);
    return _start &&
        _startAck != day &&
        minute >= wakeMinute &&
        !(_end && minute >= _endMinute);
  }

  bool showEnd(DateTime now) =>
      _end &&
      _endAck != AppClock.today().dayKey &&
      _minuteOf(now) >= _endMinute;

  Future<void> ackStart() async {
    _startAck = AppClock.today().dayKey;
    await _save();
  }

  Future<void> ackEnd() async {
    _endAck = AppClock.today().dayKey;
    await _save();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Pinned cards for the top of Today.
class DayCards extends StatelessWidget {
  const DayCards({super.key});

  @override
  Widget build(BuildContext context) {
    final cards = context.watch<DayCardsController>();
    final wake = context.select<ProfileController, int>(
      (p) => p.profile.wakeMinute,
    );
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cards.showEnd(now)) const _EndOfDay(),
        if (cards.showStart(now, wake)) const _StartOfDay(),
      ],
    );
  }
}

class _Shell extends StatelessWidget {
  const _Shell({
    required this.icon,
    required this.title,
    required this.children,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: scheme.primaryContainer.withValues(alpha: 0.55),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Icon(LucideIcons.pin, size: 14, color: context.tokens.muted),
              ],
            ),
            const SizedBox(height: 8),
            ...children,
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(LucideIcons.check, size: 18),
                label: Text(action),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StartOfDay extends StatelessWidget {
  const _StartOfDay();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final today = AppClock.today();
    final now = DateTime.now();
    final habits = context.watch<HabitsController>().habits;
    final agenda = context.watch<AgendaController>();
    final todos = context.watch<TodosController>();
    final events = agenda.eventsOn(today);
    final local = [
      for (final t in todos.dueOn(today))
        if (!t.done) t,
    ];
    final tasks = agenda.dueToday(now).length + local.length;
    final due = habits
        .where((h) => h.isScheduledOn(today) && h.kind != HabitKind.negative)
        .length;
    final next = [
      for (final e in events)
        if (!e.allDay && e.start.isAfter(now)) e,
    ];
    return _Shell(
      icon: LucideIcons.sunrise,
      title: l.day_start_title,
      action: l.day_start_ok,
      onAction: () => context.read<DayCardsController>().ackStart(),
      children: [
        Text(l.day_start_body(events.length, tasks, due)),
        if (next.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            l.day_start_first(
              '${formatMinuteOfDay(context, next.first.start.hour * 60 + next.first.start.minute)} ${next.first.title}',
            ),
            style: TextStyle(color: context.tokens.muted),
          ),
        ],
        _WakeRow(day: today, label: l.planner_wake_today),
        const _AskedHabits(when: DayCardAsk.start),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// The habits set to be asked in this card ("Ask in the day card"), to tick
/// off right here.
class _AskedHabits extends StatelessWidget {
  const _AskedHabits({required this.when});

  final DayCardAsk when;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final today = AppClock.today();
    final controller = context.watch<HabitsController>();
    final asked = [
      for (final h in controller.habits)
        if (h.askIn == when && !h.isArchived && h.isScheduledOn(today)) h,
    ];
    if (asked.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(
          when == DayCardAsk.start ? l.day_start_habits : l.day_end_open,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        for (final h in asked) _AskedTile(habit: h, controller: controller),
      ],
    );
  }
}

class _AskedTile extends StatelessWidget {
  const _AskedTile({required this.habit, required this.controller});

  final Habit habit;
  final HabitsController controller;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final today = AppClock.today();
    final h = habit;
    final negative = h.kind == HabitKind.negative;
    final amount = h.kind == HabitKind.quantitative;
    final count = h.completions[today.dayKey]?.count ?? 0;
    final value = negative ? h.isRelapseOn(today) : h.isCompletedOn(today);
    return CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: value,
      title: Text(h.name),
      subtitle: negative
          ? Text(l.day_card_slipped)
          : amount
          ? Text(
              '${h.amountText(count)} / ${h.amountText(h.goalOn(today))} ${h.unitLabel}',
            )
          : null,
      secondary: amount
          ? IconButton(
              tooltip: l.a11y_increase,
              icon: const Icon(LucideIcons.plus, size: 18),
              onPressed: () => controller.setProgress(
                h.id,
                today,
                count + h.incrementAmount,
              ),
            )
          : null,
      onChanged: (_) => amount
          ? controller.setProgress(h.id, today, value ? 0 : h.goalOn(today))
          : controller.toggle(h.id, today),
    );
  }
}

class _EndOfDay extends StatelessWidget {
  const _EndOfDay();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final today = AppClock.today();
    final tomorrow = today.addDays(1);
    final controller = context.watch<HabitsController>();
    final agenda = context.watch<AgendaController>();
    final todos = context.watch<TodosController>();
    final asked = controller.habits.any(
      (h) => h.askIn == DayCardAsk.end && h.isScheduledOn(today),
    );
    final events = agenda.eventsOn(tomorrow);
    final tasks = [
      for (final t in agenda.dueOn(tomorrow)) t.title,
      for (final t in todos.dueOn(tomorrow))
        if (!t.done) t.title,
    ];
    final muted = TextStyle(color: context.tokens.muted, fontSize: 13);
    return _Shell(
      icon: LucideIcons.sunset,
      title: l.day_end_title,
      action: l.day_end_ok,
      onAction: () => context.read<DayCardsController>().ackEnd(),
      children: [
        if (asked) const _AskedHabits(when: DayCardAsk.end),
        const SizedBox(height: 8),
        Text(
          l.day_end_tomorrow,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if (events.isEmpty && tasks.isEmpty)
          Text(l.day_end_tomorrow_none, style: muted),
        for (final e in events)
          Text(
            '${e.allDay ? l.today_all_day : formatMinuteOfDay(context, e.start.hour * 60 + e.start.minute)}  ${e.title}',
            style: muted,
          ),
        for (final t in tasks) Text('☐  $t', style: muted),
        _WakeRow(day: tomorrow, label: l.planner_wake_tomorrow),
        const SizedBox(height: 4),
      ],
    );
  }
}


/// When to get up on [day], for the day planner; a tap sets it.
class _WakeRow extends StatefulWidget {
  const _WakeRow({required this.day, required this.label});

  final DateTime day;
  final String label;

  @override
  State<_WakeRow> createState() => _WakeRowState();
}

class _WakeRowState extends State<_WakeRow> {
  @override
  Widget build(BuildContext context) {
    final wake = PlannerPrefs.wakeOn(widget.day) ?? context.watch<ProfileController>().profile.wakeMinute;
    return ListTile(
      key: ValueKey('wake-${widget.day.dayKey}'),
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: const Icon(LucideIcons.alarmClock, size: 20),
      title: Text(widget.label),
      trailing: Text(formatMinuteOfDay(context, wake), style: const TextStyle(fontWeight: FontWeight.w800)),
      onTap: () async {
        final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: wake ~/ 60, minute: wake % 60));
        if (t == null) return;
        await PlannerPrefs.setWake(widget.day, t.hour * 60 + t.minute);
        if (mounted) setState(() {});
      },
    );
  }
}
