// its mAI life: the charts of the tracker pages: daily ranges (heart rate,
// blood pressure), lines (resting heart rate, HRV, pulse), bars (sleep
// length), a hypnogram of one night's stages and bed and wake times.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/services/health_connect.dart';

/// How many days a tracker page shows.
enum TrackerRange {
  twoWeeks(14),
  month(30),
  quarter(90),
  half(180);

  const TrackerRange(this.days);
  final int days;

  String label(BuildContext context) {
    final l = context.l10n;
    return switch (this) {
      TrackerRange.twoWeeks => l.tracker_range_2w,
      TrackerRange.month => l.tracker_range_1m,
      TrackerRange.quarter => l.tracker_range_3m,
      TrackerRange.half => l.tracker_range_6m,
    };
  }
}

class TrackerRangePicker extends StatelessWidget {
  const TrackerRangePicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final TrackerRange value;
  final ValueChanged<TrackerRange> onChanged;

  @override
  Widget build(BuildContext context) => Segmented(
    options: [for (final r in TrackerRange.values) r.label(context)],
    index: value.index,
    onChanged: (i) => onChanged(TrackerRange.values[i]),
  );
}

/// A value span on one day: lowest, highest and an optional middle.
typedef RangePoint = ({double low, double high, double? mid});

/// A horizontal guide line with a label, e.g. a goal or a threshold.
typedef ChartGuide = ({double value, String label, Color color});

class _Axis {
  /// With [zero] the axis starts at 0 however small the values are.
  _Axis(double lo, double hi, {bool zero = false}) {
    if (zero) {
      lo = 0;
      if (hi <= 0) hi = 1;
    } else if (hi - lo < 4) {
      final mid = (hi + lo) / 2;
      lo = mid - 2;
      hi = mid + 2;
    }
    final span = hi - lo;
    final raw = span / 4;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final step = [
      1.0,
      2.0,
      5.0,
      10.0,
    ].map((m) => m * mag).firstWhere((s) => s >= raw, orElse: () => 10 * mag);
    min = (lo / step).floor() * step;
    max = (hi / step).ceil() * step;
    this.step = step;
  }

  late final double min;
  late final double max;
  late final double step;

  double y(double v, Rect r) => r.bottom - (v - min) / (max - min) * r.height;
}

const _left = 34.0;

/// The theme's font for text drawn on the canvas; set when a chart builds.
String? _font;

void _useThemeFont(BuildContext context) => _font =
    DefaultTextStyle.of(context).style.fontFamily ??
    Theme.of(context).textTheme.bodyMedium?.fontFamily;
const _bottom = 18.0;

void _text(
  Canvas canvas,
  String text,
  Offset at,
  Color color, {
  double size = 10,
  TextAlign align = TextAlign.left,
  FontWeight weight = FontWeight.w500,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontWeight: weight,
        fontFamily: _font,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final dx = switch (align) {
    TextAlign.right => at.dx - tp.width,
    TextAlign.center => at.dx - tp.width / 2,
    _ => at.dx,
  };
  tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
}

String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Grid, y labels and the first and last day under the chart.
Rect _frame(
  Canvas canvas,
  Size size,
  _Axis axis,
  Color muted,
  Color grid, {
  String? first,
  String? last,
  String Function(double)? label,
}) {
  final r = Rect.fromLTRB(_left, 6, size.width - 4, size.height - _bottom);
  final line = Paint()
    ..color = grid
    ..strokeWidth = 1;
  for (var v = axis.min; v <= axis.max + axis.step / 2; v += axis.step) {
    final y = axis.y(v, r);
    canvas.drawLine(Offset(r.left, y), Offset(r.right, y), line);
    _text(
      canvas,
      (label ?? _num)(v),
      Offset(r.left - 6, y),
      muted,
      align: TextAlign.right,
    );
  }
  if (first != null) {
    _text(canvas, first, Offset(r.left, size.height - 7), muted);
  }
  if (last != null) {
    _text(
      canvas,
      last,
      Offset(r.right, size.height - 7),
      muted,
      align: TextAlign.right,
    );
  }
  return r;
}

/// A guide's label as a solid pill, readable over bars and lines.
void _pill(Canvas canvas, String text, Offset rightCenter, Color color) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: Colors.white,
        fontSize: 9.5,
        fontWeight: FontWeight.w800,
        fontFamily: _font,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final rect = Rect.fromLTWH(
    rightCenter.dx - tp.width - 10,
    rightCenter.dy - tp.height / 2 - 2,
    tp.width + 10,
    tp.height + 4,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(rect, const Radius.circular(6)),
    Paint()..color = color,
  );
  tp.paint(canvas, Offset(rect.left + 5, rect.top + 2));
}

