// its mAI life: the sleep tracker's page: one night's stages and quality,
// how long you slept over a range, and when you went to bed and got up
// against your goals, so regular sleep times become a habit.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/habits/widgets/scale_faces.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/pages/sleep_settings_page.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_debt.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/data/sleep_rating.dart';
import 'package:its_mai_life/features/trackers/widgets/sleep_rating_sheet.dart';
import 'package:its_mai_life/features/trackers/data/body_models.dart';
import 'package:its_mai_life/features/trackers/data/chronotype.dart';
import 'package:its_mai_life/features/trackers/data/drinks.dart';
import 'package:its_mai_life/features/trackers/widgets/log_trackers.dart' show drinkAmountText, drinkLimit;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/day_figures.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/pages/strap_day_page.dart' show NapsSection;
import 'package:its_mai_life/services/health_connect.dart';

/// The sleep goals: the habit's daily minutes, else the profile's, and the
/// profile's bedtime and wake time.
SleepGoals sleepGoalsOf(Habit habit, UserProfile profile) => SleepGoals(
  minutes: habit.perDayTarget > 0 ? habit.perDayTarget.round() : profile.sleepGoalMinutes,
  bedMinute: profile.bedtimeMinute,
  wakeMinute: profile.wakeMinute,
);

/// Asks for a night by hand: the day you woke up, bedtime and wake time.
Future<void> logSleepNight(
  BuildContext context,
  Habit habit, {
  DateTime? day,
}) async {
  final habits = context.read<HabitsController>();
  final profile = context.read<ProfileController>().profile;
  final wakeDay = day ?? AppClock.today();
  final existing = SleepNights.on(wakeDay);
  final result = await showDialog<SleepNight>(
    context: context,
    builder: (_) => _LogNightDialog(
      day: wakeDay,
      bed: existing == null
          ? TimeOfDay(
              hour: profile.bedtimeMinute ~/ 60,
              minute: profile.bedtimeMinute % 60,
            )
          : TimeOfDay.fromDateTime(existing.start),
      wake: existing == null
          ? TimeOfDay(
              hour: profile.wakeMinute ~/ 60,
              minute: profile.wakeMinute % 60,
            )
          : TimeOfDay.fromDateTime(existing.end),
      color: habit.color,
    ),
  );
  if (result == null) return;
  await SleepNights.save([result]);
  await habits.setProgress(habit.id, wakeDay, result.asleepMinutes.toDouble());
}

class _LogNightDialog extends StatefulWidget {
  const _LogNightDialog({
    required this.day,
    required this.bed,
    required this.wake,
    required this.color,
  });

  final DateTime day;
  final TimeOfDay bed;
  final TimeOfDay wake;
  final Color color;

  @override
  State<_LogNightDialog> createState() => _LogNightDialogState();
}

class _LogNightDialogState extends State<_LogNightDialog> {
  late TimeOfDay _bed = widget.bed;
  late TimeOfDay _wake = widget.wake;

  DateTime get _start {
    final d = widget.day;
    // A bedtime after noon was the evening before.
    final base = _bed.hour >= 12 ? d.addDays(-1) : d;
    return DateTime(base.year, base.month, base.day, _bed.hour, _bed.minute);
  }

  DateTime get _end => DateTime(
    widget.day.year,
    widget.day.month,
    widget.day.day,
    _wake.hour,
    _wake.minute,
  );

  int get _minutes => _end.difference(_start).inMinutes;

  Future<void> _pick(bool bed) async {
    final t = await showTimePicker(
      context: context,
      initialTime: bed ? _bed : _wake,
    );
    if (t == null) return;
    setState(() => bed ? _bed = t : _wake = t);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ok = _minutes > 0 && _minutes <= 16 * 60;
    final locale = Localizations.localeOf(context).toString();
    return AlertDialog(
      title: Text(l.sleep_log_night),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l.sleep_night_of(DateFormat.MMMEd(locale).format(widget.day)),
            style: TextStyle(color: context.tokens.muted),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.bedDouble),
            title: Text(l.sleep_went_to_bed),
            trailing: Text(
              _bed.format(context),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            onTap: () => _pick(true),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.sunrise),
            title: Text(l.sleep_got_up),
            trailing: Text(
              _wake.format(context),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            onTap: () => _pick(false),
          ),
          const SizedBox(height: 4),
          Text(
            ok ? formatDuration(Duration(minutes: _minutes)) : l.sleep_invalid_times,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: ok ? widget.color : Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: ok
              ? () => Navigator.pop(
                  context,
                  SleepNight(
                    day: widget.day.dayKey,
                    start: _start,
                    end: _end,
                    asleepMinutes: _minutes,
                    manual: true,
                  ),
                )
              : null,
          child: Text(l.save),
        ),
      ],
    );
  }
}

