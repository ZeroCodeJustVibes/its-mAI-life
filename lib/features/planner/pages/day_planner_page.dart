// its mAI life: the day planner tab. Yesterday to a week ahead; each day laid
// out from getting up to going to bed: calendar events (fixed), working
// hours, the workout and the open tasks fitted into the gaps. Past days show
// what happened instead.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart' show formatMinuteOfDay;
import 'package:its_mai_life/features/agenda/state/agenda_controller.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/planner/data/ai_ideas.dart';
import 'package:its_mai_life/features/planner/data/day_planner.dart';
import 'package:its_mai_life/features/weather/weather.dart';
import 'package:its_mai_life/features/planner/data/time_perception.dart';
import 'package:its_mai_life/features/planner/pages/planner_settings_page.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout_plan.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/pages/workout_hub_page.dart' show intensityName;
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/training_goal_names.dart';
import 'package:its_mai_life/features/todos/data/todo.dart';
import 'package:its_mai_life/features/todos/state/todos_controller.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/data/work_log.dart';
import 'package:its_mai_life/features/trackers/widgets/recovery_card.dart';

Color planColor(PlanKind k) => switch (k) {
  PlanKind.wake || PlanKind.routine => const Color(0xFFFFD60A),
  PlanKind.event => const Color(0xFF0A84FF),
  PlanKind.work => const Color(0xFF64748B),
  PlanKind.workout => const Color(0xFF30D158),
  PlanKind.task => const Color(0xFFFF9F0A),
  PlanKind.windDown || PlanKind.bed => const Color(0xFFBF5AF2),
  PlanKind.travel || PlanKind.commute => const Color(0xFF8E8E93),
  PlanKind.shower => const Color(0xFF64D2FF),
  PlanKind.stop => const Color(0xFF5E5CE6),
  PlanKind.first => const Color(0xFFFFD60A),
  PlanKind.evening => const Color(0xFFFF6482),
};

IconData planIcon(PlanKind k) => switch (k) {
  PlanKind.wake => LucideIcons.sunrise,
  PlanKind.routine => LucideIcons.coffee,
  PlanKind.event => LucideIcons.calendar,
  PlanKind.work => LucideIcons.briefcase,
  PlanKind.workout => LucideIcons.dumbbell,
  PlanKind.task => LucideIcons.squareCheck,
  PlanKind.windDown => LucideIcons.moonStar,
  PlanKind.bed => LucideIcons.bedDouble,
  PlanKind.travel || PlanKind.commute => LucideIcons.carFront,
  PlanKind.shower => LucideIcons.showerHead,
  PlanKind.stop => LucideIcons.refreshCw,
  PlanKind.first => LucideIcons.sparkles,
  PlanKind.evening => LucideIcons.penLine,
};

/// A DAVx5 task's priority (1 highest … 9 lowest, 0 none) on the planner's
/// 0–3 scale.
int davPriority(int p) => p == 0
    ? 0
    : p <= 3
    ? 3
    : p <= 6
    ? 2
    : 1;

int todoPriority(TodoPriority p) => switch (p) {
  TodoPriority.none => 0,
  TodoPriority.low => 1,
  TodoPriority.medium => 2,
  TodoPriority.high => 3,
};

class DayPlannerPage extends StatefulWidget {
  const DayPlannerPage({super.key});

  @override
  State<DayPlannerPage> createState() => _DayPlannerPageState();
}

