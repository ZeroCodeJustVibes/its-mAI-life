import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/utils/amount_format.dart';
import 'package:its_mai_life/features/habits/data/book_read.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/quant_progress.dart';
import 'package:its_mai_life/features/habits/data/reminder.dart';
import 'package:its_mai_life/features/habits/data/substep.dart';
import 'package:its_mai_life/features/habits/data/vacation.dart';

enum HabitInterval { daily, weekly, monthly, weekdays, everyXDays }

extension HabitIntervalLabel on HabitInterval {
  String get label => switch (this) {
        HabitInterval.daily => 'Daily',
        HabitInterval.weekly => 'Weekly',
        HabitInterval.monthly => 'Monthly',
        HabitInterval.weekdays => 'Days',
        HabitInterval.everyXDays => 'Interval',
      };

  String get unit => switch (this) {
        HabitInterval.daily => 'day',
        HabitInterval.weekly => 'week',
        HabitInterval.monthly => 'month',
        HabitInterval.weekdays => 'day',
        HabitInterval.everyXDays => 'day',
      };

  bool get isDaySpecific =>
      this == HabitInterval.weekdays || this == HabitInterval.everyXDays;
}

enum ScheduleUnit { days, weeks, months }

enum ComebackTone { gentle, chance, hard, avoid }

enum HabitKind { positive, negative, quantitative }

enum QuantKind { generic, water, reading, time, scale }

/// What an amount or quit goal is measured over.
enum GoalPeriod { day, week, month }

/// Where a habit sits on Today: [daily] habits are answered every day and
/// come first, [occasional] ones are logged when they happen. [auto] picks
/// from the habit's kind.
enum HabitSection { auto, daily, occasional }

/// Which pinned day card asks about the habit: none, "Start my day" or
/// "End my day".
enum DayCardAsk { none, start, end }

/// How a past day nobody answered counts: as missed (the default), as
/// skipped (it neither keeps nor breaks the streak), or as [Habit.unansweredValue].
enum Unanswered { missed, skipped, value }

/// What a streak counts: days, or whole weeks/months that met the rule.
enum StreakUnit { day, week, month }