class SleepTrackerPage extends StatefulWidget {
  const SleepTrackerPage({super.key, required this.habitId});

  final String habitId;

  @override
  State<SleepTrackerPage> createState() => _SleepTrackerPageState();
}

class _SleepTrackerPageState extends State<SleepTrackerPage> {
  TrackerRange _range = TrackerRange.twoWeeks;

  /// The night shown on top, by its index in the sorted list; the last one
  /// when null.
  int? _night;
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final habit = context.watch<HabitsController>().byId(widget.habitId);
    final profile = context.watch<ProfileController>().profile;
    if (habit == null) return const Scaffold();
    return ListenableBuilder(
      listenable: Listenable.merge([SleepNights.revision, Measurements.revision, HealthDb.revision]),
      builder: (context, _) => _build(context, habit, sleepGoalsOf(habit, profile)),
    );
  }

  Widget _build(BuildContext context, Habit habit, SleepGoals goals) {
    final l = context.l10n;
    final color = habit.color;
    final muted = context.tokens.muted;
    final nights = SleepNights.sorted();
    final index = nights.isEmpty ? null : (_night ?? nights.length - 1).clamp(0, nights.length - 1);
    final night = index == null ? null : nights[index];
    final quality = night == null ? null : SleepQuality.of(night, goals);
    final today = AppClock.today();
    final first = today.addDays(-(_range.days - 1));
    final byDay = {for (final n in nights) n.day: n};
    final rangeNights = [
      for (var i = 0; i < _range.days; i++) byDay[first.addDays(i).dayKey],
    ];
    final minutes = [
      for (var i = 0; i < _range.days; i++)
        rangeNights[i]?.asleepMinutes.toDouble() ??
            switch (habit.amountOn(first.addDays(i))) {
              final v? when v > 0 => v,
              _ => null,
            },
    ];
    final logged = [for (final m in minutes) ?m];
    final avg = logged.isEmpty ? null : logged.reduce((a, b) => a + b) / logged.length;
    final reached = logged.where((m) => m >= goals.minutes).length;
    final recent = nights.where((n) => today.epochDay - dayKeyEpoch(n.day) < 7).toList();
    final onTimeWeek = recent.where(goals.onTime).length;
    final run = SleepNights.onTimeRun(nights, goals);
    final scores = [
      for (final n in rangeNights)
        if (n != null) SleepQuality.of(n, goals).score,
    ];
    final avgScore = scores.isEmpty ? null : (scores.reduce((a, b) => a + b) / scores.length).round();
    final locale = Localizations.localeOf(context).toString();
    final selected = _selected != null && _selected! < _range.days ? _selected : null;
    String hours(double m) => formatDuration(Duration(minutes: m.round()));

    return Scaffold(
      appBar: AppBar(
        title: Text(habit.name),
        actions: [
          IconButton(
            tooltip: l.sleep_settings,
            icon: const Icon(LucideIcons.settings2),
            onPressed: () => AppNavigator.push(SleepSettingsPage(habit: habit)),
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
        onPressed: () => logSleepNight(context, habit),
        icon: const Icon(LucideIcons.pencil),
        label: Text(l.sleep_log_night),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        children: [
          TrackerStats(
            children: [
              TrackerStat(
                value: avg == null ? '–' : hours(avg),
                label: l.sleep_avg_asleep,
                color: color,
                strong: true,
              ),
              TrackerStat(
                value: avgScore?.toString() ?? '–',
                label: l.sleep_avg_quality,
                color: color,
              ),
              TrackerStat(
                value: '$onTimeWeek/7',
                label: l.sleep_on_time_week,
                color: color,
              ),
              TrackerStat(
                value: '$run',
                label: l.sleep_on_time_run,
                color: color,
              ),
            ],
          ),
          const SizedBox(height: 12),
          // One night.
          TrackerSection(
            title: night == null
                ? l.sleep_no_nights
                : night.day == today.dayKey
                ? l.sleep_last_night_title
                : l.sleep_night_of(
                    DateFormat.MMMEd(locale).format(parseDayKey(night.day)),
                  ),
            subtitle: night == null
                ? l.sleep_no_nights_sub
                : '${formatMinuteOfDay(context, night.start.hour * 60 + night.start.minute)}'
                      ' – ${formatMinuteOfDay(context, night.end.hour * 60 + night.end.minute)}'
                      ' · ${l.sleep_in_bed(hours(night.inBedMinutes.toDouble()))}'
                      '${night.manual ? ' · ${l.sleep_manual}' : ''}',
            trailing: nights.length < 2
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: index! > 0 ? () => setState(() => _night = index - 1) : null,
                        icon: const Icon(LucideIcons.chevronLeft),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: index < nights.length - 1 ? () => setState(() => _night = index + 1) : null,
                        icon: const Icon(LucideIcons.chevronRight),
                      ),
                    ],
                  ),
            child: night == null
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _ScoreRing(score: quality!.score, color: color),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              children: [
                                _Part(
                                  l.sleep_q_duration,
                                  quality.duration,
                                  hours(night.asleepMinutes.toDouble()),
                                  color,
                                ),
                                _Part(
                                  l.sleep_q_efficiency,
                                  quality.efficiency,
                                  '${(night.efficiency * 100).round()} %',
                                  color,
                                ),
                                if (quality.stages != null)
                                  _Part(
                                    l.sleep_q_stages,
                                    quality.stages!,
                                    '${((night.deepMinutes + night.remMinutes) * 100 / night.asleepMinutes.clamp(1, 1 << 30)).round()} %',
                                    color,
                                  ),
                                _Part(
                                  l.sleep_q_timing,
                                  quality.timing,
                                  _offset(context, goals.bedOffset(night)),
                                  color,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      _DrinksBefore(day: parseDayKey(night.day).addDays(-1)),
                      _RatingLine(day: parseDayKey(night.day)),
                      const SizedBox(height: 14),
                      if (night.stages.isNotEmpty) ...[
                        Hypnogram(night: night, color: color),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 14,
                          runSpacing: 4,
                          children: [
                            _Legend(
                              l.sleep_stage_deep,
                              night.deepMinutes,
                              stageColor(SleepStage.deep, color),
                            ),
                            _Legend(
                              l.sleep_stage_light,
                              night.lightMinutes,
                              stageColor(SleepStage.light, color),
                            ),
                            _Legend(
                              l.sleep_stage_rem,
                              night.remMinutes,
                              stageColor(SleepStage.rem, color),
                            ),
                            _Legend(
                              l.sleep_stage_awake,
                              night.awakeMinutes,
                              stageColor(SleepStage.awake, color),
                            ),
                          ],
                        ),
                      ] else
                        Text(
                          l.sleep_no_stages,
                          style: TextStyle(fontSize: 12.5, color: muted),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          _RatingsSection(nights: byDay, goals: goals, color: color),
          const SizedBox(height: 12),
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
            title: l.sleep_length_chart,
            subtitle: selected != null && minutes[selected] != null
                ? '${DateFormat.MMMEd(locale).format(first.addDays(selected))}: ${hours(minutes[selected]!)}'
                : l.sleep_goal_reached(
                    reached,
                    logged.length,
                    hours(goals.minutes.toDouble()),
                  ),
            child: logged.isEmpty
                ? _Empty(text: l.sleep_no_nights_sub)
                : GoalBarChart(
                    values: minutes,
                    firstDay: first,
                    color: color,
                    goal: goals.minutes.toDouble(),
                    goalLabel: hours(goals.minutes.toDouble()),
                    selected: selected,
                    onSelect: (i) => setState(() => _selected = i == _selected ? null : i),
                    label: (v) => '${(v / 60).round()}h',
                  ),
          ),
          TrackerSection(
            title: l.sleep_times_chart,
            subtitle: l.sleep_times_sub(
              formatMinuteOfDay(context, goals.bedMinute),
              formatMinuteOfDay(context, goals.wakeMinute),
              SleepGoals.slack,
            ),
            trailing: IconButton(
              tooltip: l.sleep_settings,
              visualDensity: VisualDensity.compact,
              icon: Icon(LucideIcons.target, color: color),
              onPressed: () => AppNavigator.push(SleepSettingsPage(habit: habit)),
            ),
            child: rangeNights.every((n) => n == null)
                ? _Empty(text: l.sleep_no_nights_sub)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SleepTimesChart(
                        nights: rangeNights,
                        firstDay: first,
                        goals: goals,
                        color: color,
                        selected: selected,
                        onSelect: (i) => setState(
                          () => _selected = i == _selected ? null : i,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _TimingRow(nights: recent, goals: goals, color: color),
                    ],
                  ),
          ),
          _HealthSection(age: context.read<ProfileController>().profile.ageOn(today)),
          const ChronotypeSection(),
          _DebtSection(
            first: first,
            days: _range.days,
            goals: goals,
            color: color,
            selected: selected,
            onSelect: (i) => setState(() => _selected = i == _selected ? null : i),
          ),
          _VitalsSection(
            first: first,
            days: _range.days,
            color: color,
            selected: selected,
            onSelect: (i) => setState(() => _selected = i == _selected ? null : i),
          ),
          _DisturbancesSection(
            first: first,
            days: _range.days,
            color: color,
            selected: selected,
            onSelect: (i) => setState(() => _selected = i == _selected ? null : i),
          ),
          if ([
                for (var i = 0; i < _range.days; i++) ...StrapSeriesStore.napsOn(first.addDays(i)),
              ]
              case final naps when naps.isNotEmpty)
            NapsSection(naps: naps.reversed.toList(), showDay: true),
          _FactorsSection(nights: nights, goals: goals, color: color),
        ],
      ),
    );
  }
}

