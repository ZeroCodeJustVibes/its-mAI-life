// its mAI life: deleting a habit for good, with its history, notes and
// focus sessions, from anywhere a habit can be archived.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/utils/app_snackbar.dart';
import 'package:its_mai_life/core/widgets/app_confirm_dialog.dart';
import 'package:its_mai_life/features/focus/state/focus_controller.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/habits/state/notes_controller.dart';

/// Asks first; true when the habit was deleted.
Future<bool> deleteHabitForever(BuildContext context, Habit habit) async {
  final l = context.l10n;
  final confirmed = await showAppConfirmDialog(
    context,
    title: l.delete_forever,
    message: l.delete_forever_body(habit.name),
    confirmLabel: l.delete,
  );
  if (confirmed != true || !context.mounted) return false;
  final notes = context.read<NotesController>();
  final focus = context.read<FocusController>();
  await context.read<HabitsController>().remove(habit.id);
  notes.reload();
  focus.reload();
  if (context.mounted) AppSnackbar.success(context, l.deleted_forever);
  return true;
}