void _guides(Canvas canvas, Rect r, _Axis axis, List<ChartGuide> guides) {
  for (final g in guides) {
    if (g.value < axis.min || g.value > axis.max) continue;
    final y = axis.y(g.value, r);
    final paint = Paint()
      ..color = g.color.withValues(alpha: 0.7)
      ..strokeWidth = 1.2;
    for (var x = r.left; x < r.right; x += 8) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, r.right), y), paint);
    }
    if (g.label.isNotEmpty) _pill(canvas, g.label, Offset(r.right, y), g.color);
  }
}

int? _indexAt(double dx, double width, int count) {
  if (count == 0) return null;
  final w = (width - _left - 4) / count;
  final i = ((dx - _left) / w).floor();
  return i < 0 || i >= count ? null : i;
}

/// Tappable: tapping a day selects it.
class _Tappable extends StatelessWidget {
  const _Tappable({
    required this.count,
    required this.onSelect,
    required this.child,
  });

  final int count;
  final ValueChanged<int>? onSelect;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: onSelect == null
          ? null
          : (d) {
              final i = _indexAt(d.localPosition.dx, box.maxWidth, count);
              if (i != null) onSelect!(i);
            },
      onHorizontalDragUpdate: onSelect == null
          ? null
          : (d) {
              final i = _indexAt(d.localPosition.dx, box.maxWidth, count);
              if (i != null) onSelect!(i);
            },
      child: child,
    ),
  );
}

String _day(BuildContext context, DateTime d) =>
    DateFormat.MMMd(Localizations.localeOf(context).toString()).format(d);

/// One bar per day from low to high with a dot at the middle value.
class RangeBarChart extends StatelessWidget {
  const RangeBarChart({
    super.key,
    required this.points,
    required this.firstDay,
    required this.color,
    this.selected,
    this.onSelect,
    this.guides = const [],
    this.lowColor,
    this.height = 190,
  });

  /// One per day from [firstDay], null where nothing was measured.
  final List<RangePoint?> points;
  final DateTime firstDay;
  final Color color;
  final int? selected;
  final ValueChanged<int>? onSelect;
  final List<ChartGuide> guides;

  /// Colours the low end differently (blood pressure's diastolic).
  final Color? lowColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    _useThemeFont(context);
    final last = firstDay.add(Duration(days: points.length - 1));
    return _Tappable(
      count: points.length,
      onSelect: onSelect,
      child: SizedBox(
        height: height,
        child: CustomPaint(
          size: Size.infinite,
          painter: _RangePainter(
            points: points,
            color: color,
            lowColor: lowColor,
            selected: selected,
            guides: guides,
            muted: context.tokens.muted,
            grid: Theme.of(
              context,
            ).colorScheme.outlineVariant.withValues(alpha: 0.35),
            first: _day(context, firstDay),
            last: _day(context, last),
          ),
        ),
      ),
    );
  }
}

class _RangePainter extends CustomPainter {
  _RangePainter({
    required this.points,
    required this.color,
    required this.lowColor,
    required this.selected,
    required this.guides,
    required this.muted,
    required this.grid,
    required this.first,
    required this.last,
  });

  final List<RangePoint?> points;
  final Color color;
  final Color? lowColor;
  final int? selected;
  final List<ChartGuide> guides;
  final Color muted;
  final Color grid;
  final String first;
  final String last;