/// The chronotype name in the app's language.
String chronotypeName(BuildContext context, Chronotype c) {
  final l = context.l10n;
  return switch (c) {
    Chronotype.veryEarly => l.chrono_very_early,
    Chronotype.early => l.chrono_early,
    Chronotype.intermediate => l.chrono_intermediate,
    Chronotype.late => l.chrono_late,
    Chronotype.veryLate => l.chrono_very_late,
  };
}

/// A time of day from hours after midnight (−1 is 23:00).
String clockOfHours(BuildContext context, double h) => formatMinuteOfDay(context, ((h * 60).round()) % 1440);

/// The chronotype from the last four weeks of nights (MCTQ).
class ChronotypeSection extends StatelessWidget {
  const ChronotypeSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final c = Chronotypes.analyse(AppClock.today());
    String hm(double h) => formatDuration(Duration(minutes: (h * 60).round()));
    if (c == null) {
      return TrackerSection(
        title: l.chrono_title,
        child: Text(l.chrono_learning, style: TextStyle(fontSize: 13, color: muted)),
      );
    }
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ],
      ),
    );
    return TrackerSection(
      title: l.chrono_title,
      subtitle: l.chrono_type(chronotypeName(context, c.type), clockOfHours(context, c.msfsc)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(l.chrono_mid_work(c.workNights), clockOfHours(context, c.msw)),
          row(l.chrono_mid_free(c.freeNights), clockOfHours(context, c.msf)),
          row(l.chrono_sleep_work_free, '${hm(c.sleepWork)} / ${hm(c.sleepFree)}'),
          row(l.chrono_jetlag, hm(c.socialJetlag)),
          const SizedBox(height: 6),
          Text(
            c.socialJetlag >= 1 ? l.chrono_jetlag_high : l.chrono_jetlag_ok,
            style: const TextStyle(fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 4),
          Text(l.chrono_about, style: TextStyle(fontSize: 11, color: muted, height: 1.3)),
        ],
      ),
    );
  }
}