class Habit {
  Habit({
    required this.id,
    required this.name,
    required this.color,
    required this.order,
    this.icon = 'target',
    this.category = '',
    this.description = '',
    this.perDayTarget = 1,
    this.completions = const {},
    this.interval = HabitInterval.daily,
    this.targetFrequency = 1,
    this.scheduleWeekdays = const [],
    this.scheduleEvery = 2,
    this.scheduleUnit = ScheduleUnit.days,
    this.reminders = const [],
    this.coverPath = '',
    this.coverClarity = 100,
    this.kind = HabitKind.positive,
    this.dailyCost = 0,
    this.trackSpent = false,
    this.cleanGoal = 0,
    this.totalGoal = 0,
    this.unitLabel = '',
    this.incrementAmount = 1,
    this.quantKind = QuantKind.generic,
    this.bookCoverPath = '',
    this.bookPages = 0,
    this.bookSince,
    this.bookSkip = 0,
    this.bookStart = 0,
    this.readsBefore = 0,
    this.pastReads = const [],
    this.soundUri = '',
    this.soundName = '',
    this.focusMinutes = 25,
    this.focusBreakMinutes = 0,
    this.focusOnly = false,
    this.tracking = false,
    this.healthSteps = false,
    this.todoLink = '',
    this.keepReminding = false,
    this.anyAmount = false,
    this.atMost = false,
    this.minimumAmount = 0,
    this.holdAmount = 0,
    this.stackAfter = '',
    this.special = '',
    this.goalPeriod = GoalPeriod.day,
    this.rollingWindow = false,
    this.allowance = 0,
    this.section = HabitSection.auto,
    this.askIn = DayCardAsk.none,
    this.unanswered = Unanswered.missed,
    this.unansweredValue = 0,
    this.anySteps = false,
    this.stepsNeeded = 1,
    this.difficulty = 0,
    this.startMinute = -1,
    this.durationMinutes = 0,
    this.moreTimes = const [],
    this.substeps = const [],
    this.vacations = const [],
    this.restDays = const [],
    this.pastRestDays = const {},
    this.missReasons = const {},
    this.failedDays = const {},
    this.pastGoals = const {},
    this.archivedAt,
    this.scheduleStart,
    this.fromLastDone = false,
    this.monthWeekday = false,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? AppClock.now();

  final String id;
  final String name;
  final String icon;
  final String category;
  final String description;
  final Color color;
  final int order;

  final double perDayTarget;
  final Map<String, Completion> completions;
  final HabitInterval interval;
  final int targetFrequency;

  final List<int> scheduleWeekdays;

  final int scheduleEvery;

  final ScheduleUnit scheduleUnit;

  int get scheduleSpanDays => switch (scheduleUnit) {
        ScheduleUnit.days => scheduleEvery,
        ScheduleUnit.weeks => scheduleEvery * 7,
        ScheduleUnit.months => scheduleEvery * 31,
      };

  final List<Reminder> reminders;

  bool isScheduledOn(DateTime date) {
    switch (interval) {
      case HabitInterval.weekdays:
        return scheduleWeekdays.contains(date.weekday);
      case HabitInterval.everyXDays:
        if (scheduleEvery <= 0) return false;
        final day = date.atMidnight;
        final start = (scheduleStart ?? createdAt).atMidnight;
        if (day.isBefore(start)) return false;
        if (fromLastDone) return _dueSinceLastDone(day, start);
        if (scheduleUnit == ScheduleUnit.months) {
          final months =
              (day.year - start.year) * 12 + day.month - start.month;
          if (months < 0 || months % scheduleEvery != 0) return false;
          if (monthWeekday) return _sameWeekdaySlot(day, start);
          final last = DateTime(day.year, day.month + 1, 0).day;
          return day.day == (start.day <= last ? start.day : last);
        }
        final diff = day.epochDay - start.epochDay;
        return diff % scheduleSpanDays == 0;
      case HabitInterval.daily:
      case HabitInterval.weekly:
      case HabitInterval.monthly:
        return true;
    }
  }

  bool _sameWeekdaySlot(DateTime day, DateTime start) {
    if (day.weekday != start.weekday) return false;
    final nth = (start.day - 1) ~/ 7;
    if (nth < 4) return (day.day - 1) ~/ 7 == nth;
    return day.day + 7 > DateTime(day.year, day.month + 1, 0).day;
  }

  bool isExpectedOn(DateTime date) {
    final day = date.atMidnight;
    final today = AppClock.today();
    if (interval != HabitInterval.everyXDays ||
        !fromLastDone ||
        scheduleEvery <= 0 ||
        !day.isAfter(today)) {
      return isScheduledOn(day);
    }
    final start = (scheduleStart ?? createdAt).atMidnight;
    if (day.isBefore(start)) return false;
    final last = _lastDoneBefore(day.epochDay);
    var due = last == null || last < start.epochDay
        ? start
        : _nextDueAfter(epochDayDate(last));
    if (due.isBefore(today)) due = today;
    for (var guard = 0; due.isBefore(day) && guard < 2000; guard++) {
      due = _nextDueAfter(due);
    }
    return due.epochDay == day.epochDay;
  }

  bool _dueSinceLastDone(DateTime day, DateTime start) {
    final last = _lastDoneBefore(day.epochDay);
    if (last == null || last < start.epochDay) return true;
    return !day.isBefore(_nextDueAfter(epochDayDate(last)));
  }

  int? _lastDoneBefore(int epochDay) {
    var low = 0;
    var high = _doneDays.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_doneDays[mid] < epochDay) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low == 0 ? null : _doneDays[low - 1];
  }

  DateTime _nextDueAfter(DateTime done) {
    if (scheduleUnit != ScheduleUnit.months) {
      return done.addDays(scheduleSpanDays);
    }
    final month = DateTime(done.year, done.month + scheduleEvery);
    final last = DateTime(month.year, month.month + 1, 0).day;
    return DateTime(month.year, month.month, math.min(done.day, last));
  }

  late final List<int> _doneDays = [
    for (final key in completions.keys)
      if (isCompletedOn(parseDayKey(key))) dayKeyEpoch(key),
  ]..sort();

  final String coverPath;
  final int coverClarity;
  final DateTime createdAt;

  final DateTime? scheduleStart;

  final bool fromLastDone;

  final bool monthWeekday;

  final HabitKind kind;
  final double dailyCost;

  final bool trackSpent;

  final int cleanGoal;

  final double totalGoal;

  final String unitLabel;
  final double incrementAmount;
  final QuantKind quantKind;

  final String bookCoverPath;

  final double bookPages;

  final DateTime? bookSince;

  final double bookSkip;

  final double bookStart;

  final int readsBefore;

  final List<BookRead> pastReads;

  bool get tracksBook =>
      kind == HabitKind.quantitative &&
      quantKind == QuantKind.reading &&
      bookPages > 0;

  late final BookProgress book = BookProgress.of(
    completions: completions.values,
    pages: bookPages,
    since: bookSince,
    skip: bookSkip,
    atPage: bookStart,
    before: readsBefore,
    past: pastReads,
  );

  List<BookRead> get finishedReads => tracksBook
      ? book.reads.where((read) => read.isFinished).toList()
      : pastReads;

  double get _readToday => completions[AppClock.today().dayKey]?.count ?? 0;

  Habit newBook(double pages) => copyWith(
        bookPages: pages,
        bookSince: AppClock.today(),
        bookSkip: _readToday,
        bookStart: 0,
        pastReads: finishedReads,
      );

  Habit atPage(double page) => copyWith(
        bookSince: AppClock.today(),
        bookSkip: _readToday,
        bookStart: page,
        pastReads: finishedReads,
      );

  Habit keepBook(Habit before) {
    if (!tracksBook || bookPages == before.bookPages) return this;
    if (before.bookPages <= 0 && !startedAt.isBefore(AppClock.today())) return this;
    return copyWith(
      bookSince: AppClock.today(),
      bookSkip: _readToday,
      bookStart: 0,
      pastReads: before.finishedReads,
    );
  }

  final String soundUri;
  final String soundName;

  final int focusMinutes;
  final int focusBreakMinutes;
  final bool focusOnly;

  final bool tracking;

  final bool healthSteps;

  bool get readsSteps => healthSteps && kind == HabitKind.quantitative;

  final String todoLink;

  List<String> get todoLinks =>
      todoLink.isEmpty ? const [] : todoLink.split(',');

  final bool keepReminding;

  final bool anyAmount;

  final bool atMost;

  /// The smallest amount that still keeps the day (a "bad day" version of the
  /// goal). 0 means off. Only for amount habits that count up to a goal.
  final double minimumAmount;

  /// What a long press on + adds at once. 0 keeps the repeating press.
  final double holdAmount;

  /// Id of the habit this one is stacked on ("after X, do this"). Empty when
  /// the habit stands alone.
  final String stackAfter;

  /// A habit with its own card and setup: 'workout', 'sleep', 'steps',
  /// 'heart'. Empty for an ordinary habit.
  final String special;

  /// Amount and quit habits can be measured per day, week or month. A week
  /// or month is the calendar one, or with [rollingWindow] the last 7 or 30
  /// days.
  final GoalPeriod goalPeriod;
  final bool rollingWindow;

  /// Quit habits: how many slips the period allows (0 = none).
  final int allowance;

  final HabitSection section;
  final DayCardAsk askIn;
  final Unanswered unanswered;
  final double unansweredValue;

  bool get hasMinimum =>
      kind == HabitKind.quantitative && !capsAmount && hasGoal &&
      minimumAmount > 0 && minimumAmount < perDayTarget;

  final bool anySteps;

  final int stepsNeeded;

  final int difficulty;

  static bool weighDifficulty = false;
  static int weekStart = DateTime.monday;
  static bool secondChances = false;
  static const chanceEvery = 30;
  static const chanceCap = 3;

  int get difficultyWeight => !weighDifficulty
      ? 2
      : switch (difficulty) {
          1 => 1,
          3 => 3,
          _ => 2,
        };

  bool silencesRemindersOn(DateTime date) =>
      !keepReminding &&
      kind != HabitKind.negative &&
      (isCompletedOn(date) || _periodMetOn(date));

  bool _periodMetOn(DateTime date) =>
      (interval == HabitInterval.weekly || interval == HabitInterval.monthly) &&
      !isPausedOn(date) &&
      (_periodDone[_periodOf(date.atMidnight)] ?? 0) >= targetFrequency;

  final int startMinute;
  final int durationMinutes;
  final List<(int, int)> moreTimes;

  static const dayMinutes = 24 * 60;

  bool get isPlanned => startMinute >= 0;

  List<(int, int)> get planTimes =>
      isPlanned ? [(startMinute, durationMinutes), ...moreTimes] : const [];

  int get endMinute =>
      (startMinute + durationMinutes).clamp(startMinute, dayMinutes);

  bool get isTimeAmount =>
      kind == HabitKind.quantitative && quantKind == QuantKind.time;

  bool get isScale =>
      kind == HabitKind.quantitative && quantKind == QuantKind.scale;

  String amountText(double value) => isTimeAmount
      ? formatMinutes(value)
      : isScale
          ? '${value.round()}/5'
          : formatAmount(value);

  bool get needsFocusSession =>
      focusOnly && (kind == HabitKind.positive || isTimeAmount) && substeps.isEmpty;

  bool blocksManualCheck(DateTime date, {bool fromFocus = false}) =>
      needsFocusSession && !fromFocus && (isTimeAmount || !isCompletedOn(date));

  final List<Substep> substeps;

  final List<VacationPeriod> vacations;

  final List<int> restDays;

  final Map<String, List<int>> pastRestDays;

  late final List<(int, List<int>)> _restSteps = [
    for (final entry in pastRestDays.entries) (dayKeyEpoch(entry.key), entry.value),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  List<int> _restDaysAt(int epochDay) {
    for (final (until, days) in _restSteps) {
      if (epochDay < until) return days;
    }
    return restDays;
  }

  Habit rememberRestDays(Habit before) {
    final old = before.restDays.toSet();
    if (old.length == restDays.toSet().length && old.containsAll(restDays)) {
      return this;
    }
    final today = AppClock.today();
    if (!startedAt.isBefore(today)) return this;
    final key = today.dayKey;
    if (pastRestDays.containsKey(key)) return this;
    return copyWith(pastRestDays: {...pastRestDays, key: before.restDays});
  }

  final Map<String, String> missReasons;

  /// Days marked as failed by hand (day keys). They count as missed even
  /// when unanswered days are skipped or filled in.
  final Set<String> failedDays;

  bool isFailedOn(DateTime date) => failedDays.contains(date.dayKey);

  final Map<String, double> pastGoals;

  late final List<(int, double)> _goalSteps = [
    for (final entry in pastGoals.entries) (dayKeyEpoch(entry.key), entry.value),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  double? _pastGoalAt(int epochDay) {
    for (final (until, goal) in _goalSteps) {
      if (epochDay < until) return goal;
    }
    return null;
  }

  double? pastGoalOn(DateTime date) =>
      pastGoals.isEmpty ? null : _pastGoalAt(date.epochDay);

  double goalOn(DateTime date) => pastGoalOn(date) ?? perDayTarget;

  double get _shownGoal => acceptsAnyAmount ? 0 : perDayTarget;

  Habit rememberGoal(Habit before) {
    if (kind != HabitKind.quantitative || before.kind != kind) {
      return pastGoals.isEmpty ? this : copyWith(pastGoals: const {});
    }
    final old = before._shownGoal;
    if (old == _shownGoal) return this;
    final today = AppClock.today();
    if (!startedAt.isBefore(today)) return this;
    final key = today.dayKey;
    if (pastGoals.containsKey(key)) return this;
    return copyWith(pastGoals: {...pastGoals, key: old});
  }

  final DateTime? archivedAt;

  bool get isArchived => archivedAt != null;

  bool get hasSubsteps => substeps.isNotEmpty;

  double get effectiveTarget =>
      hasSubsteps ? substeps.length.toDouble() : perDayTarget;

  bool isRestDay(DateTime date) =>
      _restDaysAt(date.epochDay).contains(date.weekday);

  bool ringsOnWeekday(int weekday) =>
      !restDays.contains(weekday) &&
      (interval != HabitInterval.weekdays ||
          scheduleWeekdays.isEmpty ||
          scheduleWeekdays.contains(weekday));

  bool isPausedOn(DateTime date) =>
      isRestDay(date) || vacations.any((v) => v.contains(date));

  bool isOffDay(DateTime date) => !isScheduledOn(date) || isPausedOn(date);

  bool get isOnVacation => vacations.any((v) => v.isOngoing);

  bool isVacationOn(DateTime date) =>
      isNeutralOn(date) && vacations.any((v) => v.contains(date));

  bool isNeutralOn(DateTime date) =>
      !date.atMidnight.isBefore(startedAt) &&
      !completions.containsKey(date.dayKey) &&
      (isPausedOn(date) || (_skipsUnanswered(date) && !isFailedOn(date)));

  bool _skipsUnanswered(DateTime date) =>
      unanswered == Unanswered.skipped &&
      kind != HabitKind.negative &&
      !hasPeriodGoal &&
      date.atMidnight.isBefore(AppClock.today());

  /// The amount a day counts with: what was logged or, for a past day
  /// nobody answered, [unansweredValue] when the habit says so.
  double? amountOn(DateTime date) {
    final entry = completions[date.dayKey];
    if (entry != null) return entry.count;
    if (isFailedOn(date)) return null;
    if (unanswered == Unanswered.value &&
        kind == HabitKind.quantitative &&
        date.atMidnight.isBefore(AppClock.today()) &&
        !date.atMidnight.isBefore(startedAt)) {
      return unansweredValue;
    }
    return null;
  }

  // ---- Goal periods --------------------------------------------------

  /// What an amount card shows for [date]: the period's total for a period
  /// goal, else the day's amount. A scale always shows the day's face.
  double shownAmount(DateTime date) => hasPeriodGoal && !isScale
      ? goalValue(date)
      : completions[date.dayKey]?.count ?? 0;

  /// Where the habit sits on Today: answered every day, or logged when it
  /// happens. Auto puts quits, tracking and stay-under period limits in the
  /// second group.
  HabitSection get todaySection {
    if (section != HabitSection.auto) return section;
    final occasional = kind == HabitKind.negative ||
        (tracking && !isScale) ||
        (capsAmount && hasPeriodGoal);
    return occasional ? HabitSection.occasional : HabitSection.daily;
  }

  /// Smart types that measure something rather than ask for a tick: they
  /// are trackers, shown apart and left out of the day's count.
  static const trackerTypes = {
    'sleep',
    'steps',
    'heart',
    'screen',
    'bp',
    'weight',
    'glucose',
    'temp',
    'symptoms',
    'medication',
    'meals',
    'rhythm',
    'allergy',
    'caffeine',
    'alcohol',
    'recovery',
    'work',
  };

  bool get isTracker => trackerTypes.contains(special);

  /// Kept out of the day's progress, streak rewards and recaps: habits
  /// that only track, and trackers.
  bool get logOnly => tracking || isTracker;

  bool get hasPeriodGoal =>
      goalPeriod != GoalPeriod.day &&
      (kind == HabitKind.quantitative || kind == HabitKind.negative);

  /// Limits (stay under, quit with an allowance) as opposed to targets.
  bool get _periodIsLimit => kind == HabitKind.negative || capsAmount;

  double get periodTarget =>
      kind == HabitKind.negative ? allowance.toDouble() : perDayTarget;

  /// First and last day of the goal period [date] falls in. A rolling
  /// window ends on [date].
  (DateTime, DateTime) goalWindow(DateTime date) {
    final day = date.atMidnight;
    if (rollingWindow) {
      return (day.addDays(goalPeriod == GoalPeriod.week ? -6 : -29), day);
    }
    if (goalPeriod == GoalPeriod.week) {
      final start = day.startOfWeek(weekStart);
      return (start, start.addDays(6));
    }
    return (
      DateTime(day.year, day.month, 1),
      DateTime(day.year, day.month + 1, 0),
    );
  }

  /// The period's total up to [date] (or the whole period with [whole]):
  /// the summed amount, the average for a scale, the number of slips for a
  /// quit habit.
  double goalValue(DateTime date, {bool whole = false}) {
    final (start, end) = goalWindow(date);
    final today = AppClock.today();
    var last = whole ? end : date.atMidnight;
    if (last.isAfter(today)) last = today;
    var sum = 0.0;
    var logged = 0;
    for (var day = start; !day.isAfter(last); day = day.addDays(1)) {
      if (day.isBefore(startedAt)) continue;
      if (kind == HabitKind.negative) {
        if (completions.containsKey(day.dayKey)) sum++;
        continue;
      }
      final amount = amountOn(day);
      if (amount == null) continue;
      sum += amount;
      logged++;
    }
    if (isScale) return logged == 0 ? 0 : sum / logged;
    return sum;
  }

  bool _goalMet(double value) => _periodIsLimit
      ? value <= periodTarget
      : value > 0 && value >= periodTarget;

  /// Whether the period that [date] belongs to reached its goal. A limit
  /// counts as kept while it holds; a target only once it is reached.
  bool goalMetOn(DateTime date, {bool whole = false}) =>
      _goalMet(goalValue(date, whole: whole));

  /// A day of a period goal is fine when the limit still holds by then, or,
  /// for a target, when something was logged or the target is reached.
  bool _periodDayDone(DateTime date) {
    final day = date.atMidnight;
    if (day.isAfter(AppClock.today()) || day.isBefore(startedAt)) {
      return false;
    }
    if (_periodIsLimit) return !isFailDayOn(day);
    return (amountOn(day) ?? 0) > 0 || goalMetOn(day);
  }

  /// A day that broke the goal: for a limit with a period, a day with a
  /// slip or an amount logged once the period was already over its limit.
  /// The clean days around it stay clean. Without a period, a relapse or a
  /// day over a "stay under" limit.
  bool isFailDayOn(DateTime date) {
    final day = date.atMidnight;
    if (day.isAfter(AppClock.today()) || day.isBefore(startedAt)) return false;
    if (kind == HabitKind.negative) {
      if (!completions.containsKey(day.dayKey)) return false;
      return !hasPeriodGoal || !goalMetOn(day);
    }
    if (!capsAmount) return false;
    final amount = amountOn(day) ?? 0;
    if (amount <= 0) return false;
    return hasPeriodGoal ? !goalMetOn(day) : amount > perDayTarget;
  }

  /// A slip that the allowance still covers (quit habit with a period).
  bool isAllowedSlipOn(DateTime date) =>
      kind == HabitKind.negative &&
      hasPeriodGoal &&
      completions.containsKey(date.dayKey) &&
      !isFailDayOn(date);

  /// Streaks of weekly/monthly habits and period goals: with calendar
  /// weeks/months they count whole periods. With a rolling window they
  /// count days: a limit the days since the last day that broke it (the
  /// day after a slip is day 1 again), a target only while the last 7/30
  /// days reach the rule, and then from the first day done after the last
  /// break.
  bool get _frequencyRule =>
      !hasPeriodGoal &&
      kind != HabitKind.negative &&
      (interval == HabitInterval.weekly || interval == HabitInterval.monthly);

  /// Streaks counted in days by a rule: rolling 7/30-day windows.
  bool get _countsDays =>
      rollingWindow && (hasPeriodGoal || _frequencyRule);

  /// Calendar weeks/months, targets and limits alike: the streak counts
  /// whole periods that met the rule.
  bool get _countsPeriods =>
      !_countsDays && (hasPeriodGoal || _frequencyRule);

  StreakUnit get streakUnit {
    if (!_countsPeriods) return StreakUnit.day;
    final weekly = hasPeriodGoal
        ? goalPeriod == GoalPeriod.week
        : interval == HabitInterval.weekly;
    return weekly ? StreakUnit.week : StreakUnit.month;
  }

  /// Whether the streak counts days under a weekly/monthly rule.
  bool get streakInDays => _countsDays;

  /// Whether a streak series per day can come from [eachDayRun].
  bool get hasRuleStreak => _countsDays || _countsPeriods;

  late final ({int current, int best}) _periodRun = _computePeriodRun();

  /// Calendar weeks/months: a period that met the rule adds one; the
  /// current one adds one once it is met, keeps the streak while it still
  /// can be met, and ends it as soon as it no longer can.
  ({int current, int best}) _computePeriodRun({
    void Function(DateTime day, int run)? onDay,
  }) {
    final today = AppClock.today();
    final period = streakUnit == StreakUnit.week
        ? GoalPeriod.week
        : GoalPeriod.month;
    final counts = !hasPeriodGoal;
    var best = 0;
    var closed = 0;
    var inPeriod = 0;
    DateTime? periodStart;
    var run = 0;
    for (var d = startedAt; !d.isAfter(today); d = d.addDays(1)) {
      final (pStart, pEnd) = _calendarPeriod(d, period);
      if (pStart != periodStart) {
        if (periodStart != null) {
          final previousEnd = pStart.addDays(-1);
          final met = counts
              ? inPeriod >= targetFrequency
              : goalMetOn(previousEnd, whole: true);
          closed = met ? closed + 1 : 0;
        }
        periodStart = pStart;
        inPeriod = 0;
      }
      final isDone = _doneForCount(d, counts);
      if (isDone) inPeriod++;
      final metSoFar = counts ? inPeriod >= targetFrequency : goalMetOn(d);
      if (metSoFar) {
        run = closed + 1;
      } else {
        final open = d == today && !isDone;
        // A limit that is over cannot come back within its period.
        final reachable = counts
            ? inPeriod + pEnd.epochDay - d.epochDay + (open ? 1 : 0) >=
                  targetFrequency
            : !_periodIsLimit && (d != pEnd || open);
        if (!reachable) closed = 0;
        run = closed;
      }
      if (run > best) best = run;
      onDay?.call(d, run);
    }
    return (current: run, best: best);
  }

  bool _doneForCount(DateTime d, bool counts) =>
      counts ? isCompletedOn(d) : (amountOn(d) ?? 0) > 0;

  late final ({int current, int best}) _dayRun = _computeDayRun();

  /// Calls [onDay] with the streak each day from the start up to today
  /// (for habits whose [streakInDays] is true).
  void eachDayRun(void Function(DateTime day, int run) onDay) =>
      _countsPeriods
          ? _computePeriodRun(onDay: onDay)
          : _computeDayRun(onDay: onDay);

  ({int current, int best}) _computeDayRun({
    void Function(DateTime day, int run)? onDay,
  }) {
    final today = AppClock.today();
    var best = 0;
    if (hasPeriodGoal && _periodIsLimit) {
      var start = startedAt;
      for (var d = startedAt; !d.isAfter(today); d = d.addDays(1)) {
        if (isFailDayOn(d)) {
          best = math.max(best, d.epochDay - start.epochDay);
          start = d.addDays(1);
        }
        onDay?.call(d, math.max(0, d.epochDay - start.epochDay + 1));
      }
      final current = math.max(0, today.epochDay - start.epochDay + 1);
      return (current: current, best: math.max(best, current));
    }
    final period = hasPeriodGoal
        ? goalPeriod
        : (interval == HabitInterval.weekly
              ? GoalPeriod.week
              : GoalPeriod.month);
    final span = period == GoalPeriod.week ? 7 : 30;
    final counts = !hasPeriodGoal;
    final first = startedAt.epochDay;
    final days = today.epochDay - first + 1;
    if (days <= 0) return (current: 0, best: 0);
    // done[i]: day first + i was done (counting) or had an amount logged.
    final done = List<bool>.generate(days, (i) {
      final d = epochDayDate(first + i);
      return counts ? isCompletedOn(d) : (amountOn(d) ?? 0) > 0;
    });
    // tally[i]: done days before index i, so a range sums in one step.
    final tally = List<int>.filled(days + 1, 0);
    for (var i = 0; i < days; i++) {
      tally[i + 1] = tally[i] + (done[i] ? 1 : 0);
    }
    int doneIn(int from, int to) {
      final a = math.max(from - first, 0);
      final b = math.min(to - first, days - 1);
      return b < a ? 0 : tally[b + 1] - tally[a];
    }

    int? firstDoneIn(int from, int to) {
      for (var e = math.max(from, first); e <= to; e++) {
        if (done[e - first]) return e;
      }
      return null;
    }

    int? start;
    var breakDay = first - 1;
    for (var e = first; e <= today.epochDay; e++) {
      final d = epochDayDate(e);
      final isDone = done[e - first];
      // Today still has time unless it is already done.
      final open = e == today.epochDay && !isDone;
      // The rule holds while the last 7/30 days reached it.
      final from = e - span + 1;
      final met =
          counts ? doneIn(from, e) >= targetFrequency : goalMetOn(d);
      final holds = met ||
          (open &&
              (counts ? doneIn(from, e) + 1 >= targetFrequency : true));
      if (start == null) {
        // It starts once the rule is met, counted from the first day done
        // after the last break.
        if (met) {
          start = firstDoneIn(math.max(e - span + 1, breakDay + 1), e) ?? e;
        }
      } else if (!holds) {
        best = math.max(best, e - start);
        start = null;
        breakDay = e;
      }
      onDay?.call(d, start == null ? 0 : e - start + 1);
    }
    final current = start == null ? 0 : today.epochDay - start + 1;
    return (current: current, best: math.max(best, current));
  }

  (DateTime, DateTime) _calendarPeriod(DateTime day, GoalPeriod period) {
    if (period == GoalPeriod.week) {
      final start = day.startOfWeek(weekStart);
      return (start, start.addDays(6));
    }
    return (
      DateTime(day.year, day.month, 1),
      DateTime(day.year, day.month + 1, 0),
    );
  }

  /// A daily streak that honours skipped and filled-in unanswered days.
  int _plainBest() {
    final today = AppClock.today();
    var best = 0;
    var run = 0;
    for (var day = startedAt; !day.isAfter(today); day = day.addDays(1)) {
      if (isNeutralOn(day)) continue;
      if (isCompletedOn(day)) {
        run++;
        if (run > best) best = run;
      } else if (!day.isAtSameMomentAs(today)) {
        run = 0;
      }
    }
    return best;
  }

  bool isSatisfiedOn(DateTime date) =>
      isCompletedOn(date) || _doneAheadOf(date);

  bool isDoneAheadOn(DateTime date) =>
      !isCompletedOn(date) && _doneAheadOf(date);

  bool _doneAheadOf(DateTime date) {
    final span = scheduleSpanDays;
    if (interval != HabitInterval.everyXDays || span <= 1 || fromLastDone) {
      return false;
    }
    final floor = startedAt;
    var cursor = date.atMidnight;
    for (var step = 1; step < span; step++) {
      cursor = cursor.addDays(-1);
      if (cursor.isBefore(floor)) return false;
      if (isCompletedOn(cursor)) return true;
      if (isScheduledOn(cursor)) return false;
    }
    return false;
  }

  int _periodOf(DateTime day) => interval == HabitInterval.weekly
      ? day.startOfWeek(weekStart).epochDay
      : day.year * 12 + day.month;

  late final Map<int, int> _periodDone = _countPeriods();

  Map<int, int> _countPeriods() {
    if (interval != HabitInterval.weekly && interval != HabitInterval.monthly) {
      return const {};
    }
    final counts = <int, int>{};
    for (final key in completions.keys) {
      final day = parseDayKey(key);
      if (!isCompletedOn(day)) continue;
      final period = _periodOf(day);
      counts[period] = (counts[period] ?? 0) + 1;
    }
    return counts;
  }

  bool isCoveredOn(DateTime date) {
    var cursor = date.atMidnight;
    if (cursor.isAfter(AppClock.today()) || cursor.isBefore(startedAt)) {
      return false;
    }
    if (interval == HabitInterval.weekly ||
        interval == HabitInterval.monthly) {
      if (isPausedOn(cursor) || isCompletedOn(cursor)) return false;
      return (_periodDone[_periodOf(cursor)] ?? 0) >= targetFrequency;
    }
    final span = scheduleSpanDays;
    if (interval != HabitInterval.everyXDays || span <= 1) return false;
    if (isScheduledOn(cursor)) return isDoneAheadOn(cursor);
    final floor = startedAt;
    for (var step = 1; step < span; step++) {
      cursor = cursor.addDays(-1);
      if (cursor.isBefore(floor)) return false;
      if (isCompletedOn(cursor)) return true;
      if (isScheduledOn(cursor)) return false;
    }
    return false;
  }

  /// A day the streak runs through without anything logged on it, shown
  /// with a light shade: [isCoveredOn] days, and for amount habits a quiet
  /// day under a limit that still holds or in a period whose goal was
  /// reached.
  bool isQuietOn(DateTime date) {
    if (kind != HabitKind.quantitative) {
      return !isCompletedOn(date) && isCoveredOn(date);
    }
    final day = date.atMidnight;
    if (day.isAfter(AppClock.today()) || day.isBefore(startedAt)) {
      return false;
    }
    if ((amountOn(day) ?? 0) > 0 || isNeutralOn(day) || isPausedOn(day)) {
      return false;
    }
    if (hasPeriodGoal) {
      return _periodIsLimit
          ? isCompletedOn(day)
          : goalMetOn(day, whole: true);
    }
    if (capsAmount) return isCompletedOn(day);
    return isCoveredOn(day);
  }

  late final DateTime startedAt = _startedAt();

  DateTime _startedAt() {
    final created = createdAt.atMidnight;
    var first = created.epochDay;
    for (final key in completions.keys) {
      final day = dayKeyEpoch(key);
      if (day < first) first = day;
    }
    return first == created.epochDay ? created : epochDayDate(first);
  }

  bool isCompletedOn(DateTime date) {
    if (hasPeriodGoal) return _periodDayDone(date);
    final entry = completions[date.dayKey];
    final negative = kind == HabitKind.negative;
    if (entry == null && !negative) {
      final filled = amountOn(date);
      if (filled == null) return false;
      return capsAmount
          ? filled <= (pastGoalOn(date) ?? perDayTarget)
          : reaches(filled, goal: pastGoalOn(date));
    }
    final day = date.atMidnight;
    if (day.isAfter(AppClock.today())) return false;
    if (negative) {
      return day.isBefore(startedAt) ? false : entry == null;
    }
    return isDoneEntry(entry!);
  }

  bool isDoneEntry(Completion entry) {
    if (!hasSubsteps) {
      final past = pastGoals.isEmpty ? null : _pastGoalAt(dayKeyEpoch(entry.date));
      return reaches(entry.count, goal: past);
    }
    bool checked(Substep step) => entry.steps.contains(step.id);
    if (!anySteps) return substeps.every(checked);
    return substeps.where(checked).length >= stepsNeeded.clamp(1, substeps.length);
  }

  bool get hasGoal => perDayTarget > 0;

  bool get acceptsAnyAmount =>
      kind == HabitKind.quantitative && (anyAmount || !hasGoal);

  bool get capsAmount => atMost && kind == HabitKind.quantitative && hasGoal;

  bool reaches(double count, {double? goal}) {
    if (capsAmount) {
      final limit = goal ?? perDayTarget;
      return count > 0 && (limit <= 0 || count <= limit);
    }
    if (goal != null) return goal <= 0 ? count > 0 : count >= goal;
    if (hasMinimum) return count >= minimumAmount;
    return acceptsAnyAmount ? count > 0 : count >= perDayTarget;
  }

  /// True when the day reached the minimum but not the full goal. Such a day
  /// keeps the streak and counts half in the discipline score.
  bool isPartialOn(DateTime date) {
    if (!hasMinimum) return false;
    final entry = completions[date.dayKey];
    if (entry == null) return false;
    return entry.count >= minimumAmount && entry.count < goalOn(date);
  }

  QuantProgress progressFor(double count, {double? goal}) {
    if (capsAmount) return _capped(count, goal ?? perDayTarget);
    if (goal != null) {
      return goal <= 0
          ? QuantProgress(laps: count > 0 ? 1 : 0, fraction: 0)
          : QuantProgress.of(count: count, target: goal);
    }
    return acceptsAnyAmount && count > 0 && (!hasGoal || count < perDayTarget)
        ? const QuantProgress(laps: 1, fraction: 0)
        : QuantProgress.of(count: count, target: perDayTarget);
  }

  QuantProgress progressOn(DateTime date, double count) {
    final past = pastGoalOn(date);
    if (capsAmount) return _capped(count, past ?? effectiveTarget);
    if (past != null) return progressFor(count, goal: past);
    return hasGoal
        ? QuantProgress.of(count: count, target: effectiveTarget)
        : progressFor(count);
  }

  QuantProgress _capped(double count, double limit) =>
      reaches(count, goal: limit)
          ? const QuantProgress(laps: 1, fraction: 0)
          : count > 0
              ? const QuantProgress.overLimit()
              : const QuantProgress(laps: 0, fraction: 0);

  double fillTargetOn(DateTime date) {
    final target = pastGoalOn(date) ?? effectiveTarget;
    return target <= 0 ? 1.0 : target;
  }

  bool isRelapseOn(DateTime date) =>
      kind == HabitKind.negative && completions.containsKey(date.dayKey);

  // its mAI life has no money tracking; the stored cost is kept but unused.
  bool get hasCost => false;

  late final int cleanDays = _cleanDays();

  int _cleanDays() {
    if (kind != HabitKind.negative) return 0;
    final floor = startedAt;
    final span = AppClock.today().epochDay - floor.epochDay + 1;
    if (span <= 0) return 0;
    return span - _relapsesSince(floor);
  }

  int _relapsesSince(DateTime floor) {
    final today = AppClock.today();
    var relapses = 0;
    for (final entry in completions.values) {
      final day = parseDayKey(entry.date);
      if (!day.isBefore(floor) && !day.isAfter(today)) relapses++;
    }
    return relapses;
  }

  double get moneySaved => hasCost ? cleanDays * dailyCost : 0;

  bool get logsSpent => false;

  bool get hasCleanGoal => kind == HabitKind.negative && cleanGoal > 0;

  bool get hasTotalGoal => kind != HabitKind.negative && totalGoal > 0;

  late final double totalDone = _totalDone();

  double _totalDone() {
    var total = 0.0;
    for (final entry in completions.values) {
      if (kind == HabitKind.quantitative) {
        total += entry.count;
      } else if (isDoneEntry(entry)) {
        total++;
      }
    }
    return total;
  }

  late final double moneySpent = _moneySpent();

  double _moneySpent() {
    if (kind != HabitKind.negative) return 0;
    var total = 0.0;
    for (final entry in completions.values) {
      total += entry.spent;
    }
    return total;
  }

  late final int totalCompletions = _totalCompletions();

  int _totalCompletions() {
    return completions.values.where(isDoneEntry).length;
  }

  bool get isDoneForNow {
    if (kind == HabitKind.negative) return false;
    final now = AppClock.now();
    return isOffDay(now) || isCompletedOn(now) || isCoveredOn(now);
  }

  double _dayValue(DateTime date) {
    final day = date.atMidnight;
    if (day.isBefore(startedAt) || day.isAfter(AppClock.today())) {
      return 0;
    }
    if (kind == HabitKind.negative) {
      return completions.containsKey(date.dayKey) ? 0.0 : 1.0;
    }
    final count = completions[date.dayKey]?.count ?? 0;
    final target = effectiveTarget;
    if (target <= 0) return count > 0 ? 1 : 0;
    return (count / target).clamp(0.0, 1.0);
  }

  late final double strength = _strength();

  double _strength() {
    if (completions.isEmpty && kind != HabitKind.negative) return 0;
    final now = AppClock.today();
    final floor = startedAt;
    const halfLife = 12.0;
    const window = 90;
    var score = 0.0;
    var norm = 0.0;
    for (var i = 0; i < window; i++) {
      final day = now.addDays(-i);
      if (day.isBefore(floor) ||
          !isScheduledOn(day) ||
          isNeutralOn(day) ||
          isCoveredOn(day)) {
        continue;
      }
      final weight = math.pow(0.5, i / halfLife).toDouble();
      norm += weight;
      score += weight * _dayValue(day);
    }
    return norm == 0 ? 0 : (score / norm).clamp(0.0, 1.0);
  }

  late final int consistency = (strength * 100).round();

  ({double done, int days}) tally(DateTime from, DateTime to) {
    var done = 0.0;
    var days = 0;
    for (var day = from; !day.isAfter(to); day = day.addDays(1)) {
      if (day.isBefore(startedAt) ||
          !isScheduledOn(day) ||
          isNeutralOn(day) ||
          isCoveredOn(day)) {
        continue;
      }
      days++;
      done += _dayValue(day);
    }
    return (done: done, days: days);
  }

  int _countInRange(DateTime start, DateTime end) {
    var count = 0;
    for (var i = 0; i <= end.epochDay - start.epochDay; i++) {
      if (isCompletedOn(start.addDays(i))) count++;
    }
    return count;
  }

  bool get usesChances =>
      secondChances &&
      kind != HabitKind.negative &&
      !tracking &&
      (interval == HabitInterval.daily ||
          interval == HabitInterval.weekdays ||
          interval == HabitInterval.everyXDays);

  late final ({
    int current,
    int best,
    int left,
    List<DateTime> saved,
    Set<int> used,
  })? _chances = _chanceRun();

  int get chancesLeft => _chances?.left ?? 0;

  List<DateTime> get savedDays => _chances?.saved ?? const [];

  bool isChanceDay(DateTime date) =>
      _chances?.used.contains(date.epochDay) ?? false;

  static bool missFollowable(
    HabitKind kind,
    HabitInterval interval, {
    bool tracking = false,
  }) =>
      !tracking &&
      (kind == HabitKind.negative ||
          interval == HabitInterval.daily ||
          interval == HabitInterval.weekdays ||
          interval == HabitInterval.everyXDays);

  bool get canFollowMisses =>
      missFollowable(kind, interval, tracking: tracking);

  bool get followsMisses =>
      canFollowMisses && reminders.any((reminder) => reminder.afterMiss);

  static const hardSlips = 4;
  static const hardSpanDays = 14;

  bool countsOn(DateTime date) =>
      kind == HabitKind.negative ? !isPausedOn(date) : !isOffDay(date);

  DateTime? dueBefore(DateTime date) {
    var cursor = date.atMidnight;
    for (var step = 0; step < 400; step++) {
      cursor = cursor.addDays(-1);
      if (cursor.isBefore(startedAt)) return null;
      if (countsOn(cursor)) return cursor;
    }
    return null;
  }

  bool slipsOn(DateTime date) {
    final day = date.atMidnight;
    if (day.isBefore(startedAt) ||
        day.isAfter(AppClock.today()) ||
        !countsOn(day)) {
      return false;
    }
    return kind == HabitKind.negative
        ? isRelapseOn(day)
        : !isSatisfiedOn(day) && !isCoveredOn(day);
  }

  ComebackTone? comebackOn(DateTime date) {
    if (!canFollowMisses) return null;
    final day = date.atMidnight;
    final today = AppClock.today();
    if (day.isBefore(today) || !countsOn(day)) return null;
    if (day.isAtSameMomentAs(today) &&
        (kind == HabitKind.negative ? isRelapseOn(day) : isCompletedOn(day))) {
      return null;
    }
    final missed = dueBefore(day);
    if (missed == null || !slipsOn(missed)) return null;
    final earlier = dueBefore(missed);
    if (earlier != null && slipsOn(earlier)) return null;
    if (kind == HabitKind.negative) return ComebackTone.avoid;
    if (_savedByChance(missed, earlier)) return ComebackTone.chance;
    var slips = 0;
    for (var back = 0; back < hardSpanDays; back++) {
      if (slipsOn(missed.addDays(-back))) slips++;
    }
    return slips >= hardSlips ? ComebackTone.hard : ComebackTone.gentle;
  }

  bool _savedByChance(DateTime missed, DateTime? earlier) {
    if (!usesChances) return false;
    if (missed.isBefore(AppClock.today())) return isChanceDay(missed);
    return chancesLeft > 0 && (earlier == null || !isChanceDay(earlier));
  }

  ({
    int current,
    int best,
    int left,
    List<DateTime> saved,
    Set<int> used,
  })? _chanceRun() {
    if (!usesChances) return null;
    final today = AppClock.today();
    final daily = interval == HabitInterval.daily;
    var run = 0;
    var best = 0;
    var bank = 0;
    var missed = false;
    var saved = <DateTime>[];
    final used = <int>{};
    for (var day = startedAt; !day.isAfter(today); day = day.addDays(1)) {
      if (isNeutralOn(day) || (!daily && !isScheduledOn(day))) continue;
      if (daily ? isCompletedOn(day) : isSatisfiedOn(day)) {
        run++;
        if (run > best) best = run;
        if (run % chanceEvery == 0 && bank < chanceCap) bank++;
        missed = false;
        continue;
      }
      if (day.isAtSameMomentAs(today)) continue;
      if (!missed && bank > 0) {
        bank--;
        missed = true;
        saved.add(day);
        used.add(day.epochDay);
        continue;
      }
      if (missed && saved.isNotEmpty) used.remove(saved.last.epochDay);
      run = 0;
      bank = 0;
      missed = false;
      saved = [];
    }
    return (
      current: run,
      best: best,
      left: bank,
      saved: saved,
      used: used,
    );
  }

  late final int currentStreak = _currentStreak();

  int _currentStreak() {
    if (_countsDays) return _dayRun.current;
    if (_countsPeriods) return _periodRun.current;
    if (_chances case final chances?) return chances.current;
    final floor = startedAt;

    if (kind == HabitKind.negative) {
      var cursor = AppClock.today();
      var streak = 0;
      while (!cursor.isBefore(floor)) {
        if (isNeutralOn(cursor)) {
        } else if (isCompletedOn(cursor)) {
          streak++;
        } else {
          break;
        }
        cursor = cursor.addDays(-1);
      }
      return streak;
    }

    if (completions.isEmpty) return 0;
    final now = AppClock.now();

    switch (interval) {
      case HabitInterval.daily:
        var cursor = now.atMidnight;
        if (!isCompletedOn(cursor) && !isNeutralOn(cursor)) {
          cursor = cursor.addDays(-1);
          if (!isCompletedOn(cursor) && !isNeutralOn(cursor)) return 0;
        }
        var streak = 0;
        while (!cursor.isBefore(floor)) {
          if (isNeutralOn(cursor)) {
          } else if (isCompletedOn(cursor)) {
            streak++;
          } else {
            break;
          }
          cursor = cursor.addDays(-1);
        }
        return streak;

      case HabitInterval.weekly:
        var first = now.startOfWeek(weekStart);
        var streak = 0;
        if (_countInRange(first, first.addDays(6)) >= targetFrequency) {
          streak++;
        }
        first = first.addDays(-7);
        while (_countInRange(first, first.addDays(6)) >= targetFrequency) {
          streak++;
          first = first.addDays(-7);
        }
        return streak;

      case HabitInterval.monthly:
        var monthStart = DateTime(now.year, now.month, 1);
        final monthEnd =
            DateTime(now.year, now.month + 1, 1).addDays(-1);
        var streak = 0;
        if (_countInRange(monthStart, monthEnd) >= targetFrequency) streak++;
        monthStart = DateTime(monthStart.year, monthStart.month - 1, 1);
        while (true) {
          final end = DateTime(monthStart.year, monthStart.month + 1, 1)
              .addDays(-1);
          if (_countInRange(monthStart, end) < targetFrequency) break;
          streak++;
          monthStart = DateTime(monthStart.year, monthStart.month - 1, 1);
        }
        return streak;

      case HabitInterval.weekdays:
      case HabitInterval.everyXDays:
        return _daySpecificCurrentStreak();
    }
  }

  int _daySpecificCurrentStreak() {
    final floor = startedAt;
    final today = AppClock.today();
    var cursor = today;
    var streak = 0;
    while (!cursor.isBefore(floor)) {
      if (isNeutralOn(cursor) || !isScheduledOn(cursor)) {
        cursor = cursor.addDays(-1);
        continue;
      }
      if (isSatisfiedOn(cursor)) {
        streak++;
      } else if (cursor.isAtSameMomentAs(today)) {
      } else {
        break;
      }
      cursor = cursor.addDays(-1);
    }
    return streak;
  }

  int _daySpecificLongestStreak() {
    var cursor = startedAt;
    final end = AppClock.today();
    var best = 0;
    var run = 0;
    while (!cursor.isAfter(end)) {
      if (isNeutralOn(cursor) || !isScheduledOn(cursor)) {
        cursor = cursor.addDays(1);
        continue;
      }
      if (isSatisfiedOn(cursor)) {
        run++;
        if (run > best) best = run;
      } else {
        run = 0;
      }
      cursor = cursor.addDays(1);
    }
    return best;
  }

  late final int longestStreak = _longestStreak();

  int _dailyBest() {
    final negative = kind == HabitKind.negative;
    final today = AppClock.today();
    final marked = <int, bool>{};
    for (final entry in completions.entries) {
      marked[dayKeyEpoch(entry.key)] = negative || isDoneEntry(entry.value);
    }
    final breaks = [
      for (final vacation in vacations)
        (vacation.start.epochDay, (vacation.end ?? today).epochDay),
    ];
    var best = 0;
    var run = 0;
    for (var day = startedAt.epochDay; day <= today.epochDay; day++) {
      final mark = marked[day];
      if (mark == null && _pausedOn(day, breaks)) continue;
      if (negative ? mark == null : mark == true) {
        run++;
        if (run > best) best = run;
      } else {
        run = 0;
      }
    }
    return best;
  }

  bool _pausedOn(int epochDay, List<(int, int)> breaks) {
    if (_restDaysAt(epochDay).contains((epochDay + 3) % 7 + 1)) return true;
    for (final (from, to) in breaks) {
      if (epochDay >= from && epochDay <= to) return true;
    }
    return false;
  }

  int _longestStreak() {
    if (_countsDays) return _dayRun.best;
    if (_countsPeriods) return _periodRun.best;
    if (_chances case final chances?) return chances.best;
    if (kind == HabitKind.negative) return _dailyBest();

    if (unanswered != Unanswered.missed && interval == HabitInterval.daily) {
      return _plainBest();
    }
    if (completions.isEmpty) return 0;
    if (interval == HabitInterval.daily) return _dailyBest();
    var low = dayKeyEpoch(completions.keys.first);
    var high = low;
    for (final key in completions.keys) {
      final day = dayKeyEpoch(key);
      if (day < low) low = day;
      if (day > high) high = day;
    }
    final first = epochDayDate(low);
    final last = epochDayDate(high);

    switch (interval) {
      case HabitInterval.daily:
        return _dailyBest();

      case HabitInterval.weekly:
        var start = first.startOfWeek(weekStart);
        final end = last.startOfWeek(weekStart).addDays(6);
        var best = 0;
        var run = 0;
        while (!start.isAfter(end)) {
          if (_countInRange(start, start.addDays(6)) >=
              targetFrequency) {
            run++;
          } else {
            run = 0;
          }
          if (run > best) best = run;
          start = start.addDays(7);
        }
        return best;

      case HabitInterval.monthly:
        var start = DateTime(first.year, first.month, 1);
        final end = DateTime(last.year, last.month + 1, 1).addDays(-1);
        var best = 0;
        var run = 0;
        while (!start.isAfter(end)) {
          final mEnd = DateTime(start.year, start.month + 1, 1)
              .addDays(-1);
          if (_countInRange(start, mEnd) >= targetFrequency) {
            run++;
          } else {
            run = 0;
          }
          if (run > best) best = run;
          start = DateTime(start.year, start.month + 1, 1);
        }
        return best;

      case HabitInterval.weekdays:
      case HabitInterval.everyXDays:
        return _daySpecificLongestStreak();
    }
  }

  Habit copyWith({
    String? name,
    String? icon,
    String? category,
    String? description,
    Color? color,
    int? order,
    double? perDayTarget,
    Map<String, Completion>? completions,
    HabitInterval? interval,
    int? targetFrequency,
    List<int>? scheduleWeekdays,
    int? scheduleEvery,
    ScheduleUnit? scheduleUnit,
    List<Reminder>? reminders,
    String? coverPath,
    int? coverClarity,
    HabitKind? kind,
    double? dailyCost,
    bool? trackSpent,
    int? cleanGoal,
    double? totalGoal,
    String? unitLabel,
    double? incrementAmount,
    QuantKind? quantKind,
    String? bookCoverPath,
    double? bookPages,
    DateTime? bookSince,
    double? bookSkip,
    double? bookStart,
    int? readsBefore,
    List<BookRead>? pastReads,
    String? soundUri,
    String? soundName,
    int? focusMinutes,
    int? focusBreakMinutes,
    bool? focusOnly,
    bool? tracking,
    bool? healthSteps,
    String? todoLink,
    bool? keepReminding,
    bool? anyAmount,
    bool? atMost,
    double? minimumAmount,
    double? holdAmount,
    String? stackAfter,
    String? special,
    GoalPeriod? goalPeriod,
    bool? rollingWindow,
    int? allowance,
    HabitSection? section,
    DayCardAsk? askIn,
    Unanswered? unanswered,
    double? unansweredValue,
    bool? anySteps,
    int? stepsNeeded,
    int? difficulty,
    int? startMinute,
    int? durationMinutes,
    List<(int, int)>? moreTimes,
    List<Substep>? substeps,
    List<VacationPeriod>? vacations,
    List<int>? restDays,
    Map<String, List<int>>? pastRestDays,
    Map<String, String>? missReasons,
    Set<String>? failedDays,
    Map<String, double>? pastGoals,
    DateTime? archivedAt,
    bool clearArchived = false,
    DateTime? scheduleStart,
    bool clearScheduleStart = false,
    bool? fromLastDone,
    bool? monthWeekday,
    DateTime? createdAt,
  }) {
    return Habit(
      id: id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      category: category ?? this.category,
      description: description ?? this.description,
      color: color ?? this.color,
      order: order ?? this.order,
      perDayTarget: perDayTarget ?? this.perDayTarget,
      completions: completions ?? this.completions,
      interval: interval ?? this.interval,
      targetFrequency: targetFrequency ?? this.targetFrequency,
      scheduleWeekdays: scheduleWeekdays ?? this.scheduleWeekdays,
      scheduleEvery: scheduleEvery ?? this.scheduleEvery,
      scheduleUnit: scheduleUnit ?? this.scheduleUnit,
      reminders: reminders ?? this.reminders,
      coverPath: coverPath ?? this.coverPath,
      coverClarity: coverClarity ?? this.coverClarity,
      kind: kind ?? this.kind,
      dailyCost: dailyCost ?? this.dailyCost,
      trackSpent: trackSpent ?? this.trackSpent,
      cleanGoal: cleanGoal ?? this.cleanGoal,
      totalGoal: totalGoal ?? this.totalGoal,
      unitLabel: unitLabel ?? this.unitLabel,
      incrementAmount: incrementAmount ?? this.incrementAmount,
      quantKind: quantKind ?? this.quantKind,
      bookCoverPath: bookCoverPath ?? this.bookCoverPath,
      bookPages: bookPages ?? this.bookPages,
      bookSince: bookSince ?? this.bookSince,
      bookSkip: bookSkip ?? this.bookSkip,
      bookStart: bookStart ?? this.bookStart,
      readsBefore: readsBefore ?? this.readsBefore,
      pastReads: pastReads ?? this.pastReads,
      soundUri: soundUri ?? this.soundUri,
      soundName: soundName ?? this.soundName,
      focusMinutes: focusMinutes ?? this.focusMinutes,
      focusOnly: focusOnly ?? this.focusOnly,
      tracking: tracking ?? this.tracking,
      healthSteps: healthSteps ?? this.healthSteps,
      todoLink: todoLink ?? this.todoLink,
      keepReminding: keepReminding ?? this.keepReminding,
      anyAmount: anyAmount ?? this.anyAmount,
      atMost: atMost ?? this.atMost,
      minimumAmount: minimumAmount ?? this.minimumAmount,
      holdAmount: holdAmount ?? this.holdAmount,
      stackAfter: stackAfter ?? this.stackAfter,
      special: special ?? this.special,
      goalPeriod: goalPeriod ?? this.goalPeriod,
      rollingWindow: rollingWindow ?? this.rollingWindow,
      allowance: allowance ?? this.allowance,
      section: section ?? this.section,
      askIn: askIn ?? this.askIn,
      unanswered: unanswered ?? this.unanswered,
      unansweredValue: unansweredValue ?? this.unansweredValue,
      anySteps: anySteps ?? this.anySteps,
      stepsNeeded: stepsNeeded ?? this.stepsNeeded,
      difficulty: difficulty ?? this.difficulty,
      focusBreakMinutes: focusBreakMinutes ?? this.focusBreakMinutes,
      startMinute: startMinute ?? this.startMinute,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      moreTimes: moreTimes ?? this.moreTimes,
      substeps: substeps ?? this.substeps,
      vacations: vacations ?? this.vacations,
      restDays: restDays ?? this.restDays,
      pastRestDays: pastRestDays ?? this.pastRestDays,
      missReasons: missReasons ?? this.missReasons,
      failedDays: failedDays ?? this.failedDays,
      pastGoals: pastGoals ?? this.pastGoals,
      archivedAt: clearArchived ? null : (archivedAt ?? this.archivedAt),
      scheduleStart: clearScheduleStart
          ? null
          : (scheduleStart ?? this.scheduleStart),
      fromLastDone: fromLastDone ?? this.fromLastDone,
      monthWeekday: monthWeekday ?? this.monthWeekday,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Habit rebuildId(String id, {int? order}) => Habit.fromMap({
        ...toMap(),
        'id': id,
        if (order != null) 'order': order,
      });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'icon': icon,
        'category': category,
        'description': description,
        'color': color.toARGB32(),
        'order': order,
        'numberOfCompletionsPerDay': perDayTarget,
        'completions':
            completions.map((key, value) => MapEntry(key, value.toMap())),
        'interval': interval.index,
        'targetFrequency': targetFrequency,
        'scheduleWeekdays': scheduleWeekdays,
        'scheduleEvery': scheduleEvery,
        'scheduleUnit': scheduleUnit.index,
        'reminders': reminders.map((r) => r.toMap()).toList(),
        'coverPath': coverPath,
        'coverClarity': coverClarity,
        'createdAt': createdAt.toIso8601String(),
        if (scheduleStart != null) 'scheduleStart': scheduleStart!.dayKey,
        if (fromLastDone) 'fromLastDone': true,
        if (monthWeekday) 'monthWeekday': true,
        'kind': kind.index,
        'dailyCost': dailyCost,
        if (trackSpent) 'trackSpent': true,
        if (cleanGoal > 0) 'cleanGoal': cleanGoal,
        if (totalGoal > 0) 'totalGoal': totalGoal,
        'unitLabel': unitLabel,
        'incrementAmount': incrementAmount,
        'quantKind': quantKind.index,
        'bookCoverPath': bookCoverPath,
        if (bookPages > 0) 'bookPages': bookPages,
        if (bookSince != null) 'bookSince': bookSince!.dayKey,
        if (bookSkip > 0) 'bookSkip': bookSkip,
        if (bookStart > 0) 'bookStart': bookStart,
        if (readsBefore > 0) 'readsBefore': readsBefore,
        if (pastReads.isNotEmpty)
          'pastReads': pastReads.map((read) => read.toMap()).toList(),
        if (soundUri.isNotEmpty) 'soundUri': soundUri,
        if (soundUri.isNotEmpty) 'soundName': soundName,
        'focusMinutes': focusMinutes,
        'focusBreakMinutes': focusBreakMinutes,
        'focusOnly': focusOnly,
        'tracking': tracking,
        if (healthSteps) 'healthSteps': true,
        if (todoLink.isNotEmpty) 'todoLink': todoLink,
        if (keepReminding) 'keepReminding': true,
        'anyAmount': anyAmount,
        if (atMost) 'atMost': true,
        if (minimumAmount > 0) 'minimumAmount': minimumAmount,
        if (holdAmount > 0) 'holdAmount': holdAmount,
        if (stackAfter.isNotEmpty) 'stackAfter': stackAfter,
        if (special.isNotEmpty) 'special': special,
        if (goalPeriod != GoalPeriod.day) 'goalPeriod': goalPeriod.name,
        if (rollingWindow) 'rollingWindow': true,
        if (allowance > 0) 'allowance': allowance,
        if (section != HabitSection.auto) 'section': section.name,
        if (askIn != DayCardAsk.none) 'askIn': askIn.name,
        if (unanswered != Unanswered.missed) 'unanswered': unanswered.name,
        if (unansweredValue != 0) 'unansweredValue': unansweredValue,
        'anySteps': anySteps,
        'stepsNeeded': stepsNeeded,
        'difficulty': difficulty,
        'startMinute': startMinute,
        'durationMinutes': durationMinutes,
        if (moreTimes.isNotEmpty)
          'moreTimes': [for (final (start, minutes) in moreTimes) [start, minutes]],
        'substeps': substeps.map((s) => s.toMap()).toList(),
        'vacations': vacations.map((v) => v.toMap()).toList(),
        'restDays': restDays,
        if (pastRestDays.isNotEmpty) 'pastRestDays': pastRestDays,
        if (missReasons.isNotEmpty) 'missReasons': missReasons,
        if (failedDays.isNotEmpty) 'failedDays': failedDays.toList(),
        if (pastGoals.isNotEmpty) 'pastGoals': pastGoals,
        if (archivedAt != null) 'archivedAt': archivedAt!.toIso8601String(),
      };

  factory Habit.fromMap(Map<String, dynamic> map) => Habit(
        id: map['id'] as String,
        name: map['name'] as String,
        icon: (map['icon'] ?? 'target') as String,
        category: (map['category'] ?? '') as String,
        description: (map['description'] ?? '') as String,
        color: Color(map['color'] as int),
        order: (map['order'] ?? 0) as int,
        perDayTarget:
            ((map['numberOfCompletionsPerDay'] ?? 1) as num).toDouble(),
        completions: (map['completions'] as Map?)?.map(
              (key, value) => MapEntry(
                key as String,
                Completion.fromMap(Map<String, dynamic>.from(value as Map)),
              ),
            ) ??
            const {},
        interval: HabitInterval.values[(map['interval'] ?? 0) as int],
        targetFrequency: math.max(1, (map['targetFrequency'] ?? 1) as int),
        scheduleWeekdays: (map['scheduleWeekdays'] as List?)
                ?.map((e) => e as int)
                .toList() ??
            const [],
        scheduleEvery: (map['scheduleEvery'] ?? 2) as int,
        scheduleUnit: ScheduleUnit.values[((map['scheduleUnit'] ?? 0) as num)
            .toInt()
            .clamp(0, ScheduleUnit.values.length - 1)],
        reminders: map['reminders'] == null
            ? const []
            : (map['reminders'] as List)
                .map((r) => Reminder.fromMap(Map<String, dynamic>.from(r as Map)))
                .toList(),
        coverPath: (map['coverPath'] ?? '') as String,
        coverClarity: ((map['coverClarity'] ?? 100) as num).toInt(),
        createdAt: map['createdAt'] != null
            ? DateTime.tryParse(map['createdAt'] as String)
            : null,
        scheduleStart: map['scheduleStart'] is String
            ? parseDayKey(map['scheduleStart'] as String)
            : null,
        fromLastDone: map['fromLastDone'] == true,
        monthWeekday: map['monthWeekday'] == true,
        kind: HabitKind.values[(map['kind'] ?? 0) as int],
        dailyCost: ((map['dailyCost'] ?? 0) as num).toDouble(),
        trackSpent: map['trackSpent'] == true,
        cleanGoal: (map['cleanGoal'] as num?)?.toInt() ?? 0,
        totalGoal: (map['totalGoal'] as num?)?.toDouble() ?? 0,
        unitLabel: (map['unitLabel'] ?? '') as String,
        incrementAmount: ((map['incrementAmount'] ?? 1) as num).toDouble(),
        quantKind: QuantKind.values[(map['quantKind'] ?? 0) as int],
        bookCoverPath: (map['bookCoverPath'] ?? '') as String,
        bookPages: (map['bookPages'] as num?)?.toDouble() ?? 0,
        bookSince: map['bookSince'] is String
            ? parseDayKey(map['bookSince'] as String)
            : null,
        bookSkip: (map['bookSkip'] as num?)?.toDouble() ?? 0,
        bookStart: (map['bookStart'] as num?)?.toDouble() ?? 0,
        readsBefore: (map['readsBefore'] as num?)?.toInt() ?? 0,
        pastReads: map['pastReads'] == null
            ? const []
            : (map['pastReads'] as List)
                .map((r) => BookRead.fromMap(Map<String, dynamic>.from(r as Map)))
                .toList(),
        soundUri: (map['soundUri'] ?? '') as String,
        soundName: (map['soundName'] ?? '') as String,
        focusMinutes: ((map['focusMinutes'] ?? 25) as num).toInt(),
        focusBreakMinutes:
            ((map['focusBreakMinutes'] ?? 0) as num).toInt(),
        focusOnly: (map['focusOnly'] ?? false) as bool,
        tracking: (map['tracking'] ?? false) as bool,
        healthSteps: map['healthSteps'] == true,
        todoLink: (map['todoLink'] ?? '') as String,
        keepReminding: map['keepReminding'] == true,
        anyAmount: (map['anyAmount'] ?? false) as bool,
        atMost: map['atMost'] == true,
        minimumAmount: (map['minimumAmount'] as num?)?.toDouble() ?? 0,
        holdAmount: (map['holdAmount'] as num?)?.toDouble() ?? 0,
        stackAfter: (map['stackAfter'] ?? '') as String,
        special: (map['special'] ?? '') as String,
        goalPeriod: GoalPeriod.values.asNameMap()[map['goalPeriod']] ??
            GoalPeriod.day,
        rollingWindow: map['rollingWindow'] == true,
        allowance: (map['allowance'] as num?)?.toInt() ?? 0,
        section: HabitSection.values.asNameMap()[map['section']] ??
            HabitSection.auto,
        askIn: DayCardAsk.values.asNameMap()[map['askIn']] ?? DayCardAsk.none,
        unanswered: Unanswered.values.asNameMap()[map['unanswered']] ??
            Unanswered.missed,
        unansweredValue: (map['unansweredValue'] as num?)?.toDouble() ?? 0,
        anySteps: (map['anySteps'] ?? false) as bool,
        stepsNeeded: (map['stepsNeeded'] as num?)?.toInt() ?? 1,
        difficulty: ((map['difficulty'] ?? 0) as num).toInt().clamp(0, 3),
        startMinute: ((map['startMinute'] ?? -1) as num).toInt(),
        durationMinutes: ((map['durationMinutes'] ?? 0) as num).toInt(),
        moreTimes: [
          for (final time in (map['moreTimes'] as List?) ?? const [])
            if (time is List && time.length == 2)
              ((time[0] as num).toInt(), (time[1] as num).toInt()),
        ],
        substeps: map['substeps'] == null ||
                (map['kind'] ?? 0) != HabitKind.positive.index
            ? const []
            : (map['substeps'] as List)
                .map((s) => Substep.fromMap(Map<String, dynamic>.from(s as Map)))
                .toList(),
        vacations: map['vacations'] == null
            ? const []
            : (map['vacations'] as List)
                .map((v) =>
                    VacationPeriod.fromMap(Map<String, dynamic>.from(v as Map)))
                .toList(),
        restDays:
            (map['restDays'] as List?)?.map((e) => e as int).toList() ?? const [],
        pastRestDays: map['pastRestDays'] == null
            ? const {}
            : (map['pastRestDays'] as Map).map(
                (key, value) => MapEntry(
                  key as String,
                  (value as List).map((e) => e as int).toList(),
                ),
              ),
        missReasons: map['missReasons'] == null
            ? const {}
            : Map<String, String>.from(map['missReasons'] as Map),
        failedDays: map['failedDays'] == null
            ? const {}
            : {for (final d in map['failedDays'] as List) d as String},
        pastGoals: map['pastGoals'] == null
            ? const {}
            : (map['pastGoals'] as Map).map(
                (key, value) => MapEntry(key as String, (value as num).toDouble()),
              ),
        archivedAt: map['archivedAt'] == null
            ? null
            : DateTime.tryParse(map['archivedAt'] as String),
      );

  String toJson() => json.encode(toMap());

  factory Habit.fromJson(String source) =>
      Habit.fromMap(json.decode(source) as Map<String, dynamic>);
}
