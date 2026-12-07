// its mAI life: the measurement trackers (weight, blood glucose, body
// temperature): one card, one page and one entry sheet, set up per kind.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart'
    show formatTime;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// How one kind of measurement is shown and entered.
class MeasureSpec {
  const MeasureSpec._(this.special, this.type, this.icon, this.health);

  final String special;
  final MeasureType type;
  final IconData icon;
  final HealthKind health;

  static const weight = MeasureSpec._(
    'weight',
    MeasureType.weight,
    LucideIcons.scale,
    HealthKind.body,
  );
  static const glucose = MeasureSpec._(
    'glucose',
    MeasureType.glucose,
    LucideIcons.droplet,
    HealthKind.glucose,
  );
  static const temperature = MeasureSpec._(
    'temp',
    MeasureType.temperature,
    LucideIcons.thermometer,
    HealthKind.temperature,
  );

  static MeasureSpec of(String special) => switch (special) {
    'glucose' => glucose,
    'temp' => temperature,
    _ => weight,
  };

  static const glucoseUnitKey = 'glucoseUnit';
  static const weightGoalKey = 'weightGoal';

  /// Glucose in mg/dL (the default) or mmol/l.
  static bool get mgdl => LocalStore.setting(glucoseUnitKey, 'mgdl') == 'mgdl';

  /// Stored value (kg, mmol/l, °C) as shown.
  double show(double v) =>
      type == MeasureType.glucose && mgdl ? v * glucoseMgPerMmol : v;
  double store(double v) =>
      type == MeasureType.glucose && mgdl ? v / glucoseMgPerMmol : v;

  String get unit => switch (type) {
    MeasureType.glucose => mgdl ? 'mg/dL' : 'mmol/l',
    MeasureType.temperature => '°C',
    _ => 'kg',
  };

  int get decimals => type == MeasureType.glucose && mgdl ? 0 : 1;

  String format(double stored) => show(stored).toStringAsFixed(decimals);

  double? get goal => type == MeasureType.weight
      ? switch (LocalStore.setting<num>(weightGoalKey, 0)) {
          final g when g > 0 => g.toDouble(),
          _ => null,
        }
      : null;

  /// Plausible values as entered (shown units).
  bool valid(double shown) {
    final v = store(shown);
    return switch (type) {
      MeasureType.glucose => v >= 1 && v <= 35,
      MeasureType.temperature => v >= 33 && v <= 43,
      _ => v >= 20 && v <= 400,
    };
  }

  /// A colour for a reading: fever, out-of-range glucose.
  Color? alert(Measurement m) => switch (type) {
    MeasureType.temperature when m.value >= 38 => const Color(0xFFE53935),
    MeasureType.temperature when m.value >= 37.5 => const Color(0xFFFF9500),
    MeasureType.glucose => () {
      final (lo, hi) = GlucoseContext.byName(m.tag).range;
      return m.value < lo
          ? const Color(0xFFFF9500)
          : m.value > hi
          ? const Color(0xFFE53935)
          : null;
    }(),
    _ => null,
  };
}

String glucoseContextLabel(BuildContext context, GlucoseContext c) {
  final l = context.l10n;
  return switch (c) {
    GlucoseContext.general => l.glucose_general,
    GlucoseContext.fasting => l.glucose_fasting,
    GlucoseContext.beforeMeal => l.glucose_before,
    GlucoseContext.afterMeal => l.glucose_after,
  };
}

/// Saves a reading by hand and puts the day's last value on the habit.
Future<void> saveMeasurement(
  HabitsController habits,
  Habit habit,
  MeasureType type,
  Measurement m,
) async {
  await Measurements.save(type, m);
  await syncMeasureDay(habits, habit, type, m.at);
}

Future<void> syncMeasureDay(
  HabitsController habits,
  Habit habit,
  MeasureType type,
  DateTime at,
) async {
  final day = at.atMidnight;
  final same = Measurements.of(
    type,
  ).where((r) => r.at.atMidnight == day).toList();
  await habits.setProgress(habit.id, day, same.isEmpty ? 0 : same.last.value);
}

/// Asks for a reading. Weight also takes body fat, glucose its meal.
Future<(Measurement, double?)?> showMeasureEntry(
  BuildContext context,
  MeasureSpec spec, {
  required Color color,
  Measurement? initial,
}) => showModalBottomSheet<(Measurement, double?)>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _MeasureEntry(spec: spec, color: color, initial: initial),
);

class _MeasureEntry extends StatefulWidget {
  const _MeasureEntry({required this.spec, required this.color, this.initial});

  final MeasureSpec spec;
  final Color color;
  final Measurement? initial;