  @override
  void paint(Canvas canvas, Size size) {
    final values = [
      for (final p in points)
        if (p != null) ...[p.low, p.high],
      for (final g in guides) g.value,
    ];
    if (values.isEmpty) return;
    final axis = _Axis(values.reduce(math.min), values.reduce(math.max));
    final r = _frame(canvas, size, axis, muted, grid, first: first, last: last);
    final w = r.width / points.length;
    final bar = math.min(w * 0.55, 12.0);
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      if (p == null) continue;
      final x = r.left + w * (i + 0.5);
      final strong = selected == null || selected == i;
      final top = axis.y(p.high, r);
      final bottom = axis.y(p.low, r);
      final rr = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          x - bar / 2,
          top,
          x + bar / 2,
          math.max(bottom, top + bar),
        ),
        Radius.circular(bar / 2),
      );
      if (lowColor != null) {
        canvas.drawRRect(
          rr,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withValues(alpha: strong ? 0.95 : 0.35),
                lowColor!.withValues(alpha: strong ? 0.95 : 0.35),
              ],
            ).createShader(rr.outerRect),
        );
      } else {
        canvas.drawRRect(
          rr,
          Paint()..color = color.withValues(alpha: strong ? 0.55 : 0.22),
        );
      }
      if (p.mid case final mid?) {
        canvas.drawCircle(
          Offset(x, axis.y(mid, r)),
          math.max(2.2, bar * 0.36),
          Paint()..color = strong ? color : color.withValues(alpha: 0.5),
        );
      }
      if (selected == i) {
        canvas.drawCircle(
          Offset(x, axis.y(p.mid ?? p.high, r)),
          math.max(2.2, bar * 0.36) * 0.5,
          Paint()..color = Colors.white,
        );
      }
    }
    _guides(canvas, r, axis, guides);
  }

  @override
  bool shouldRepaint(_RangePainter old) =>
      old.points != points || old.selected != selected || old.color != color;
}

/// A line through daily values, with gaps where a day has none.
class LineSeriesChart extends StatelessWidget {
  const LineSeriesChart({
    super.key,
    required this.values,
    required this.firstDay,
    required this.color,
    this.selected,
    this.onSelect,
    this.guides = const [],
    this.height = 150,
    this.fill = true,
    this.secondary,
    this.bridge = false,
  });

  /// Joins readings across days without one, for sparse measurements.
  final bool bridge;

  final List<double?> values;

