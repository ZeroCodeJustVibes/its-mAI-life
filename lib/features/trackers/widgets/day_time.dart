// its mAI life: a day and time for entries logged late: today keeps the
// time now, a past day starts at noon; both can be changed.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart' show formatTime;

/// Now on today (or without a [day]), noon on a past day.
DateTime atOnDay(DateTime? day) {
  final now = DateTime.now();
  if (day == null || day.atMidnight == now.atMidnight) return now;
  return day.atMidnight.add(const Duration(hours: 12));
}

/// The time alone for today, with the date for another day.
String whenText(BuildContext context, DateTime at) {
  if (at.atMidnight == DateTime.now().atMidnight) return formatTime(context, at);
  return '${DateFormat.MMMEd(Localizations.localeOf(context).toString()).format(at)} · ${formatTime(context, at)}';
}

/// Asks for a day (up to today) and then a time; null when cancelled.
Future<DateTime?> pickDayTime(BuildContext context, DateTime at) async {
  final d = await showDatePicker(
    context: context,
    initialDate: at,
    firstDate: DateTime(2020),
    lastDate: DateTime.now(),
  );
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(at));
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

/// Asks for a past day (or today) to log for.
Future<DateTime?> pickLogDay(BuildContext context) async {
  final now = DateTime.now();
  final d = await showDatePicker(
    context: context,
    initialDate: now.subtract(const Duration(days: 1)),
    firstDate: DateTime(2020),
    lastDate: now,
  );
  return d?.atMidnight;
}