/// Sleep health (unstrap's count of three) with the Sleep Regularity Index.
class _HealthSection extends StatelessWidget {
  const _HealthSection({required this.age});

  final int? age;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final today = AppClock.today();
    final nights = SleepNights.all();
    final h = BodyModels.sleepHealth(today, age: age, nights: nights);
    if (h == null) return const SizedBox.shrink();
    final sri = BodyModels.regularity(today, nights: nights);
    Widget row(bool? ok, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(
            ok == null
                ? LucideIcons.circleDashed
                : ok
                ? LucideIcons.circleCheck
                : LucideIcons.circleX,
            size: 16,
            color: ok == null
                ? muted
                : ok
                ? const Color(0xFF30D158)
                : const Color(0xFFFF9F0A),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
    final band = sri == null
        ? null
        : [l.sri_irregular, l.sri_fair, l.sri_regular, l.sri_very_regular][BodyModels.regularityBand(sri)];
    return TrackerSection(
      title: l.sleep_health_title,
      subtitle: l.sleep_health_count(h.count),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(h.duration, l.sleep_health_duration),
          row(h.continuity, l.sleep_health_continuity),
          row(h.regular, sri == null ? l.sri_learning : l.sri_value(sri.round(), band!)),
          const SizedBox(height: 4),
          Text(l.sri_about, style: TextStyle(fontSize: 11, color: muted, height: 1.3)),
        ],
      ),
    );
  }
}