  /// A second, faint line on the same axis, e.g. a 7-day average.
  final List<double?>? secondary;
  final DateTime firstDay;
  final Color color;
  final int? selected;
  final ValueChanged<int>? onSelect;
  final List<ChartGuide> guides;
  final double height;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    _useThemeFont(context);
    final last = firstDay.add(Duration(days: values.length - 1));
    return _Tappable(
      count: values.length,
      onSelect: onSelect,
      child: SizedBox(
        height: height,
        child: CustomPaint(
          size: Size.infinite,
          painter: _LinePainter(
            values: values,
            secondary: secondary,
            bridge: bridge,
            color: color,
            selected: selected,
            guides: guides,
            fill: fill,
            muted: context.tokens.muted,
            grid: Theme.of(
              context,
            ).colorScheme.outlineVariant.withValues(alpha: 0.35),
            first: _day(context, firstDay),
            last: _day(context, last),
          ),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.values,
    this.secondary,
    this.bridge = false,
    required this.color,
    required this.selected,
    required this.guides,
    required this.fill,
    required this.muted,
    required this.grid,
    required this.first,
    required this.last,
  });

  final List<double?> values;
  final List<double?>? secondary;
  final bool bridge;
  final Color color;
  final int? selected;
  final List<ChartGuide> guides;
  final bool fill;
  final Color muted;
  final Color grid;
  final String first;
  final String last;

  @override
  void paint(Canvas canvas, Size size) {
    final present = [
      for (final v in values) ?v,
      for (final v in secondary ?? const <double?>[]) ?v,
      for (final g in guides) g.value,
    ];
    if (present.isEmpty) return;
    final axis = _Axis(present.reduce(math.min), present.reduce(math.max));
    final r = _frame(canvas, size, axis, muted, grid, first: first, last: last);
    _guides(canvas, r, axis, guides);
    if (secondary case final sec?) {
      final w2 = r.width / sec.length;
      final faint = Paint()
        ..color = color.withValues(alpha: 0.4)
        ..strokeWidth = 5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      final path = Path();
      var on = false;
      for (var i = 0; i < sec.length; i++) {
        final v = sec[i];
        if (v == null) continue;
        final p = Offset(r.left + w2 * (i + 0.5), axis.y(v, r));
        on ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
        on = true;
      }
      canvas.drawPath(path, faint);
    }
    final w = r.width / values.length;
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    var segment = <Offset>[];
    void flush() {
      if (segment.length >= 2) {
        final path = Path()..moveTo(segment.first.dx, segment.first.dy);
        for (final p in segment.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        if (fill) {
          final area = Path.from(path)
            ..lineTo(segment.last.dx, r.bottom)
            ..lineTo(segment.first.dx, r.bottom)
            ..close();
          canvas.drawPath(
            area,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: 0.28),
                  color.withValues(alpha: 0),
                ],
              ).createShader(r),
          );
        }
        canvas.drawPath(path, stroke);
      }
      for (final p in segment) {
        if (values.length <= 31 || segment.length == 1 || bridge && values.where((v) => v != null).length <= 40) {
          canvas.drawCircle(p, 2.6, Paint()..color = color);
        }
      }
      segment = [];
    }

    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) {
        if (!bridge) flush();
        continue;
      }
      segment.add(Offset(r.left + w * (i + 0.5), axis.y(v, r)));
    }
    flush();
    if (selected case final s? when s < values.length && values[s] != null) {
      final p = Offset(r.left + w * (s + 0.5), axis.y(values[s]!, r));
      canvas.drawLine(
        Offset(p.dx, r.top),
        Offset(p.dx, r.bottom),
        Paint()
          ..color = color.withValues(alpha: 0.3)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(p, 5, Paint()..color = color);
      canvas.drawCircle(p, 2.4, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values || old.selected != selected || old.color != color;
}

/// One bar per day, full colour when it reached [goal].
class GoalBarChart extends StatelessWidget {
  const GoalBarChart({
    super.key,
    required this.values,
    required this.firstDay,
    required this.color,
    required this.goal,
    this.goalLabel = '',
    this.selected,
    this.onSelect,
    this.height = 160,
    this.label,
    this.overIsBad = false,
  });

  /// The goal is a limit: bars above it are marked instead.
  final bool overIsBad;

  final List<double?> values;
  final DateTime firstDay;
  final Color color;
  final double goal;
  final String goalLabel;
  final int? selected;
  final ValueChanged<int>? onSelect;
  final double height;
  final String Function(double)? label;

  @override
  Widget build(BuildContext context) {
    _useThemeFont(context);
    final last = firstDay.add(Duration(days: values.length - 1));
    return _Tappable(
      count: values.length,
      onSelect: onSelect,
      child: SizedBox(
        height: height,
        child: CustomPaint(
          size: Size.infinite,
          painter: _BarPainter(
            values: values,
            overIsBad: overIsBad,
            color: color,
            goal: goal,
            goalLabel: goalLabel,
            selected: selected,
            label: label,
            muted: context.tokens.muted,
            grid: Theme.of(
              context,
            ).colorScheme.outlineVariant.withValues(alpha: 0.35),
            first: _day(context, firstDay),
            last: _day(context, last),
          ),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  final bool overIsBad;

  _BarPainter({
    required this.values,
    this.overIsBad = false,
    required this.color,
    required this.goal,
    required this.goalLabel,
    required this.selected,
    required this.label,
    required this.muted,
    required this.grid,
    required this.first,
    required this.last,
  });

  final List<double?> values;
  final Color color;
  final double goal;
  final String goalLabel;
  final int? selected;
  final String Function(double)? label;
  final Color muted;
  final Color grid;
  final String first;
  final String last;

  @override
  void paint(Canvas canvas, Size size) {
    final present = [for (final v in values) ?v];
    final top = math.max(
      goal,
      present.isEmpty ? goal : present.reduce(math.max),
    );
    if (top <= 0) return;
    final axis = _Axis(0, top * 1.08, zero: true);
    final r = _frame(
      canvas,
      size,
      axis,
      muted,
      grid,
      first: first,
      last: last,
      label: label,
    );
    final w = r.width / values.length;
    final bar = math.min(w * 0.62, 18.0);
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null || v <= 0) continue;
      final x = r.left + w * (i + 0.5);
      final strong = selected == null || selected == i;
      final met = goal <= 0 || (overIsBad ? v <= goal : v >= goal);
      final barColor = overIsBad && !met ? const Color(0xFFFF9500) : color;
      final rr = RRect.fromRectAndCorners(
        Rect.fromLTRB(x - bar / 2, axis.y(v, r), x + bar / 2, r.bottom),
        topLeft: Radius.circular(bar / 3),
        topRight: Radius.circular(bar / 3),
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..color = barColor.withValues(
            alpha: (met || overIsBad ? 0.95 : 0.45) * (strong ? 1 : 0.45),
          ),
      );
    }
    _guides(canvas, r, axis, [
      if (goal > 0) (value: goal, label: goalLabel, color: color),
    ]);
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.values != values || old.selected != selected || old.goal != goal;
}

/// Stage levels of a hypnogram, top to bottom.
int _level(int type) => switch (type) {
  SleepStage.awake || SleepStage.awakeInBed || SleepStage.outOfBed => 0,
  SleepStage.rem => 1,
  SleepStage.deep => 3,
  _ => 2,
};

Color stageColor(int type, Color color) => switch (_level(type)) {
  0 => const Color(0xFFFFB74D),
  1 => Color.lerp(color, Colors.white, 0.35)!,
  3 => Color.lerp(color, Colors.black, 0.35)!,
  _ => color,
};

/// One night's stages over time: awake, REM, light and deep.
class Hypnogram extends StatelessWidget {
  const Hypnogram({super.key, required this.night, required this.color});

  final SleepNight night;
  final Color color;

  @override
  Widget build(BuildContext context) {
    _useThemeFont(context);
    final l = context.l10n;
    return SizedBox(
      height: 150,
      child: CustomPaint(
        size: Size.infinite,
        painter: _HypnoPainter(
          night: night,
          color: color,
          labels: [
            l.sleep_stage_awake,
            l.sleep_stage_rem,
            l.sleep_stage_light,
            l.sleep_stage_deep,
          ],
          muted: context.tokens.muted,
          grid: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: 0.35),
          use24: MediaQuery.alwaysUse24HourFormatOf(context),
        ),
      ),
    );
  }
}

class _HypnoPainter extends CustomPainter {
  _HypnoPainter({
    required this.night,
    required this.color,
    required this.labels,
    required this.muted,
    required this.grid,
    required this.use24,
  });

  final SleepNight night;
  final Color color;
  final List<String> labels;
  final Color muted;
  final Color grid;
  final bool use24;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 46.0;
    final r = Rect.fromLTRB(left, 4, size.width - 4, size.height - _bottom);
    final rowH = r.height / 4;
    final total = math.max(1, night.inBedMinutes);
    for (var i = 0; i < 4; i++) {
      final y = r.top + rowH * (i + 0.5);
      canvas.drawLine(
        Offset(r.left, y),
        Offset(r.right, y),
        Paint()
          ..color = grid
          ..strokeWidth = 1,
      );
      _text(
        canvas,
        labels[i],
        Offset(r.left - 6, y),
        muted,
        align: TextAlign.right,
      );
    }
    double x(int minute) => r.left + r.width * minute / total;
    Offset? previous;
    for (final s in night.stages) {
      final level = _level(s.type);
      final top = r.top + rowH * level + rowH * 0.18;
      final rect = Rect.fromLTRB(
        x(s.from),
        top,
        math.max(x(s.to), x(s.from) + 1.5),
        top + rowH * 0.64,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = stageColor(s.type, color),
      );
      final here = Offset(rect.left, rect.center.dy);
      if (previous != null) {
        canvas.drawLine(
          previous,
          here,
          Paint()
            ..color = color.withValues(alpha: 0.35)
            ..strokeWidth = 1,
        );
      }
      previous = Offset(rect.right, rect.center.dy);
    }
    String hm(DateTime t) =>
        use24 ? DateFormat.Hm().format(t) : DateFormat.jm().format(t);
    _text(canvas, hm(night.start), Offset(r.left, size.height - 7), muted);
    _text(
      canvas,
      hm(night.end),
      Offset(r.right, size.height - 7),
      muted,
      align: TextAlign.right,
    );
  }

  @override
  bool shouldRepaint(_HypnoPainter old) =>
      old.night != night || old.color != color;
}

/// Each night from bedtime to wake time on a clock axis, with the goal
/// bedtime and wake time as lines.
class SleepTimesChart extends StatelessWidget {
  const SleepTimesChart({
    super.key,
    required this.nights,
    required this.firstDay,
    required this.goals,
    required this.color,
    this.selected,
    this.onSelect,
  });

  /// One per day from [firstDay], null without a night.
  final List<SleepNight?> nights;
  final DateTime firstDay;
  final SleepGoals goals;
  final Color color;
  final int? selected;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    _useThemeFont(context);
    final last = firstDay.add(Duration(days: nights.length - 1));
    final l = context.l10n;
    return _Tappable(
      count: nights.length,
      onSelect: onSelect,
      child: SizedBox(
        height: 200,
        child: CustomPaint(
          size: Size.infinite,
          painter: _TimesPainter(
            nights: nights,
            goals: goals,
            color: color,
            selected: selected,
            bedLabel: l.sleep_goal_bed_short,
            wakeLabel: l.sleep_goal_wake_short,
            muted: context.tokens.muted,
            grid: Theme.of(
              context,
            ).colorScheme.outlineVariant.withValues(alpha: 0.35),
            first: _day(context, firstDay),
            last: _day(context, last),
          ),
        ),
      ),
    );
  }
}

class _TimesPainter extends CustomPainter {
  _TimesPainter({
    required this.nights,
    required this.goals,
    required this.color,
    required this.selected,
    required this.bedLabel,
    required this.wakeLabel,
    required this.muted,
    required this.grid,
    required this.first,
    required this.last,
  });

  final List<SleepNight?> nights;
  final SleepGoals goals;
  final Color color;
  final int? selected;
  final String bedLabel;
  final String wakeLabel;
  final Color muted;
  final Color grid;
  final String first;
  final String last;

  @override
  void paint(Canvas canvas, Size size) {
    // Minutes from midnight, earliest bedtime on top.
    final values = [
      for (final n in nights)
        if (n != null) ...[n.bedMinute.toDouble(), n.wakeMinute.toDouble()],
      goals.bedRelative.toDouble(),
      goals.wakeMinute.toDouble(),
    ];
    var lo = values.reduce(math.min) - 30;
    var hi = values.reduce(math.max) + 30;
    lo = (lo / 60).floor() * 60.0;
    hi = (hi / 60).ceil() * 60.0;
    final r = Rect.fromLTRB(_left, 6, size.width - 4, size.height - _bottom);
    double y(double m) => r.top + (m - lo) / (hi - lo) * r.height;
    final step = (hi - lo) > 10 * 60 ? 180.0 : 120.0;
    for (var m = lo; m <= hi; m += step) {
      canvas.drawLine(
        Offset(r.left, y(m)),
        Offset(r.right, y(m)),
        Paint()
          ..color = grid
          ..strokeWidth = 1,
      );
      final h = ((m / 60).round() % 24 + 24) % 24;
      _text(
        canvas,
        '${h.toString().padLeft(2, '0')}:00',
        Offset(r.left - 6, y(m)),
        muted,
        align: TextAlign.right,
      );
    }
    void goal(double m, String label) {
      final paint = Paint()
        ..color = color.withValues(alpha: 0.75)
        ..strokeWidth = 1.2;
      for (var x = r.left; x < r.right; x += 8) {
        canvas.drawLine(
          Offset(x, y(m)),
          Offset(math.min(x + 4, r.right), y(m)),
          paint,
        );
      }
      _pill(canvas, label, Offset(r.right, y(m)), color);
    }

    goal(goals.bedRelative.toDouble(), bedLabel);
    goal(goals.wakeMinute.toDouble(), wakeLabel);
    final w = r.width / nights.length;
    final bar = math.min(w * 0.55, 12.0);
    for (var i = 0; i < nights.length; i++) {
      final n = nights[i];
      if (n == null) continue;
      final x = r.left + w * (i + 0.5);
      final strong = selected == null || selected == i;
      final onTime = goals.onTime(n);
      final rect = Rect.fromLTRB(
        x - bar / 2,
        y(n.bedMinute.toDouble()),
        x + bar / 2,
        y(n.wakeMinute.toDouble()),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(bar / 2)),
        Paint()
          ..color = color.withValues(
            alpha: (onTime ? 0.9 : 0.4) * (strong ? 1 : 0.45),
          ),
      );
    }
    _text(canvas, first, Offset(r.left, size.height - 7), muted);
    _text(
      canvas,
      last,
      Offset(r.right, size.height - 7),
      muted,
      align: TextAlign.right,
    );
  }

  @override
  bool shouldRepaint(_TimesPainter old) =>
      old.nights != nights || old.selected != selected || old.goals != goals;
}

/// A titled block on a tracker page.
class TrackerSection extends StatelessWidget {
  const TrackerSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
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
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}

/// A big number with a small label, for the top of a tracker page.
class TrackerStat extends StatelessWidget {
  const TrackerStat({
    super.key,
    required this.value,
    required this.label,
    required this.color,
    this.strong = false,
    this.onTap,
  });

  /// Opens more about the value.
  final VoidCallback? onTap;

  final String value;
  final String label;
  final Color color;
  final bool strong;

  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: strong ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          FittedBox(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: strong ? color : null,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(fontSize: 11, color: context.tokens.muted),
          ),
        ],
      ),
    ),
  ),
  );
}

