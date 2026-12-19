// its mAI life: a radar (spider web) chart: one value per axis, as a filled
// shape, with an outlined second shape to compare against.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';

class RadarChart extends StatelessWidget {
  const RadarChart({
    super.key,
    required this.labels,
    required this.values,
    this.compare,
    required this.color,
    this.compareColor,
    this.size = 260,
  });

  final List<String> labels;

  /// One per label, any scale; drawn against the largest of both shapes.
  final List<double> values;
  final List<double>? compare;
  final Color color;
  final Color? compareColor;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: size,
    child: CustomPaint(
      size: Size.infinite,
      painter: _RadarPainter(
        labels: labels,
        values: values,
        compare: compare,
        color: color,
        compareColor: compareColor ?? context.colors.onSurface,
        grid: context.tokens.muted.withValues(alpha: 0.25),
        text: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: context.colors.onSurface),
      ),
    ),
  );
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required this.labels,
    required this.values,
    required this.compare,
    required this.color,
    required this.compareColor,
    required this.grid,
    required this.text,
  });

  final List<String> labels;
  final List<double> values;
  final List<double>? compare;
  final Color color;
  final Color compareColor;
  final Color grid;
  final TextStyle text;

  @override
  void paint(Canvas canvas, Size size) {
    final n = labels.length;
    if (n < 3) return;
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 28;
    final top = [...values, ...?compare].fold(0.0, math.max);
    final scale = top <= 0 ? 0.0 : 1 / top;
    Offset at(int i, double r) {
      final a = -math.pi / 2 + 2 * math.pi * i / n;
      return center + Offset(math.cos(a), math.sin(a)) * r;
    }

    final gridPaint = Paint()
      ..color = grid
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final f in [0.25, 0.5, 0.75, 1.0]) {
      canvas.drawPath(Path()..addPolygon([for (var i = 0; i < n; i++) at(i, radius * f)], true), gridPaint);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawLine(center, at(i, radius), gridPaint);
    }

    Path shape(List<double> v) =>
        Path()..addPolygon([for (var i = 0; i < n; i++) at(i, radius * (v[i] * scale).clamp(0.02, 1.0))], true);

    if (compare case final c? when c.length == n) {
      canvas.drawPath(
        shape(c),
        Paint()
          ..color = compareColor.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
    final mine = shape(values);
    canvas.drawPath(mine, Paint()..color = color.withValues(alpha: 0.3));
    canvas.drawPath(
      mine,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );

    for (var i = 0; i < n; i++) {
      final p = TextPainter(
        text: TextSpan(text: labels[i], style: text),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: 90);
      final o = at(i, radius + 16);
      canvas.save();
      p.paint(canvas, o - Offset(p.width / 2, p.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) =>
      old.values != values || old.compare != compare || old.color != color || old.labels != labels;
}
