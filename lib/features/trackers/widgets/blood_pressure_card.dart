// its mAI life: the blood pressure tracker's card on Today and the sheet
// a reading is entered in.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/trackers/data/blood_pressure.dart';
import 'package:its_mai_life/features/trackers/pages/blood_pressure_page.dart';

Color bpCategoryColor(BpCategory c) => switch (c) {
  BpCategory.optimal => const Color(0xFF30D158),
  BpCategory.normal => const Color(0xFF8BC34A),
  BpCategory.highNormal => const Color(0xFFFFC107),
  BpCategory.grade1 => const Color(0xFFFF9500),
  BpCategory.grade2 => const Color(0xFFFF5722),
  BpCategory.grade3 => const Color(0xFFE53935),
};

String bpCategoryLabel(BuildContext context, BpCategory c) {
  final l = context.l10n;
  return switch (c) {
    BpCategory.optimal => l.bp_cat_optimal,
    BpCategory.normal => l.bp_cat_normal,
    BpCategory.highNormal => l.bp_cat_high_normal,
    BpCategory.grade1 => l.bp_cat_grade1,
    BpCategory.grade2 => l.bp_cat_grade2,
    BpCategory.grade3 => l.bp_cat_grade3,
  };
}

class BpCategoryChip extends StatelessWidget {
  const BpCategoryChip({super.key, required this.category});

  final BpCategory category;

  @override
  Widget build(BuildContext context) {
    final color = bpCategoryColor(category);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            bpCategoryLabel(context, category),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color.lerp(
                color,
                Theme.of(context).colorScheme.onSurface,
                0.25,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Saves a reading and puts the day's last systolic value on the habit,
/// so the habit's calendar shows the days you measured.
Future<void> saveBpReading(
  HabitsController habits,
  Habit habit,
  BpReading reading,
) async {
  await BloodPressure.save(reading);
  await syncBpDay(habits, habit, reading.at);
}

Future<void> syncBpDay(
  HabitsController habits,
  Habit habit,
  DateTime at,
) async {
  final day = at.atMidnight;
  final same = BloodPressure.all()
      .where((r) => r.at.atMidnight == day)
      .toList();
  await habits.setProgress(
    habit.id,
    day,
    same.isEmpty ? 0 : same.last.systolic.toDouble(),
  );
}

/// Asks for a reading: systolic, diastolic, pulse, time and a note.
Future<BpReading?> showBpEntrySheet(
  BuildContext context, {
  required Color color,
  BpReading? initial,
}) => showModalBottomSheet<BpReading>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _BpEntrySheet(color: color, initial: initial),
);

class _BpEntrySheet extends StatefulWidget {
  const _BpEntrySheet({required this.color, this.initial});

  final Color color;
  final BpReading? initial;

  @override
  State<_BpEntrySheet> createState() => _BpEntrySheetState();
}

class _BpEntrySheetState extends State<_BpEntrySheet> {
  late final _sys = TextEditingController(text: _initial((r) => r.systolic));
  late final _dia = TextEditingController(text: _initial((r) => r.diastolic));
  late final _pulse = TextEditingController(text: _initial((r) => r.pulse));
  late final _note = TextEditingController(text: widget.initial?.note ?? '');
  late DateTime _at = widget.initial?.at ?? DateTime.now();

  String _initial(int? Function(BpReading) of) {
    final r = widget.initial;
    final v = r == null ? null : of(r);
    return v?.toString() ?? '';
  }

  @override
  void dispose() {
    _sys.dispose();
    _dia.dispose();
    _pulse.dispose();
    _note.dispose();
    super.dispose();
  }

  int? get _sysValue => int.tryParse(_sys.text);
  int? get _diaValue => int.tryParse(_dia.text);
  int? get _pulseValue => int.tryParse(_pulse.text);

  bool get _valid {
    final s = _sysValue;
    final d = _diaValue;
    if (s == null || d == null) return false;
    if (_pulse.text.isNotEmpty && _pulseValue == null) return false;
    return BpReading.valid(s, d, _pulseValue);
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
    setState(() {
      _at = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  void _save() {
    Navigator.pop(
      context,
      BpReading(
        id:
            widget.initial?.id ??
            DateTime.now().microsecondsSinceEpoch.toRadixString(36),
        at: _at,
        systolic: _sysValue!,
        diastolic: _diaValue!,
        pulse: _pulseValue,
        note: _note.text.trim(),
      ),
    );
  }

  Widget _field(
    TextEditingController c,
    String label,
    String unit, {
    bool autofocus = false,
  }) => Expanded(
    child: TextField(
      controller: c,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(3),
      ],
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        helperText: unit,
        floatingLabelAlignment: FloatingLabelAlignment.center,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final s = _sysValue;
    final d = _diaValue;
    final preview = _valid
        ? BpReading(id: '', at: _at, systolic: s!, diastolic: d!).category
        : null;
    final showError = s != null && d != null && !_valid;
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
            widget.initial == null ? l.bp_add : l.bp_edit,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _field(
                _sys,
                l.bp_systolic,
                'mmHg',
                autofocus: widget.initial == null,
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 14, 8, 0),
                child: Text(
                  '/',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w300),
                ),
              ),
              _field(_dia, l.bp_diastolic, 'mmHg'),
              const SizedBox(width: 12),
              _field(_pulse, l.bp_pulse, 'bpm'),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 26,
            child: Align(
              alignment: Alignment.centerLeft,
              child: preview != null
                  ? BpCategoryChip(category: preview)
                  : showError
                  ? Text(
                      l.bp_invalid,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    )
                  : null,
            ),
          ),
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
            onPressed: _valid ? _save : null,
            child: Text(l.save),
          ),
        ],
      ),
    );
  }
}