/// A row of [TrackerStat]s with even gaps.
class TrackerStats extends StatelessWidget {
  const TrackerStats({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          c,
        ],
      ],
    ),
  );
}

/// Seconds as 0:00 or 1:05:00.
String clockLabel(double seconds) {
  final s = seconds.round();
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  return h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}'
      : '$m:${sec.toString().padLeft(2, '0')}';
}

/// One value over the time of a workout (heart rate, pace…). Dragging moves
/// a [cursor] shared by all charts of the workout.
class CourseChart extends StatelessWidget {
  const CourseChart({
    super.key,
    required this.points,
    required this.length,
    required this.color,
    required this.cursor,
    required this.format,
    this.invert = false,
    this.bands = const [],
    this.guides = const [],
    this.zero = false,
    this.height = 150,
    this.timeLabel = clockLabel,
    this.gap,
  });

  /// (seconds, value), sorted by time.
  final List<(double, double)> points;

  /// The length of the workout in seconds.
  final double length;
  final Color color;
  final ValueNotifier<double?> cursor;
  final String Function(double) format;

  /// Higher values lower down, as for pace.
  final bool invert;

  /// Coloured stripes behind the line, such as heart rate zones.
  final List<(double, double, Color)> bands;
  final List<ChartGuide> guides;
  final bool zero;
  final double height;