  @override
  State<_MeasureEntry> createState() => _MeasureEntryState();
}

class _MeasureEntryState extends State<_MeasureEntry> {
  late final _value = TextEditingController(
    text: widget.initial == null
        ? ''
        : widget.spec.format(widget.initial!.value),
  );
  final _fat = TextEditingController();
  late final _note = TextEditingController(text: widget.initial?.note ?? '');
  late DateTime _at = widget.initial?.at ?? DateTime.now();
  late GlucoseContext _context = GlucoseContext.byName(
    widget.initial?.tag ?? '',
  );

  @override
  void dispose() {
    _value.dispose();
    _fat.dispose();
    _note.dispose();
    super.dispose();
  }

  double? _parse(String s) => double.tryParse(s.replaceAll(',', '.'));

  bool get _valid {
    final v = _parse(_value.text);
    if (v == null || !widget.spec.valid(v)) return false;
    if (_fat.text.isNotEmpty) {
      final f = _parse(_fat.text);
      if (f == null || f < 2 || f > 70) return false;
    }
    return true;
  }

  Future<void> _pickTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (time == null) return;
    setState(
      () => _at = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  InputDecoration _decoration(String label, String unit) => InputDecoration(
    labelText: label,
    suffixText: unit,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  );

  List<TextInputFormatter> get _decimal => [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
    LengthLimitingTextInputFormatter(6),
  ];

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final spec = widget.spec;
    final locale = Localizations.localeOf(context).toString();
    final title = switch (spec.type) {
      MeasureType.glucose => l.glucose_add,
      MeasureType.temperature => l.temp_add,
      _ => l.weight_add,
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _value,
                  autofocus: widget.initial == null,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: _decimal,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: _decoration(title, spec.unit),
                ),
              ),
              if (spec.type == MeasureType.weight &&
                  widget.initial == null) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _fat,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: _decimal,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                    onChanged: (_) => setState(() {}),
                    decoration: _decoration(l.weight_body_fat, '%'),
                  ),
                ),
              ],
            ],
          ),
          if (spec.type == MeasureType.glucose) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final c in GlucoseContext.values)
                  ChoiceChip(
                    label: Text(glucoseContextLabel(context, c)),
                    selected: _context == c,
                    onSelected: (_) => setState(() => _context = c),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.clock),
            title: Text(l.bp_measured_at),
            trailing: Text(
              '${DateFormat.MMMd(locale).format(_at)}, ${formatTime(context, _at)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onTap: _pickTime,
          ),
          TextField(
            controller: _note,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: l.bp_note,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: widget.color,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _valid
                ? () => Navigator.pop(context, (
                    Measurement(
                      id: widget.initial?.id ?? Measurement.newId(),
                      at: _at,
                      value: spec.store(_parse(_value.text)!),
                      tag: spec.type == MeasureType.glucose
                          ? _context.name
                          : '',
                      note: _note.text.trim(),
                    ),
                    _parse(_fat.text),
                  ))
                : null,
            child: Text(l.save),
          ),
        ],
      ),
    );
  }
}

Future<void> _add(BuildContext context, Habit habit, MeasureSpec spec) async {
  final habits = context.read<HabitsController>();
  final r = await showMeasureEntry(context, spec, color: habit.color);
  if (r == null) return;
  await saveMeasurement(habits, habit, spec.type, r.$1);
  if (r.$2 case final fat?) {
    await Measurements.save(
      MeasureType.bodyFat,
      Measurement(id: Measurement.newId(), at: r.$1.at, value: fat),
    );
  }
}

String _signed(double v, int decimals) =>
    '${v > 0
        ? '+'
        : v < 0
        ? '−'
        : '±'}${v.abs().toStringAsFixed(decimals)}';