/// Sleep debt over the last 14 nights, what to sleep tonight and how long
/// paying it back takes, with its course.
class _DebtSection extends StatelessWidget {
  const _DebtSection({
    required this.first,
    required this.days,
    required this.goals,
    required this.color,
    required this.selected,
    required this.onSelect,
  });

  final DateTime first;
  final int days;
  final SleepGoals goals;
  final Color color;
  final int? selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final today = AppClock.today();
    final debt = SleepDebt.on(today, goals.minutes);
    String hm(num m) => formatDuration(Duration(minutes: m.round()));
    if (debt == null) {
      return TrackerSection(
        title: l.debt_title,
        child: Text(l.debt_learning, style: TextStyle(fontSize: 13, color: muted)),
      );
    }
    final course = SleepDebt.course(first, days, goals.minutes);
    final clear = debt.minutes <= SleepDebt.free;
    // Bedtime for tonight's sleep before the usual wake time, plus a quarter
    // hour to fall asleep.
    final bed = (goals.wakeMinute - debt.tonight - 15) % 1440;
    return TrackerSection(
      title: l.debt_title,
      subtitle: clear ? l.debt_clear : l.debt_owed(hm(debt.minutes)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            clear
                ? l.debt_clear_tip(hm(goals.minutes))
                : l.debt_tip(hm(debt.tonight), formatMinuteOfDay(context, bed), debt.extra, debt.nightsToClear),
            style: const TextStyle(fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 8),
          LineSeriesChart(
            values: [for (final v in course) v == null ? null : v / 60],
            firstDay: first,
            color: const Color(0xFFFF9F0A),
            selected: selected,
            onSelect: onSelect,
            guides: [(value: SleepDebt.free / 60, label: '1 h', color: muted)],
            height: 120,
          ),
          const SizedBox(height: 4),
          Text(l.debt_how, style: TextStyle(fontSize: 11, color: muted, height: 1.3)),
        ],
      ),
    );
  }
}

/// Breathing disturbances per night from the strap: blood oxygen drops per
/// hour of sleep (ODI), over the weeks and months picked.
class _DisturbancesSection extends StatelessWidget {
  const _DisturbancesSection({
    required this.first,
    required this.days,
    required this.color,
    required this.selected,
    required this.onSelect,
  });

  final DateTime first;
  final int days;
  final Color color;
  final int? selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final values = [for (var i = 0; i < days; i++) StrapSeriesStore.on(first.addDays(i))?.disturbances?.perHour];
    if (values.every((v) => v == null)) return const SizedBox.shrink();
    final known = values.whereType<double>().toList();
    final mean = known.reduce((a, b) => a + b) / known.length;
    return TrackerSection(
      title: l.osa_title,
      subtitle: l.osa_sub(mean.toStringAsFixed(1), known.length),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LineSeriesChart(
            values: values,
            firstDay: first,
            color: const Color(0xFF64D2FF),
            selected: selected,
            onSelect: onSelect,
            guides: [(value: 5, label: '5/h', color: const Color(0xFFFF9500))],
            height: 120,
          ),
          const SizedBox(height: 4),
          Text(l.osa_about, style: TextStyle(fontSize: 11, color: muted, height: 1.3)),
        ],
      ),
    );
  }
}

/// Blood oxygen and breathing rate per night, when a watch measures them.
class _VitalsSection extends StatelessWidget {
  const _VitalsSection({
    required this.first,
    required this.days,
    required this.color,
    required this.selected,
    required this.onSelect,
  });