  /// How a time on the x axis and under the cursor reads.
  final String Function(double) timeLabel;

  /// Seconds between two points beyond which the line breaks.
  final double? gap;

  void _move(double dx, double width) {
    final w = width - _left - 4;
    cursor.value = ((dx - _left) / w * length).clamp(0, length).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    _useThemeFont(context);
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _move(d.localPosition.dx, box.maxWidth),
        onHorizontalDragStart: (d) => _move(d.localPosition.dx, box.maxWidth),
        onHorizontalDragUpdate: (d) => _move(d.localPosition.dx, box.maxWidth),
        onHorizontalDragEnd: (_) => cursor.value = null,
        onTapUp: (_) {},
        child: ValueListenableBuilder<double?>(
          valueListenable: cursor,
          builder: (context, at, _) => CustomPaint(
            size: Size(box.maxWidth, height),
            painter: _CoursePainter(
              points: points,
              length: length,
              color: color,
              at: at,
              format: format,
              invert: invert,
              bands: bands,
              guides: guides,
              zero: zero,
              muted: context.tokens.muted,
              grid: context.tokens.muted.withValues(alpha: 0.15),
              timeLabel: timeLabel,
              gap: gap,
            ),
          ),
        ),
      ),
    );
  }
}

class _CoursePainter extends CustomPainter {
  _CoursePainter({
    this.timeLabel = clockLabel,
    this.gap,
    required this.points,
    required this.length,
    required this.color,
    required this.at,
    required this.format,
    required this.invert,
    required this.bands,
    required this.guides,
    required this.zero,
    required this.muted,
    required this.grid,
  });