String formatTime(BuildContext context, DateTime t) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(t),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// Today's card: the latest reading, its category, the last two weeks as
/// small bars and a button to add a reading.
class BloodPressureCard extends StatelessWidget {
  const BloodPressureCard({super.key, required this.habit});

  final Habit habit;

  Future<void> _add(BuildContext context) async {
    final habits = context.read<HabitsController>();
    final r = await showBpEntrySheet(context, color: habit.color);
    if (r != null) await saveBpReading(habits, habit, r);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ValueListenableBuilder<int>(
      valueListenable: BloodPressure.revision,
      builder: (context, _, _) {
        final all = BloodPressure.all();
        final latest = all.isEmpty ? null : all.last;
        final muted = context.tokens.muted;
        final week = BpSummary.of(
          all.where((r) => DateTime.now().difference(r.at).inDays < 7),
        );
        final locale = Localizations.localeOf(context).toString();
        return SpecialCard(
          habit: habit,
          icon: LucideIcons.activity,
          title: habit.name,
          subtitle: latest == null
              ? l.bp_none
              : l.bp_latest_at(
                  latest.at.atMidnight == AppClock.today()
                      ? formatTime(context, latest.at)
                      : DateFormat.MMMd(locale).format(latest.at),
                ),
          onOpen: () => AppNavigator.push(BloodPressurePage(habitId: habit.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (latest != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${latest.systolic}/${latest.diastolic}',
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        height: 1,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        'mmHg',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                    if (latest.pulse != null) ...[
                      const SizedBox(width: 14),
                      Icon(
                        LucideIcons.heartPulse,
                        size: 15,
                        color: habit.color,
                      ),
                      const SizedBox(width: 4),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 1),
                        child: Text(
                          '${latest.pulse} bpm',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const Spacer(),
                    BpCategoryChip(category: latest.category),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 46,
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _BpMiniPainter(
                      readings: all,
                      track: muted.withValues(alpha: 0.18),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      week == null
                          ? l.bp_hint
                          : l.bp_week_avg(
                              week.systolic,
                              week.diastolic,
                              week.count,
                            ),
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _add(context),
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

/// The last 14 days, a bar from diastolic to systolic per day coloured by
/// its category.
class _BpMiniPainter extends CustomPainter {
  _BpMiniPainter({required this.readings, required this.track});

  final List<BpReading> readings;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const days = 14;
    final today = AppClock.today();
    final byDay = <int, List<BpReading>>{};
    for (final r in readings) {
      final i = days - 1 - today.difference(r.at.atMidnight).inDays;
      if (i >= 0 && i < days) (byDay[i] ??= []).add(r);
    }
    const lo = 50.0;
    const hi = 190.0;
    final w = size.width / days;
    final bar = (w * 0.45).clamp(3.0, 9.0);
    double y(num v) =>
        size.height - (v.clamp(lo, hi) - lo) / (hi - lo) * size.height;
    for (var i = 0; i < days; i++) {
      final x = w * (i + 0.5);
      final list = byDay[i];
      if (list == null) {
        canvas.drawCircle(
          Offset(x, size.height - 2),
          1.6,
          Paint()..color = track,
        );
        continue;
      }
      final s = BpSummary.of(list)!;
      final cat = BpReading(
        id: '',
        at: today,
        systolic: s.systolic,
        diastolic: s.diastolic,
      ).category;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            x - bar / 2,
            y(s.systolic),
            x + bar / 2,
            y(s.diastolic),
          ),
          Radius.circular(bar / 2),
        ),
        Paint()..color = bpCategoryColor(cat),
      );
    }
  }

  @override
  bool shouldRepaint(_BpMiniPainter old) => old.readings != readings;
}