class _DayPlannerPageState extends State<DayPlannerPage> {
  late DateTime _day = AppClock.today();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Today's plan moves on with the clock.
    _tick = Timer.periodic(const Duration(minutes: 5), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.read<AgendaController>().refresh());
    });
    // A wake time, a day off or a setting changed, or last night came in:
    // the day is worked out again.
    PlannerPrefs.revision.addListener(_redo);
    SleepNights.revision.addListener(_redo);
  }

  void _redo() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tick?.cancel();
    PlannerPrefs.revision.removeListener(_redo);
    SleepNights.revision.removeListener(_redo);
    super.dispose();
  }

  int _minuteOf(DateTime t, DateTime day) {
    final m = t.difference(day.atMidnight).inMinutes;
    return m.clamp(0, 1440 + 360);
  }

  /// The workout plan of this week, as the Workout tab works it out.
  WorkoutPlan _workoutPlan(BuildContext context, DateTime today) {
    final controller = context.read<WorkoutsController>();
    final profile = context.read<ProfileController>().profile;
    final habit = context.read<HabitsController>().habits.where(WorkoutsController.isWorkoutHabit).firstOrNull;
    final goal = habit != null && habit.interval == HabitInterval.weekly
        ? habit.targetFrequency
        : profile.weeklyWorkouts;
    final maxHr = maxHrFor(profile, controller.workouts, today);
    final restHr = restingHrFor(profile);
    final series = WorkoutSeriesStore.all();
    final since = today.addDays(-35);
    return WorkoutPlan.of(
      today: today,
      workouts: [
        for (final w in controller.workouts)
          if (!w.start.isBefore(since)) w,
      ],
      loads: {
        for (final w in controller.workouts)
          if (!w.start.isBefore(since)) w.id: workoutLoad(w, series[w.id], maxHr, restHr: restHr),
      },
      goal: goal,
      recovery: recoveryOn(context, today)?.level,
      cutoffHour: AppClock.cutoffHour,
      since: controller.prefs.loadSince,
      goals: controller.prefs.goals,
      maxHr: maxHr,
    );
  }

  /// The plan of [day]: worked out for today and the days ahead, what
  /// happened for the days before.
  DayPlan _planOf(BuildContext context, DateTime day) {
    final l = context.l10n;
    final today = AppClock.today();
    final profile = context.watch<ProfileController>().profile;
    final agenda = context.watch<AgendaController>();
    final todos = context.watch<TodosController>();
    final habits = context.watch<HabitsController>().habits;
    final workouts = context.watch<WorkoutsController>().workouts;
    final wakeOf = PlannerPrefs.wakeFor(
      day,
      profile.wakeMinute,
      sleepEnd: day == today ? SleepNights.on(today)?.end : null,
    );
    final wake = wakeOf.minute;
    final bed = profile.bedtimeMinute;
    final events = agenda.eventsOn(day);
    final timed = [
      for (final e in events)
        if (!e.allDay)
          (start: _minuteOf(e.start, day), end: _minuteOf(e.end, day), title: e.title, lead: e.reminder ?? 0),
    ];
    final allDay = [
      for (final e in events)
        if (e.allDay) e.title,
    ];
    final workHabit = habits.where((h) => h.special == 'work' && !h.isArchived).firstOrNull;

    if (day.isBefore(today)) {
      // What happened: events, work, workouts and the tasks ticked off.
      final items = <PlanItem>[
        for (final e in timed)
          PlanItem(kind: PlanKind.event, start: e.start, minutes: math.max(5, e.end - e.start), title: e.title),
        for (final s in WorkLog.all())
          if (s.start.atMidnight == day)
            PlanItem(
              kind: PlanKind.work,
              start: _minuteOf(s.start, day),
              minutes: s.minutesOn(day, DateTime.now()),
              title: '',
              done: true,
            ),
        for (final w in workouts)
          if (w.start.atMidnight == day)
            PlanItem(
              kind: PlanKind.workout,
              start: _minuteOf(w.start, day),
              minutes: w.duration.inMinutes,
              title: w.title.isNotEmpty ? w.title : sportLabel(context, w.sport),
              done: true,
            ),
        for (final t in todos.all)
          if (t.done && t.doneAt != null && t.doneAt!.atMidnight == day)
            PlanItem(
              kind: PlanKind.task,
              start: _minuteOf(t.doneAt!, day),
              minutes: 0,
              title: t.text.split('\n').first,
              done: true,
            ),
        for (final t in agenda.doneTasks)
          if (t.completed != null && t.completed!.atMidnight == day)
            PlanItem(kind: PlanKind.task, start: _minuteOf(t.completed!, day), minutes: 0, title: t.title, done: true),
      ]..sort((a, b) => a.start.compareTo(b.start));
      return DayPlan(items: items, allDay: allDay);
    }

    // Work: from the check-in when there was one today, else as set.
    ({int start, int minutes, int commute})? work;
    if (workHabit != null && workHabit.isScheduledOn(day) && !PlannerPrefs.isOffDay(day)) {
      final usual = PlannerPrefs.workHours(workHabit.goalOn(day).round());
      final checkedIn = day == today
          ? WorkLog.all()
                .where((s) => s.start.atMidnight == day)
                .map((s) => s.start)
                .fold<DateTime?>(
                  null,
                  (a, b) => a == null || b.isBefore(a) ? b : a,
                )
          : null;
      work = (
        start: checkedIn == null ? usual.start : _minuteOf(checkedIn, day),
        minutes: usual.minutes,
        commute: checkedIn == null ? PlannerPrefs.commute : 0,
      );
    }

    // The workout: today's suggestion, or what the week plans for the day;
    // none when it is done already.
    ({String title, int minutes, int shower})? workout;
    final doneToday = workouts.where((w) => w.start.atMidnight == day).toList();
    final plan = _workoutPlan(context, today);
    if (doneToday.isEmpty) {
      if (day == today) {
        final s = plan.today;
        if (s.intensity case Intensity.easy || Intensity.moderate || Intensity.hard) {
          workout = (
            title: s.session != null
                ? sessionName(context, s.session!.kind)
                : l.plan_title(intensityName(context, s.intensity), sportLabel(context, s.sport)),
            minutes: ((s.minutes.$1 + s.minutes.$2) / 2).round(),
            shower: PlannerPrefs.shower,
          );
        }
      } else {
        final planned = plan.week.where((d) => d.day == day).firstOrNull?.planned;
        if (planned case Intensity.easy || Intensity.moderate || Intensity.hard) {
          workout = (
            title: l.plan_title(intensityName(context, planned!), sportLabel(context, plan.today.sport)),
            minutes: switch (planned) {
              Intensity.easy => 40,
              Intensity.hard => 50,
              _ => 60,
            },
            shower: PlannerPrefs.shower,
          );
        }
      }
    }

    // Open tasks: due this day, and for today also those overdue or with no
    // date at all.
    bool wanted(DateTime? due) =>
        due == null ? day == today : due.atMidnight == day || (day == today && due.isBefore(day));
    final tasks = <PlanTask>[
      for (final t in todos.all)
        if (!t.done && wanted(t.due))
          PlanTask(
            id: t.id,
            title: t.text.split('\n').first,
            minutes: t.estimate ?? 30,
            priority: todoPriority(t.priority),
            due: t.due,
            at: t.due != null && t.due!.atMidnight == day ? t.minutes : null,
          ),
      for (final t in agenda.openTasks)
        if (wanted(t.due)) PlanTask(id: 'dav-${t.id}', title: t.title, priority: davPriority(t.priority), due: t.due),
    ];

    final items = planDay(
      day: day,
      wake: wake,
      bed: bed,
      events: timed,
      allDay: allDay,
      work: work,
      workout: workout,
      tasks: tasks,
      maxTasks: work != null ? PlannerPrefs.maxTasksWork : PlannerPrefs.maxTasksFree,
      now: day == today ? _minuteOf(DateTime.now(), day) : null,
    );
    return DayPlan(
      items: [
        for (final i in items.items)
          i.kind == PlanKind.wake
              ? PlanItem(kind: PlanKind.wake, start: i.start, minutes: 0, title: wakeOf.source.name)
              : i,
        for (final w in doneToday)
          PlanItem(
            kind: PlanKind.workout,
            start: _minuteOf(w.start, day),
            minutes: w.duration.inMinutes,
            title: w.title.isNotEmpty ? w.title : sportLabel(context, w.sport),
            done: true,
          ),
      ]..sort((a, b) => a.start.compareTo(b.start)),
      allDay: items.allDay,
      unplanned: items.unplanned,
      freeMinutes: items.freeMinutes,
    );
  }

  /// Whether the work tracker has [day] as a work day.
  bool _workScheduled(BuildContext context, DateTime day) =>
      context.read<HabitsController>().habits.any((h) => h.special == 'work' && !h.isArchived && h.isScheduledOn(day));

  /// Asks the AI model for the day's first-time idea once, when it is on and
  /// the day has a free hour; the plan shows it as soon as it is there.
  void _askAi(DayPlan plan, DateTime today) {
    if (!AiIdeas.on || !TimeLayerStore.enabled || _day.isBefore(today)) return;
    if (TimeLayerStore.aiIdea(_day) != null) return;
    final gaps = [
      for (final g in plan.gaps)
        if (g.$2 - g.$1 >= 60) g,
    ]..sort((a, b) => (b.$2 - b.$1).compareTo(a.$2 - a.$1));
    if (gaps.isEmpty) return;
    final day = _day;
    final weather = day == today ? Weather.cached : null;
    final goals = context.read<WorkoutsController>().prefs.goals;
    final language = Localizations.localeOf(context).languageCode;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final got = await AiIdeas.fetchFor(
        day,
        language: language,
        minutes: gaps.first.$2 - gaps.first.$1,
        startMinute: gaps.first.$1,
        place: Weather.on ? Weather.place?.name : null,
        weather: weather == null
            ? null
            : '${weatherKind(weather.code).name}, ${weather.temp.round()} °C, rain ${weather.rainPct}%',
        goals: [for (final g in goals) g.name],
      );
      if (got && mounted) setState(() {});
    });
  }

  /// The plan's entries with the layer's suggestions in between, in time
  /// order: (entry, its twist) or (null, a stop, first time or evening).
  List<(PlanItem?, TimeSuggestion?)> _merged(DayPlan plan, List<TimeSuggestion> ideas) {
    final twists = {
      for (final s in ideas)
        if (s.forItem != null) s.forItem!: s,
    };
    final loose = [
      for (final s in ideas)
        if (s.forItem == null) s,
    ]..sort((a, b) => a.at.compareTo(b.at));
    final out = <(PlanItem?, TimeSuggestion?)>[];
    var j = 0;
    for (final item in plan.items) {
      while (j < loose.length && loose[j].at <= item.start && item.kind != PlanKind.wake) {
        out.add((null, loose[j++]));
      }
      out.add((item, twists[item]));
    }
    while (j < loose.length) {
      out.add((null, loose[j++]));
    }
    return out;
  }

  Future<void> _pickWake(int current) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (t == null) return;
    await PlannerPrefs.setWake(_day, t.hour * 60 + t.minute);
    if (mounted) setState(() {});
  }

  Future<void> _settings() async {
    await AppNavigator.push(const PlannerSettingsPage());
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final today = AppClock.today();
    final plan = _planOf(context, _day);
    final past = _day.isBefore(today);
    final now = DateTime.now().difference(today).inMinutes;
    // The time-perception layer: worked out for today and the days ahead;
    // a past day keeps only its evening note.
    final ideas = past
        ? [
            if (TimeLayerStore.enabled && TimeLayerStore.note(_day).isNotEmpty)
              const TimeSuggestion(
                slot: 'evening',
                idea: TimeIdea('e', TwistCategory.senses, '', ''),
                kind: PlanKind.evening,
                at: 24 * 60,
              ),
          ]
        : timeSuggestions(_day, plan, now: _day == today ? now : null);
    _askAi(plan, today);
    final tasks = plan.items.where((i) => i.kind == PlanKind.task && !i.done).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.planner_title),
        actions: [
          IconButton(
            tooltip: l.planner_work_start,
            icon: const Icon(LucideIcons.briefcase),
            onPressed: _settings,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => context.read<AgendaController>().refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 120),
          children: [
            _WeekStrip(day: _day, onPick: (d) => setState(() => _day = d)),
            const SizedBox(height: 8),
            if (!past && _workScheduled(context, _day))
              SwitchListTile(
                key: const ValueKey('planner-workday'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                secondary: const Icon(LucideIcons.briefcase, size: 20),
                title: Text(l.planner_workday),
                subtitle: Text(PlannerPrefs.isOffDay(_day) ? l.planner_day_off : l.planner_workday_sub),
                value: !PlannerPrefs.isOffDay(_day),
                onChanged: (v) => PlannerPrefs.setOffDay(_day, !v),
              ),
            if (TimeLayerStore.enabled && !_day.isAfter(today)) _TimeFactor(day: _day),
            if (!past)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(
                  plan.unplanned.isEmpty
                      ? l.planner_summary(tasks, plan.freeMinutes ~/ 60, plan.freeMinutes % 60)
                      : l.planner_summary_left(tasks, plan.unplanned.length),
                  style: TextStyle(fontSize: 13, color: muted),
                ),
              ),
            if (plan.allDay.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in plan.allDay)
                        Chip(avatar: const Icon(LucideIcons.calendar, size: 16), label: Text(t)),
                    ],
                  ),
                ),
              ),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: plan.items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(l.planner_nothing, style: TextStyle(color: muted)),
                      )
                    : Column(
                        children: [
                          for (final entry in _merged(plan, ideas))
                            switch (entry) {
                              (final PlanItem item, final twist) => Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _Row(
                                    item: item,
                                    now: _day == today && item.start <= now && now < math.max(item.end, item.start + 1),
                                    past: _day == today && item.end < now && item.kind != PlanKind.bed,
                                    onTap: item.kind == PlanKind.wake && !past ? () => _pickWake(item.start) : null,
                                  ),
                                  if (twist != null) _IdeaCard(day: _day, s: twist, onChanged: () => setState(() {})),
                                ],
                              ),
                              (null, final TimeSuggestion s) => _IdeaCard(
                                day: _day,
                                s: s,
                                onChanged: () => setState(() {}),
                              ),
                              _ => const SizedBox.shrink(),
                            },
                        ],
                      ),
              ),
            ),
            if (plan.unplanned.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(l.planner_unplanned, style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      for (final t in plan.unplanned)
                        Text(
                          '${'!' * t.priority}${t.priority > 0 ? ' ' : ''}${t.title} · ${t.minutes} min',
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Text(l.planner_help, style: TextStyle(fontSize: 12, color: muted)),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.day, required this.onPick});

  final DateTime day;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final today = AppClock.today();
    final locale = Localizations.localeOf(context).toString();
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        for (var i = -1; i <= 6; i++)
          Expanded(
            child: GestureDetector(
              key: ValueKey('planner-day-$i'),
              onTap: () => onPick(today.addDays(i)),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: today.addDays(i) == day ? scheme.primary : scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      DateFormat.E(locale).format(today.addDays(i)),
                      style: TextStyle(
                        fontSize: 11,
                        color: today.addDays(i) == day ? scheme.onPrimary : context.tokens.muted,
                      ),
                    ),
                    Text(
                      '${today.addDays(i).day}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: today.addDays(i) == day ? scheme.onPrimary : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.now, required this.past, this.onTap});

  final PlanItem item;
  final bool now;
  final bool past;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final color = planColor(item.kind);
    String clock(int m) => formatMinuteOfDay(context, m % 1440);
    final title = switch (item.kind) {
      PlanKind.wake => switch (item.title) {
        'slept' => l.planner_wake_slept,
        'set' => l.planner_wake_set,
        _ => l.planner_wake,
      },
      PlanKind.routine => l.planner_routine,
      PlanKind.work => l.planner_work,
      PlanKind.commute => l.planner_commute_item,
      PlanKind.shower => l.planner_shower,
      PlanKind.travel => l.planner_travel(item.title),
      PlanKind.windDown => l.planner_wind_down,
      PlanKind.bed => l.planner_bed,
      _ => item.title,
    };
    final time = item.minutes > 0 ? '${clock(item.start)}–${clock(item.end)}' : clock(item.start);
    return InkWell(
      onTap: onTap,
      child: Opacity(
        opacity: past || item.done ? 0.55 : 1,
        child: Container(
          color: now ? color.withValues(alpha: 0.10) : null,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            children: [
              SizedBox(
                width: 92,
                child: Text(
                  time,
                  style: TextStyle(fontSize: 12, color: muted, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              Container(
                width: 4,
                height: item.minutes >= 60 ? 40 : 28,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 10),
              Icon(planIcon(item.kind), size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  [if (item.priority >= 3) '!', title].join(' '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: item.kind == PlanKind.event || item.kind == PlanKind.workout ? FontWeight.w700 : null,
                    decoration: item.done && item.kind == PlanKind.task ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (item.done) Icon(LucideIcons.check, size: 16, color: muted),
              if (onTap != null) Icon(LucideIcons.pencil, size: 15, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The day's time factor: how many new moments it holds.
class _TimeFactor extends StatelessWidget {
  const _TimeFactor({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final n = timeFactor(day);
    final color = planColor(PlanKind.stop);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        children: [
          Icon(LucideIcons.hourglass, size: 16, color: color),
          const SizedBox(width: 6),
          Text(l.time_factor, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          for (var i = 0; i < 5; i++)
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(right: 3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < n ? color : color.withValues(alpha: 0.18),
              ),
            ),
          const SizedBox(width: 4),
          Text('$n', style: TextStyle(fontSize: 13, color: context.tokens.muted)),
        ],
      ),
    );
  }
}

/// A suggestion of the time-perception layer, set apart from the plan's
/// own entries: 🔄 a stop, ⚡ a twist, 🌟 a first time, ✍️ the evening.
class _IdeaCard extends StatefulWidget {
  const _IdeaCard({required this.day, required this.s, required this.onChanged});

  final DateTime day;
  final TimeSuggestion s;
  final VoidCallback onChanged;

  @override
  State<_IdeaCard> createState() => _IdeaCardState();
}

class _IdeaCardState extends State<_IdeaCard> {
  late final _note = TextEditingController(text: TimeLayerStore.note(widget.day));

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _answer(String? a) async {
    await TimeLayerStore.setAnswer(widget.day, widget.s.slot, a);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final s = widget.s;
    final lang = Localizations.localeOf(context).languageCode;
    final answer = TimeLayerStore.answer(widget.day, s.slot);
    final today = AppClock.today();
    final twist = s.forItem != null;
    // Declined: it folds away; the twist's entry stays as it was.
    if (answer == 'no' && s.kind != PlanKind.evening) return const SizedBox.shrink();
    final (emoji, label, color) = switch (s.kind) {
      PlanKind.stop => ('🔄', l.time_stop, planColor(PlanKind.stop)),
      PlanKind.first => ('🌟', l.time_first, planColor(PlanKind.first)),
      PlanKind.evening => ('✍️', l.time_evening, planColor(PlanKind.evening)),
      _ => ('⚡', l.time_twist, const Color(0xFFFF9F0A)),
    };
    final yes = answer == 'yes';
    return Container(
      key: ValueKey('idea-${s.slot}'),
      margin: EdgeInsets.fromLTRB(twist ? 116 : 14, 2, 14, 6),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: yes ? 0.2 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: yes ? 0.8 : 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(emoji),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  s.kind == PlanKind.evening ? label : '$label · ${formatMinuteOfDay(context, s.at % 1440)}',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color),
                ),
              ),
              if (yes) Icon(LucideIcons.check, size: 16, color: color),
            ],
          ),
          if (s.kind == PlanKind.evening) ...[
            const SizedBox(height: 4),
            Text(l.time_evening_q, style: const TextStyle(fontSize: 13.5)),
            if (widget.day == today)
              TextField(
                key: const ValueKey('evening-note'),
                controller: _note,
                maxLines: 2,
                minLines: 1,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(hintText: l.time_evening_hint, isDense: true),
                onSubmitted: (v) async {
                  await TimeLayerStore.setNote(widget.day, v);
                  widget.onChanged();
                },
                onTapOutside: (_) async {
                  if (_note.text.trim() != TimeLayerStore.note(widget.day)) {
                    await TimeLayerStore.setNote(widget.day, _note.text);
                    widget.onChanged();
                  }
                  if (context.mounted) FocusScope.of(context).unfocus();
                },
              )
            else if (TimeLayerStore.note(widget.day).isNotEmpty)
              Text('„${TimeLayerStore.note(widget.day)}“', style: TextStyle(fontSize: 13, color: muted))
            else
              Text(l.time_evening_later, style: TextStyle(fontSize: 12, color: muted)),
          ] else ...[
            const SizedBox(height: 2),
            Text(s.idea.text(lang), style: const TextStyle(fontSize: 13.5)),
            if (widget.day == today || twist || s.kind == PlanKind.first)
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 4,
                  children: [
                    if (yes)
                      TextButton(onPressed: () => _answer(null), child: Text(l.time_undo))
                    else ...[
                      TextButton(
                        key: ValueKey('idea-no-${s.slot}'),
                        onPressed: () => _answer('no'),
                        child: Text(twist ? l.time_keep_normal : l.time_skip),
                      ),
                      FilledButton.tonal(
                        key: ValueKey('idea-yes-${s.slot}'),
                        onPressed: () => _answer('yes'),
                        child: Text(
                          twist
                              ? l.time_take_twist
                              : s.kind == PlanKind.stop
                              ? l.time_done
                              : l.time_take,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
