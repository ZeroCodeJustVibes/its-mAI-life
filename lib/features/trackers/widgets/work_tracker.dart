// its mAI life: the work time tracker: check in and out on its card, a
// daily (or weekly) goal, and a page with hours per day, weeks, overtime
// and every session to fix by hand.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/features/planner/pages/planner_settings_page.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart' show formatDuration, formatMinuteOfDay, pickMinuteOfDay;
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/trackers/data/work_log.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';

/// The default goal: eight hours a day.
const workDefaultMinutes = 480.0;

double workGoal(Habit habit) => habit.perDayTarget > 0 ? habit.perDayTarget : workDefaultMinutes;

String workHours(int minutes) => formatDuration(Duration(minutes: minutes));

String _time(BuildContext context, DateTime t) => formatMinuteOfDay(context, t.hour * 60 + t.minute);

/// The goal for the week [day] is in: the period goal for a weekly goal,
/// else the daily goal on each scheduled day.
double workWeekGoal(Habit habit, DateTime day) {
  if (habit.goalPeriod == GoalPeriod.week) return workGoal(habit);
  final start = day.atMidnight.startOfWeek(Habit.weekStart);
  var days = 0;
  for (var i = 0; i < 7; i++) {
    if (habit.isScheduledOn(start.addDays(i))) days++;
  }
  return workGoal(habit) * days;
}

/// Writes the worked minutes of [days] into every work tracker, so its
/// calendar and goal see them.
Future<void> syncWorkDays(HabitsController habits, Iterable<DateTime> days) async {
  final trackers = [
    for (final h in habits.habits)
      if (h.special == 'work') h,
  ];
  if (trackers.isEmpty) return;
  final now = DateTime.now();
  final all = WorkLog.all();
  for (final d in {for (final d in days) d.atMidnight}) {
    final minutes = all.fold(0, (a, s) => a + s.minutesOn(d, now));
    for (final h in trackers) {
      await habits.setProgress(h.id, d, minutes.toDouble());
    }
  }
}

/// Checks in, or out when you are checked in.
Future<void> toggleWork(BuildContext context) async {
  final habits = context.read<HabitsController>();
  final open = WorkLog.current;
  if (open == null) {
    final s = await WorkLog.checkIn();
    if (s != null) await syncWorkDays(habits, [s.start]);
    return;
  }
  final done = await WorkLog.checkOut();
  if (done != null) await syncWorkDays(habits, done.days(DateTime.now()));
}

/// Adds a session by hand, or changes [session].
Future<void> editWorkSession(BuildContext context, {WorkSession? session}) async {
  final habits = context.read<HabitsController>();
  final now = DateTime.now();
  final result = await showDialog<WorkSession>(
    context: context,
    builder: (_) => _SessionDialog(session: session, now: now),
  );
  if (result == null) return;
  await WorkLog.save(result);
  await syncWorkDays(habits, {...result.days(now), ...?session?.days(now)});
}

class _SessionDialog extends StatefulWidget {
  const _SessionDialog({required this.session, required this.now});

  final WorkSession? session;
  final DateTime now;

  @override
  State<_SessionDialog> createState() => _SessionDialogState();
}

class _SessionDialogState extends State<_SessionDialog> {
  late DateTime _day;
  late int _from;
  late int? _to;

