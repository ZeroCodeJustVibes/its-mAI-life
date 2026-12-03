import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/app_confirm_dialog.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';

Future<bool> confirmUnscheduledDay(
  BuildContext context, {
  required Habit habit,
  required DateTime date,
}) async {
  if (habit.kind == HabitKind.negative ||
      habit.completions.containsKey(date.dayKey) ||
      !habit.isOffDay(date)) {
    return true;
  }

  final locale = Localizations.localeOf(context).toString();
  final onVacation = habit.vacations.any((v) => v.contains(date));
  final confirmed = await showAppConfirmDialog(
    context,
    title: onVacation
        ? context.l10n.paused_day_title
        : context.l10n.unscheduled_title,
    message: onVacation
        ? context.l10n.paused_day_body(
            DateFormat.MMMMEEEEd(locale).format(date),
          )
        : context.l10n.unscheduled_body(
            habit.interval == HabitInterval.weekdays
                ? DateFormat.EEEE(locale).format(date)
                : DateFormat.MMMMEEEEd(locale).format(date),
          ),
    confirmLabel: context.l10n.unscheduled_confirm,
    icon: LucideIcons.calendarOff,
    danger: false,
  );
  return confirmed == true;
}