/// Today's card of a measurement tracker.
class MeasureCard extends StatelessWidget {
  const MeasureCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final spec = MeasureSpec.of(habit.special);
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final all = Measurements.of(spec.type);
        final latest = all.isEmpty ? null : all.last;
        final muted = context.tokens.muted;
        final locale = Localizations.localeOf(context).toString();
        final today = AppClock.today();
        final first = today.addDays(-29);
        final means = dailyMeans(all, first, 30);
        final change = spec.type == MeasureType.weight
            ? weeklyChange(all)
            : null;
        final goal = spec.goal;
        final alert = latest == null ? null : spec.alert(latest);
        final summary = switch (spec.type) {
          MeasureType.weight when change != null => l.weight_per_week(
            '${_signed(change, 1)} kg',
          ),
          MeasureType.weight => l.weight_hint,
          MeasureType.glucose => () {
            final week = all
                .where((m) => today.difference(m.at.atMidnight).inDays < 7)
                .toList();
            if (week.isEmpty) return l.glucose_hint;
            final inRange = week.where((m) => spec.alert(m) == null).length;
            return l.glucose_in_range_week(
              (inRange * 100 / week.length).round(),
              week.length,
            );
          }(),
          _ =>
            latest != null && latest.value >= 37.5
                ? l.temp_raised
                : l.temp_hint,
        };
        return SpecialCard(
          habit: habit,
          icon: spec.icon,
          title: habit.name,
          subtitle: latest == null
              ? l.bp_none
              : l.bp_latest_at(
                  latest.at.atMidnight == today
                      ? formatTime(context, latest.at)
                      : DateFormat.MMMd(locale).format(latest.at),
                ),
          onOpen: () => AppNavigator.push(MeasurePage(habitId: habit.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (latest != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      spec.format(latest.value),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        height: 1,
                        color: alert,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        spec.unit,
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                    if (spec.type == MeasureType.glucose) ...[
                      const SizedBox(width: 10),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          glucoseContextLabel(
                            context,
                            GlucoseContext.byName(latest.tag),
                          ),
                          style: TextStyle(fontSize: 12.5, color: muted),
                        ),
                      ),
                    ],
                    const Spacer(),
                    if (goal != null)
                      Text(
                        l.weight_to_goal(
                          '${_signed(latest.value - goal, 1)} kg',
                        ),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 44,
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: SparkPainter(
                      values: means,
                      color: habit.color,
                      guide: goal,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      summary,
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _add(context, habit, spec),
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: Text(l.bp_add_short),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A small line without axes for cards.
class SparkPainter extends CustomPainter {
  SparkPainter({required this.values, required this.color, this.guide});

  final List<double?> values;
  final Color color;
  final double? guide;

  @override
  void paint(Canvas canvas, Size size) {
    final present = [for (final v in values) ?v, ?guide];
    if (present.isEmpty) return;
    var lo = present.reduce((a, b) => a < b ? a : b);
    var hi = present.reduce((a, b) => a > b ? a : b);
    if (hi - lo < 1e-6) {
      lo -= 1;
      hi += 1;
    }
    final w = size.width / values.length;
    double y(double v) =>
        size.height - 3 - (v - lo) / (hi - lo) * (size.height - 6);
    if (guide case final g?) {
      final paint = Paint()
        ..color = color.withValues(alpha: 0.5)
        ..strokeWidth = 1;
      for (var x = 0.0; x < size.width; x += 7) {
        canvas.drawLine(Offset(x, y(g)), Offset(x + 3.5, y(g)), paint);
      }
    }
    final path = Path();
    var started = false;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) continue;
      final p = Offset(w * (i + 0.5), y(v));
      started ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
      started = true;
      canvas.drawCircle(p, 2.2, Paint()..color = color);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(SparkPainter old) =>
      old.values != values || old.color != color;
}

/// A measurement tracker's page: stats, the chart over a range, extra
/// sections per kind and every reading.
class MeasurePage extends StatefulWidget {
  const MeasurePage({super.key, required this.habitId});

  final String habitId;

  @override
  State<MeasurePage> createState() => _MeasurePageState();
}

class _MeasurePageState extends State<MeasurePage> {
  TrackerRange _range = TrackerRange.quarter;
  int? _selected;
  HealthAccess? _access;

  @override
  void initState() {
    super.initState();
    unawaited(_checkAccess());
  }

  Future<void> _checkAccess() async {
    final habit = context.read<HabitsController>().byId(widget.habitId);
    if (habit == null) return;
    final a = await HealthConnect.access([
      MeasureSpec.of(habit.special).health,
    ]);
    if (mounted) setState(() => _access = a);
  }

  Future<void> _connect(MeasureSpec spec) async {
    final habits = context.read<HabitsController>();
    await HealthConnect.request([spec.health]);
    await HealthSync.sync(habits, days: 90);
    await _checkAccess();
  }

  Future<void> _editGoal(MeasureSpec spec, Color color) async {
    final v = await showNumberKeypadDialog(
      context,
      title: context.l10n.weight_goal,
      value: spec.goal ?? Measurements.latest(spec.type)?.value ?? 70,
      unit: 'kg',
      decimals: true,
      accent: color,
    );
    if (v == null) return;
    await LocalStore.writeSetting(MeasureSpec.weightGoalKey, v);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final habits = context.watch<HabitsController>();
    final habit = habits.byId(widget.habitId);
    if (habit == null) return const Scaffold();
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) => _build(context, habits, habit),
    );
  }

  Widget _build(BuildContext context, HabitsController habits, Habit habit) {
    final l = context.l10n;
    final spec = MeasureSpec.of(habit.special);
    final color = habit.color;
    final muted = context.tokens.muted;
    final all = Measurements.of(spec.type);
    final today = AppClock.today();
    final first = today.addDays(-(_range.days - 1));
    final means = [
      for (final v in dailyMeans(all, first, _range.days))
        v == null ? null : spec.show(v),
    ];
    final selected = _selected != null && _selected! < means.length
        ? _selected
        : null;
    final inRange = [for (final v in means) ?v];
    final locale = Localizations.localeOf(context).toString();
    final goal = spec.goal;
    final change = spec.type == MeasureType.weight ? weeklyChange(all) : null;
    final avg = inRange.isEmpty
        ? null
        : inRange.reduce((a, b) => a + b) / inRange.length;
    String fmt(double? v) => v == null ? '–' : v.toStringAsFixed(spec.decimals);
    final guides = <ChartGuide>[
      if (goal != null) (value: goal, label: l.weight_goal_short, color: color),
      if (spec.type == MeasureType.temperature) ...[
        (value: 37.5, label: '37.5', color: const Color(0xFFFF9500)),
        (value: 38.0, label: '38', color: const Color(0xFFE53935)),
      ],
      if (spec.type == MeasureType.glucose) ...[
        (
          value: spec.show(3.9),
          label: fmt(spec.show(3.9)),
          color: const Color(0xFFFF9500),
        ),
        (
          value: spec.show(7.8),
          label: fmt(spec.show(7.8)),
          color: const Color(0xFFE53935),
        ),
      ],
    ];
    final fat = spec.type == MeasureType.weight
        ? Measurements.of(MeasureType.bodyFat)
        : const <Measurement>[];
    final fatMeans = dailyMeans(fat, first, _range.days);

    return Scaffold(
      appBar: AppBar(
        title: Text(habit.name),
        actions: [
          IconButton(
            tooltip: l.tracker_habit_details,
            icon: const Icon(LucideIcons.calendarDays),
            onPressed: () =>
                AppNavigator.push(HabitDetailsPage(habitId: habit.id)),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: color,
        foregroundColor: Colors.white,
        onPressed: () => _add(context, habit, spec),
        icon: const Icon(LucideIcons.plus),
        label: Text(l.bp_add_short),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        children: [
          TrackerStats(
            children: [
              TrackerStat(
                value: all.isEmpty ? '–' : spec.format(all.last.value),
                label: '${l.bp_latest} · ${spec.unit}',
                color: color,
                strong: true,
              ),
              if (spec.type == MeasureType.weight) ...[
                TrackerStat(
                  value: change == null ? '–' : _signed(change, 1),
                  label: l.weight_week_short,
                  color: color,
                ),
                TrackerStat(
                  value: goal == null ? '–' : goal.toStringAsFixed(1),
                  label: l.weight_goal_short,
                  color: color,
                ),
              ] else ...[
                TrackerStat(
                  value: fmt(avg),
                  label: l.measure_avg_range,
                  color: color,
                ),
                TrackerStat(
                  value: inRange.isEmpty
                      ? '–'
                      : fmt(inRange.reduce((a, b) => a > b ? a : b)),
                  label: l.heart_highest,
                  color: color,
                ),
              ],
            ],
          ),
          if (_access == HealthAccess.denied) ...[
            const SizedBox(height: 10),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: Icon(LucideIcons.heartHandshake, color: color),
                title: Text(l.measure_connect),
                subtitle: Text(l.measure_connect_sub),
                trailing: FilledButton.tonal(
                  onPressed: () => _connect(spec),
                  child: Text(l.health_allow),
                ),
              ),
            ),
          ],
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
            title: switch (spec.type) {
              MeasureType.glucose => l.glucose_chart,
              MeasureType.temperature => l.temp_chart,
              _ => l.weight_chart,
            },
            subtitle: selected != null && means[selected] != null
                ? '${DateFormat.MMMEd(locale).format(first.addDays(selected))}: '
                      '${fmt(means[selected])} ${spec.unit}'
                : spec.type == MeasureType.weight
                ? l.weight_chart_sub
                : l.measure_chart_sub,
            trailing: switch (spec.type) {
              MeasureType.weight => TextButton.icon(
                onPressed: () => _editGoal(spec, color),
                icon: const Icon(LucideIcons.target, size: 16),
                label: Text(l.weight_goal_short),
              ),
              MeasureType.glucose => Segmented(
                options: const ['mg/dL', 'mmol/l'],
                index: MeasureSpec.mgdl ? 0 : 1,
                onChanged: (i) async {
                  await LocalStore.writeSetting(
                    MeasureSpec.glucoseUnitKey,
                    i == 0 ? 'mgdl' : 'mmol',
                  );
                  if (mounted) setState(() {});
                },
              ),
              _ => null,
            },
            child: inRange.isEmpty
                ? SizedBox(
                    height: 80,
                    child: Center(
                      child: Text(l.bp_none, style: TextStyle(color: muted)),
                    ),
                  )
                : LineSeriesChart(
                    values: means,
                    secondary: spec.type == MeasureType.weight
                        ? rollingMean(means, 7)
                        : null,
                    firstDay: first,
                    color: color,
                    selected: selected,
                    onSelect: (i) =>
                        setState(() => _selected = i == _selected ? null : i),
                    guides: guides,
                    fill: spec.type != MeasureType.weight,
                    bridge: true,
                    height: 180,
                  ),
          ),
          if (fat.isNotEmpty)
            TrackerSection(
              title: l.weight_body_fat,
              subtitle:
                  '${l.bp_latest}: ${fat.last.value.toStringAsFixed(1)} %',
              child: LineSeriesChart(
                values: fatMeans,
                firstDay: first,
                color: Color.lerp(color, const Color(0xFFFFB300), 0.5)!,
                bridge: true,
                height: 130,
              ),
            ),
          if (spec.type == MeasureType.glucose && all.isNotEmpty)
            TrackerSection(
              title: l.glucose_by_context,
              subtitle: l.glucose_by_context_sub,
              child: Column(
                children: [
                  for (final c in GlucoseContext.values)
                    if (all.any((m) => GlucoseContext.byName(m.tag) == c))
                      _ContextRow(context: c, readings: all, spec: spec),
                ],
              ),
            ),
          if (all.isNotEmpty)
            TrackerSection(
              title: l.bp_readings,
              child: Column(
                children: [
                  for (final m in all.reversed.take(60))
                    _ReadingRow(
                      m: m,
                      spec: spec,
                      onEdit: m.fromHealth
                          ? null
                          : () async {
                              final r = await showMeasureEntry(
                                context,
                                spec,
                                color: color,
                                initial: m,
                              );
                              if (r == null) return;
                              await saveMeasurement(
                                habits,
                                habit,
                                spec.type,
                                r.$1,
                              );
                            },
                      onDelete: () async {
                        await Measurements.remove(spec.type, m.id);
                        await syncMeasureDay(habits, habit, spec.type, m.at);
                      },
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ContextRow extends StatelessWidget {
  const _ContextRow({
    required this.context,
    required this.readings,
    required this.spec,
  });

  final GlucoseContext context;
  final List<Measurement> readings;
  final MeasureSpec spec;

  @override
  Widget build(BuildContext ctx) {
    final list = readings
        .where((m) => GlucoseContext.byName(m.tag) == context)
        .toList();
    final inRange = list.where((m) => spec.alert(m) == null).length;
    final avg = list.map((m) => m.value).reduce((a, b) => a + b) / list.length;
    final (lo, hi) = context.range;
    final share = inRange / list.length;
    const good = Color(0xFF30D158);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  glucoseContextLabel(ctx, context),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${spec.format(lo)}–${spec.format(hi)} ${spec.unit}',
                  style: TextStyle(fontSize: 11.5, color: ctx.tokens.muted),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              'Ø ${spec.format(avg)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(
            width: 60,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: share,
                minHeight: 6,
                color: good,
                backgroundColor: const Color(
                  0xFFE53935,
                ).withValues(alpha: 0.35),
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              '${(share * 100).round()} %',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12, color: ctx.tokens.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadingRow extends StatelessWidget {
  const _ReadingRow({
    required this.m,
    required this.spec,
    required this.onEdit,
    required this.onDelete,
  });

  final Measurement m;
  final MeasureSpec spec;
  final VoidCallback? onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final muted = context.tokens.muted;
    final when =
        '${DateFormat.MMMEd(locale).format(m.at)}, ${formatTime(context, m.at)}';
    final extra = [
      if (spec.type == MeasureType.glucose)
        glucoseContextLabel(context, GlucoseContext.byName(m.tag)),
      if (m.fromHealth) 'Health Connect',
      if (m.note.isNotEmpty) m.note,
    ];
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 34,
              decoration: BoxDecoration(
                color: spec.alert(m) ?? muted.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${spec.format(m.value)} ${spec.unit}',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    [when, ...extra].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: context.l10n.delete,
              visualDensity: VisualDensity.compact,
              icon: Icon(LucideIcons.trash2, size: 18, color: muted),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