  @override
  void initState() {
    super.initState();
    final s = widget.session;
    _day = (s?.start ?? widget.now).atMidnight;
    _from = s == null ? 9 * 60 : s.start.hour * 60 + s.start.minute;
    _to = s == null ? 17 * 60 : s.end?.difference(_day).inMinutes;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final to = _to;
    final minutes = to == null ? null : to - _from;
    final valid = minutes == null || minutes > 0;
    return AlertDialog(
      title: Text(widget.session == null ? l.work_add : l.work_edit),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.calendarDays),
            title: Text(DateFormat.yMMMEd(locale).format(_day)),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _day,
                firstDate: DateTime(2000),
                lastDate: widget.now,
              );
              if (d != null) setState(() => _day = d.atMidnight);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.logIn),
            title: Text(l.work_in),
            trailing: Text(formatMinuteOfDay(context, _from)),
            onTap: () async {
              final m = await pickMinuteOfDay(context, _from);
              if (m != null) setState(() => _from = m);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.logOut),
            title: Text(l.work_out),
            trailing: Text(
              to == null ? l.work_running : '${formatMinuteOfDay(context, to)}${to >= 24 * 60 ? ' (+1)' : ''}',
            ),
            onTap: () async {
              final m = await pickMinuteOfDay(context, (to ?? _from + 60) % (24 * 60));
              if (m == null) return;
              // An end before the start is the next morning: a night shift.
              setState(() => _to = m <= _from ? m + 24 * 60 : m);
            },
          ),
          if (minutes != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                valid ? workHours(minutes) : l.work_end_before_start,
                style: TextStyle(fontWeight: FontWeight.w700, color: valid ? null : const Color(0xFFFF453A)),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(
          onPressed: !valid
              ? null
              : () => Navigator.pop(
                  context,
                  WorkSession(
                    id: widget.session?.id ?? WorkLog.newId(),
                    start: _day.add(Duration(minutes: _from)),
                    end: to == null ? null : _day.add(Duration(minutes: to)),
                  ),
                ),
          child: Text(l.save),
        ),
      ],
    );
  }
}