  final List<(double, double)> points;
  final double length;
  final Color color;
  final double? at;
  final String Function(double) format;
  final bool invert;
  final List<(double, double, Color)> bands;
  final List<ChartGuide> guides;
  final bool zero;
  final Color muted;
  final Color grid;
  final String Function(double) timeLabel;
  final double? gap;

  @override
  void paint(Canvas canvas, Size size) {
    if (this.points.isEmpty || length <= 0) return;
    // Inverted values are drawn negated, so the axis labels stay right.
    final points = invert
        ? [for (final p in this.points) (p.$1, -p.$2)]
        : this.points;
    String format(double v) => this.format(invert ? -v : v);
    // The axis leaves out the outer 2 %, so a GPS spike does not flatten
    // the rest.
    final sorted = [for (final p in points) p.$2]..sort();
    final lo = sorted[(sorted.length * 0.02).floor()];
    final hi = sorted[math.min(sorted.length - 1, (sorted.length * 0.98).ceil())];
    final axis = _Axis(lo, hi, zero: zero);
    final r = _frame(
      canvas,
      size,
      axis,
      muted,
      grid,
      first: timeLabel(0),
      last: timeLabel(length),
      label: (v) => format(v),
    );
    double y(double v) {
      final f = ((v.clamp(axis.min, axis.max) - axis.min) /
              (axis.max - axis.min))
          .toDouble();
      return r.bottom - f * r.height;
    }

    double x(double t) => r.left + t / length * r.width;

    canvas.save();
    canvas.clipRect(r);
    for (final (from, to, c) in bands) {
      final a = y(invert ? -from : from);
      final b = y(invert ? -to : to);
      canvas.drawRect(
        Rect.fromLTRB(r.left, math.min(a, b), r.right, math.max(a, b)),
        Paint()..color = c.withValues(alpha: 0.08),
      );
    }
    final path = Path();
    final area = Path();
    final gap = this.gap;
    for (final (i, p) in points.indexed) {
      final o = Offset(x(p.$1), y(p.$2));
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
        area.moveTo(o.dx, r.bottom);
        area.lineTo(o.dx, o.dy);
      } else if (gap != null && p.$1 - points[i - 1].$1 > gap) {
        // No readings for a while: break the line.
        final prev = x(points[i - 1].$1);
        area
          ..lineTo(prev, r.bottom)
          ..lineTo(o.dx, r.bottom)
          ..lineTo(o.dx, o.dy);
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
        area.lineTo(o.dx, o.dy);
      }
    }
    area
      ..lineTo(x(points.last.$1), r.bottom)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.3), color.withValues(alpha: 0.02)],
        ).createShader(r),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
    _guides(canvas, r, axis, guides);

    final t = at;
    if (t == null) return;
    // The point nearest to the cursor.
    var best = points.first;
    for (final p in points) {
      if ((p.$1 - t).abs() < (best.$1 - t).abs()) best = p;
    }
    final cx = x(best.$1);
    final cy = y(best.$2);
    canvas.drawLine(
      Offset(cx, r.top),
      Offset(cx, r.bottom),
      Paint()
        ..color = muted
        ..strokeWidth = 1,
    );
    canvas.drawCircle(Offset(cx, cy), 4.5, Paint()..color = color);
    canvas.drawCircle(
      Offset(cx, cy),
      4.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    final text = '${format(best.$2)} · ${timeLabel(best.$1)}';
    final right = math.min(
      r.right,
      math.max(r.left + 90, cx + 45),
    );
    _pill(canvas, text, Offset(right, r.top + 8), color);
  }

  @override
  bool shouldRepaint(_CoursePainter old) =>
      old.at != at || old.points != points || old.color != color;
}