  final DateTime first;
  final int days;
  final Color color;
  final int? selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // The strap's readings through each night first, then what Health Connect gave.
    final list = [for (var i = 0; i < days; i++) DayFigures.vitals(first.addDays(i))];
    final spo2 = [for (final v in list) v?.spo2];
    final low = [for (final v in list) v?.spo2Min];
    final breathing = [for (final v in list) v?.breathing];
    if (spo2.every((v) => v == null) && breathing.every((v) => v == null)) {
      return const SizedBox.shrink();
    }
    final last = list.lastWhere((v) => v != null, orElse: () => null);
    String f(double? v) => v == null ? '–' : v.toStringAsFixed(1);
    return Column(
      children: [
        if (spo2.any((v) => v != null))
          TrackerSection(
            title: l.vitals_spo2,
            subtitle: l.vitals_spo2_sub(f(last?.spo2), f(last?.spo2Min)),
            child: LineSeriesChart(
              values: spo2,
              secondary: low,
              firstDay: first,
              color: color,
              selected: selected,
              onSelect: onSelect,
              guides: [
                (value: 90, label: '90 %', color: const Color(0xFFFF9500)),
              ],
              height: 140,
            ),
          ),
        if (breathing.any((v) => v != null))
          TrackerSection(
            title: l.vitals_breathing,
            subtitle: l.vitals_breathing_sub(f(last?.breathing)),
            child: LineSeriesChart(
              values: breathing,
              firstDay: first,
              color: Color.lerp(color, const Color(0xFF64D2FF), 0.6)!,
              selected: selected,
              onSelect: onSelect,
              height: 130,
            ),
          ),
      ],
    );
  }
}

/// A factor of the day before and the nights with and without it.
typedef SleepFactor = ({String label, IconData icon, Set<String> days});

/// Mean quality of the nights after days with and without [factor].
({double withIt, double without, int n})? factorEffect(
  List<SleepNight> nights,
  SleepGoals goals,
  Set<String> factorDays,
  Set<String> knownDays,
) {
  final yes = <int>[];
  final no = <int>[];
  for (final n in nights) {
    final before = parseDayKey(n.day).addDays(-1).dayKey;
    if (!knownDays.contains(before)) continue;
    (factorDays.contains(before) ? yes : no).add(
      SleepQuality.of(n, goals).score,
    );
  }
  if (yes.length < 3 || no.length < 3) return null;
  double mean(List<int> v) => v.reduce((a, b) => a + b) / v.length;
  return (withIt: mean(yes), without: mean(no), n: yes.length + no.length);
}

/// What goes with better or worse sleep: workouts, steps, screen time,
/// late caffeine and alcohol on the day before.
class _FactorsSection extends StatelessWidget {
  const _FactorsSection({
    required this.nights,
    required this.goals,
    required this.color,
  });

  final List<SleepNight> nights;
  final SleepGoals goals;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habits = context.watch<HabitsController>().habits;
    final muted = context.tokens.muted;
    final rows = <(String, IconData, double, double)>[];
    void add(String label, IconData icon, Set<String> yes, Set<String> known) {
      final e = factorEffect(nights, goals, yes, known);
      if (e != null) rows.add((label, icon, e.withIt, e.without));
    }