/// Rebuilds every [every] while you are checked in, so times count up.
class _Ticker extends StatefulWidget {
  const _Ticker({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_Ticker> createState() => _TickerState();
}

class _TickerState extends State<_Ticker> {
  Timer? _timer;

  void _update() {
    final open = WorkLog.current != null;
    if (open && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    } else if (!open) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: WorkLog.revision,
    builder: (context, _, _) {
      _update();
      return widget.builder(context);
    },
  );
}

class WorkCard extends StatelessWidget {
  const WorkCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) => _Ticker(builder: (context) => _build(context));

  Widget _build(BuildContext context) {
    final l = context.l10n;
    final h = context.watch<HabitsController>().byId(habit.id) ?? habit;
    final color = h.color;
    final muted = context.tokens.muted;
    final now = DateTime.now();
    final today = AppClock.today();
    final all = WorkLog.all();
    final open = WorkLog.current;
    final byDay = WorkLog.byDay(all, now);
    final todayMin = byDay[today.dayKey] ?? 0;
    final goal = workGoal(h);
    final weekStart = today.startOfWeek(Habit.weekStart);
    var week = 0;
    for (var i = 0; i < 7; i++) {
      week += byDay[weekStart.addDays(i).dayKey] ?? 0;
    }
    final weekGoal = workWeekGoal(h, today);
    final weekly = h.goalPeriod == GoalPeriod.week;
    final shown = weekly ? week : todayMin;
    final target = weekly ? weekGoal : goal;
    final sessionsToday = [
      for (final s in all)
        if (s.minutesOn(today, now) > 0 || (s.open && !s.start.isAfter(now))) s,
    ];
    final long = open != null && now.difference(open.start).inHours >= 12;

    return SpecialCard(
      habit: h,
      icon: LucideIcons.briefcase,
      title: h.name,
      subtitle: shown == 0 && open == null
          ? l.work_none_today
          : l.work_of_goal(workHours(shown), workHours(target.round())),
      progress: target <= 0 ? null : (shown / target).clamp(0, 1).toDouble(),
      onOpen: () => AppNavigator.push(WorkTrackerPage(habitId: h.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: open != null ? const Color(0xFF30D158) : muted.withValues(alpha: 0.5),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  open != null
                      ? l.work_in_since(_time(context, open.start), workHours(open.minutes(now)))
                      : sessionsToday.isNotEmpty
                      ? l.work_out_at(_time(context, sessionsToday.last.endOr(now)))
                      : l.work_not_in,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            weekly
                ? l.work_today_line(workHours(todayMin), workHours(goal.round()))
                : l.work_week_line(workHours(week), workHours(weekGoal.round())),
            style: TextStyle(fontSize: 12.5, color: muted),
          ),
          if (long) ...[
            const SizedBox(height: 4),
            Text(l.work_long, style: const TextStyle(fontSize: 12.5, color: Color(0xFFFF9500))),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: FilledButton.icon(
                  key: const ValueKey('work-toggle'),
                  style: FilledButton.styleFrom(
                    backgroundColor: open != null ? const Color(0xFFFF453A) : color,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => toggleWork(context),
                  icon: Icon(open != null ? LucideIcons.logOut : LucideIcons.logIn, size: 18),
                  label: Text(open != null ? l.work_check_out : l.work_check_in),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  onPressed: () => editWorkSession(context),
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: Text(l.work_add_short, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The work tracker in full.
class WorkTrackerPage extends StatefulWidget {
  const WorkTrackerPage({super.key, required this.habitId});

  final String habitId;

  @override
  State<WorkTrackerPage> createState() => _WorkTrackerPageState();
}

class _WorkTrackerPageState extends State<WorkTrackerPage> {
  TrackerRange _range = TrackerRange.month;
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final habit = context.watch<HabitsController>().byId(widget.habitId);
    if (habit == null) return const Scaffold();
    return _Ticker(builder: (context) => _build(context, habit));
  }

  Widget _build(BuildContext context, Habit habit) {
    final l = context.l10n;
    final color = habit.color;
    final muted = context.tokens.muted;
    final locale = Localizations.localeOf(context).toString();
    final now = DateTime.now();
    final today = AppClock.today();
    final all = WorkLog.all();
    final byDay = WorkLog.byDay(all, now);
    final goal = workGoal(habit);
    final weekly = habit.goalPeriod == GoalPeriod.week;
    final limit = habit.atMost;
    final first = today.addDays(-(_range.days - 1));
    final values = [for (var i = 0; i < _range.days; i++) byDay[first.addDays(i).dayKey] ?? 0];
    final worked = values.where((v) => v > 0).length;
    final total = values.fold(0, (a, b) => a + b);
    // Overtime: what you worked past the goal on each scheduled day, less
    // what you were short; work on days off counts in full.
    var balance = 0.0;
    if (!weekly) {
      for (var i = 0; i < _range.days; i++) {
        final d = first.addDays(i);
        if (d == today && WorkLog.current == null && values[i] == 0) continue;
        balance += values[i] - (habit.isScheduledOn(d) && !d.isAfter(today) ? goal : 0);
      }
    }
    final weeks = <DateTime, int>{};
    for (var i = 0; i < values.length; i++) {
      final s = first.addDays(i).startOfWeek(Habit.weekStart);
      weeks[s] = (weeks[s] ?? 0) + values[i];
    }
    final weekStart = today.startOfWeek(Habit.weekStart);
    final thisWeek = weeks[weekStart] ?? 0;
    final starts = [
      for (final s in all)
        if (!s.start.isBefore(first)) s.start.hour * 60 + s.start.minute,
    ];
    final avgStart = starts.isEmpty ? null : starts.reduce((a, b) => a + b) ~/ starts.length;
    final shown = [
      for (final s in all)
        if (!s.endOr(now).isBefore(first)) s,
    ].reversed.toList();
    final selected = _selected != null && _selected! < values.length ? _selected : null;
    final maxWeek = weeks.values.fold(0, math.max);
    String signed(double m) => '${m < 0 ? '−' : '+'}${workHours(m.abs().round())}';

    return Scaffold(
      appBar: AppBar(
        title: Text(habit.name),
        actions: [
          IconButton(
            key: const ValueKey('work-settings'),
            tooltip: l.planner_settings,
            icon: const Icon(LucideIcons.settings2),
            onPressed: () => AppNavigator.push(const PlannerSettingsPage()),
          ),
          IconButton(
            tooltip: l.tracker_habit_details,
            icon: const Icon(LucideIcons.calendarDays),
            onPressed: () => AppNavigator.push(HabitDetailsPage(habitId: habit.id)),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: color,
        foregroundColor: Colors.white,
        onPressed: () => editWorkSession(context),
        icon: const Icon(LucideIcons.plus),
        label: Text(l.work_add),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        children: [
          TrackerStats(
            children: [
              TrackerStat(
                value: workHours(thisWeek),
                label: l.work_this_week,
                color: color,
                strong: true,
              ),
              TrackerStat(
                value: worked == 0 ? '–' : workHours(total ~/ worked),
                label: l.work_avg_day,
                color: color,
              ),
              TrackerStat(
                value: weekly ? '$worked' : signed(balance),
                label: weekly ? l.work_days : l.work_overtime,
                color: color,
              ),
              TrackerStat(
                value: avgStart == null ? '–' : formatMinuteOfDay(context, avgStart),
                label: l.work_avg_start,
                color: color,
              ),
            ],
          ),
          const SizedBox(height: 12),
          WorkCard(habit: habit),
          Center(
            child: TrackerRangePicker(
              value: _range,
              onChanged: (r) => setState(() {
                _range = r;
                _selected = null;
              }),
            ),
          ),
          const SizedBox(height: 12),
          TrackerSection(
            title: l.work_chart,
            subtitle: selected != null
                ? '${DateFormat.MMMEd(locale).format(first.addDays(selected))}: ${workHours(values[selected])}'
                : weekly
                ? l.work_goal_week(workHours(goal.round()))
                : l.work_goal_day(workHours(goal.round())),
            child: worked == 0
                ? SizedBox(
                    height: 80,
                    child: Center(
                      child: Text(l.work_none, style: TextStyle(color: muted)),
                    ),
                  )
                : GoalBarChart(
                    values: [for (final v in values) v > 0 ? v / 60 : null],
                    firstDay: first,
                    color: color,
                    goal: weekly ? 0 : goal / 60,
                    goalLabel: weekly ? '' : workHours(goal.round()),
                    overIsBad: limit,
                    selected: selected,
                    onSelect: (i) => setState(() => _selected = i == _selected ? null : i),
                    label: (v) => v.toStringAsFixed(v < 10 ? 1 : 0),
                  ),
          ),
          if (worked > 0)
            TrackerSection(
              title: l.work_by_week,
              child: Column(
                children: [
                  for (final e in weeks.entries.toList().reversed)
                    _WeekRow(
                      label: l.drink_week_of(DateFormat.MMMd(locale).format(e.key)),
                      value: workHours(e.value),
                      goal: workWeekGoal(habit, e.key),
                      minutes: e.value,
                      share: maxWeek <= 0 ? 0 : e.value / maxWeek,
                      color: color,
                      limit: limit,
                    ),
                ],
              ),
            ),
          if (shown.isNotEmpty)
            TrackerSection(
              title: l.work_sessions,
              child: Column(
                children: [
                  for (final s in shown.take(80))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(
                        s.open ? LucideIcons.timer : LucideIcons.briefcase,
                        color: s.open ? const Color(0xFF30D158) : color,
                        size: 20,
                      ),
                      title: Text(
                        '${_time(context, s.start)} – ${s.open ? l.work_running : _time(context, s.end!)}'
                        '${!s.open && s.end!.atMidnight != s.start.atMidnight ? ' (+1)' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(DateFormat.MMMEd(locale).format(s.start)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(workHours(s.minutes(now)), style: const TextStyle(fontWeight: FontWeight.w700)),
                          IconButton(
                            tooltip: l.delete,
                            icon: Icon(LucideIcons.trash2, size: 18, color: muted),
                            onPressed: () async {
                              final habits = context.read<HabitsController>();
                              await WorkLog.remove(s.id);
                              await syncWorkDays(habits, s.days(now));
                            },
                          ),
                        ],
                      ),
                      onTap: () => editWorkSession(context, session: s),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.label,
    required this.value,
    required this.goal,
    required this.minutes,
    required this.share,
    required this.color,
    required this.limit,
  });

  final String label;
  final String value;
  final double goal;
  final int minutes;
  final double share;
  final Color color;
  final bool limit;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    final met = goal > 0 && (limit ? minutes <= goal : minutes >= goal);
    final bad = goal > 0 && limit && minutes > goal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              if (met) const Icon(LucideIcons.circleCheck, size: 14, color: Color(0xFF30D158)),
              const SizedBox(width: 6),
              Text(
                goal > 0 ? '$value / ${workHours(goal.round())}' : value,
                style: TextStyle(fontSize: 12.5, color: bad ? const Color(0xFFFF453A) : muted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: share.clamp(0, 1).toDouble(),
              minHeight: 6,
              color: bad ? const Color(0xFFFF453A) : color,
              backgroundColor: color.withValues(alpha: 0.12),
            ),
          ),
        ],
      ),
    );
  }
}