    final allDays = {
      for (final n in nights) parseDayKey(n.day).addDays(-1).dayKey,
    };
    for (final h in habits) {
      if (h.isArchived) continue;
      final known = {
        for (final d in allDays)
          if (!parseDayKey(d).isBefore(h.createdAt.atMidnight)) d,
      };
      switch (h.special) {
        case 'workout':
          add(l.factor_workout, LucideIcons.dumbbell, {
            for (final d in known)
              if (h.isCompletedOn(parseDayKey(d))) d,
          }, known);
        case 'steps':
          add(l.factor_steps, LucideIcons.footprints, {
            for (final d in known)
              if (h.isCompletedOn(parseDayKey(d))) d,
          }, known);
        case 'screen':
          final measured = {
            for (final d in known)
              if (h.amountOn(parseDayKey(d)) != null) d,
          };
          add(l.factor_screen, LucideIcons.smartphone, {
            for (final d in measured)
              if ((h.amountOn(parseDayKey(d)) ?? 0) > h.perDayTarget) d,
          }, measured);
        case 'caffeine':
          final drinks = Measurements.of(MeasureType.drink);
          add(
            l.factor_late_caffeine(caffeineCutoffHour),
            LucideIcons.coffee,
            {
              for (final d in known)
                if (drinksOn(drinks, parseDayKey(d)).lastCaffeine case final t? when t.hour >= caffeineCutoffHour) d,
            },
            known,
          );
          add(l.factor_caffeine_over, LucideIcons.coffee, {
            for (final d in known)
              if (drinksOn(drinks, parseDayKey(d)).caffeine > drinkLimit(h)) d,
          }, known);
        case 'alcohol':
          final drinks = Measurements.of(MeasureType.drink);
          add(l.factor_alcohol, LucideIcons.wine, {
            for (final d in known)
              if (drinksOn(drinks, parseDayKey(d)).alcohol > 0) d,
          }, known);
      }
    }
    return TrackerSection(
      title: l.factor_title,
      subtitle: l.factor_sub,
      child: rows.isEmpty
          ? Text(l.factor_none, style: TextStyle(fontSize: 12.5, color: muted))
          : Column(
              children: [
                for (final (label, icon, yes, no) in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(icon, size: 17, color: color),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            label,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text('${no.round()}', style: TextStyle(fontSize: 12, color: muted)),
                        Icon(LucideIcons.arrowRight, size: 12, color: muted),
                        Text('${yes.round()}', style: TextStyle(fontSize: 12, color: muted)),
                        const SizedBox(width: 10),
                        Container(
                          width: 48,
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          decoration: BoxDecoration(
                            color: (yes >= no ? const Color(0xFF30D158) : const Color(0xFFFF5722)).withValues(
                              alpha: 0.16,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            switch ((yes - no).round()) {
                              0 => '±0',
                              final d when d > 0 => '+$d',
                              final d => '−${-d}',
                            },
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: yes >= no ? const Color(0xFF30D158) : const Color(0xFFFF5722),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

String _offset(BuildContext context, int minutes) {
  final l = context.l10n;
  if (minutes.abs() <= 5) return l.sleep_on_the_dot;
  final d = formatDuration(Duration(minutes: minutes.abs()));
  return minutes > 0 ? l.sleep_later(d) : l.sleep_earlier(d);
}

/// The last seven nights: whether bedtime and wake time were on time.
class _TimingRow extends StatelessWidget {
  const _TimingRow({
    required this.nights,
    required this.goals,
    required this.color,
  });

  final List<SleepNight> nights;
  final SleepGoals goals;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final today = AppClock.today();
    final byDay = {for (final n in nights) n.day: n};
    final locale = Localizations.localeOf(context).toString();
    Widget dot(bool? ok) => Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ok == null
            ? muted.withValues(alpha: 0.12)
            : ok
            ? color
            : color.withValues(alpha: 0.18),
      ),
      child: ok == true ? const Icon(LucideIcons.check, size: 12, color: Colors.white) : null,
    );
    return Column(
      children: [
        Row(
          children: [
            SizedBox(
              width: 74,
              child: Text('', style: TextStyle(fontSize: 11, color: muted)),
            ),
            for (var i = 6; i >= 0; i--)
              Expanded(
                child: Center(
                  child: Text(
                    DateFormat.E(
                      locale,
                    ).format(today.addDays(-i)).substring(0, 2),
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (final (label, test) in [
          (l.sleep_goal_bed_short, goals.bedOnTime),
          (l.sleep_goal_wake_short, goals.wakeOnTime),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 74,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                for (var i = 6; i >= 0; i--)
                  Expanded(
                    child: Center(
                      child: dot(switch (byDay[today.addDays(-i).dayKey]) {
                        final n? => test(n),
                        _ => null,
                      }),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ScoreRing extends StatelessWidget {
  const _ScoreRing({required this.score, required this.color});

  final int score;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 86,
    child: Stack(
      fit: StackFit.expand,
      children: [
        CircularProgressIndicator(
          value: score / 100,
          strokeWidth: 8,
          strokeCap: StrokeCap.round,
          color: color,
          backgroundColor: color.withValues(alpha: 0.14),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$score',
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  height: 1,
                ),
              ),
              Text(
                context.l10n.sleep_quality,
                style: TextStyle(fontSize: 10.5, color: context.tokens.muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Part extends StatelessWidget {
  const _Part(this.label, this.value, this.detail, this.color);

  final String label;
  final double value;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              detail,
              style: TextStyle(fontSize: 11.5, color: context.tokens.muted),
            ),
          ],
        ),
        const SizedBox(height: 3),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 5,
            color: color,
            backgroundColor: color.withValues(alpha: 0.14),
          ),
        ),
      ],
    ),
  );
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.minutes, this.color);

  final String label;
  final int minutes;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 5),
      Text(
        '$label ${formatDuration(Duration(minutes: minutes))}',
        style: TextStyle(fontSize: 12, color: context.tokens.muted),
      ),
    ],
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 80,
    child: Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: context.tokens.muted),
      ),
    ),
  );
}

/// The caffeine and alcohol of the day before a night, when you track them.
class _DrinksBefore extends StatelessWidget {
  const _DrinksBefore({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final tracked = {
      for (final h in context.watch<HabitsController>().habits)
        if (h.special == 'caffeine' || h.special == 'alcohol') h.special,
    };
    if (tracked.isEmpty) return const SizedBox.shrink();
    final d = drinksOn(Measurements.of(MeasureType.drink), day);
    final muted = context.tokens.muted;
    final late = d.lastCaffeine != null && d.lastCaffeine!.hour >= caffeineCutoffHour;
    final parts = <InlineSpan>[
      if (tracked.contains('caffeine')) ...[
        const WidgetSpan(child: Icon(LucideIcons.coffee, size: 14)),
        TextSpan(text: ' ${drinkAmountText(context, true, d.caffeine)}'),
        if (d.lastCaffeine case final t?)
          TextSpan(
            text: ' · ${l.drink_last_caffeine(formatMinuteOfDay(context, t.hour * 60 + t.minute))}',
            style: late ? const TextStyle(color: Color(0xFFFF9500), fontWeight: FontWeight.w700) : null,
          ),
      ],
      if (tracked.length == 2) const TextSpan(text: '   '),
      if (tracked.contains('alcohol')) ...[
        const WidgetSpan(child: Icon(LucideIcons.wine, size: 14)),
        TextSpan(text: ' ${drinkAmountText(context, false, d.alcohol)}'),
      ],
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text.rich(
        TextSpan(text: '${l.sleep_before_night}: ', children: parts),
        style: TextStyle(fontSize: 12.5, color: muted),
      ),
    );
  }
}

/// Your own rating of the night that ended on [day], tap to change it.
class _RatingLine extends StatelessWidget {
  const _RatingLine({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final r = sleepRatings.on(day);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => rateSleep(context, day),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Text(
                '${l.sleep_your_rating}: ',
                style: TextStyle(fontSize: 12.5, color: context.tokens.muted),
              ),
              if (r == null)
                Text(
                  l.sleep_rate,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ScaleFace(level: r, size: 16),
                    const SizedBox(width: 5),
                    Text(scaleLabel(context, r), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The last two weeks: your rating next to the measured quality, and your
/// average over the last 30 days.
class _RatingsSection extends StatelessWidget {
  const _RatingsSection({required this.nights, required this.goals, required this.color});

  final Map<String, SleepNight> nights;
  final SleepGoals goals;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final today = AppClock.today();
    final ratings = sleepRatings.all();
    final month = [
      for (var i = 0; i < 30; i++) ?ratings[today.addDays(-i).dayKey],
    ];
    final avg = month.isEmpty ? null : month.reduce((a, b) => a + b) / month.length;
    final locale = Localizations.localeOf(context).toString();
    final days = [for (var i = 13; i >= 0; i--) today.addDays(-i)];
    return TrackerSection(
      title: l.sleep_your_rating,
      subtitle: avg == null
          ? l.sleep_rate_sub
          : '${l.sleep_avg_rating}: ${scaleLabel(context, avg.round())} · ${avg.toStringAsFixed(1)} / 5',
      child: Row(
        children: [
          for (final d in days)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => rateSleep(context, d),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      ScaleFace(level: ratings[d.dayKey] ?? 0, size: 20),
                      const SizedBox(height: 2),
                      Text(
                        switch (nights[d.dayKey]) {
                          final n? => '${SleepQuality.of(n, goals).score}',
                          null => '',
                        },
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
                      ),
                      Text(
                        DateFormat.E(locale).format(d).substring(0, 1),
                        style: TextStyle(fontSize: 10, color: muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
