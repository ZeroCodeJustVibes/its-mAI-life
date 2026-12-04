// its mAI life: the check-in's two reminders, anchored to the wake time:
// the check-in at + 60 min (past sleep inertia) and a quick pulse at
// + 90 min. Both stay quiet once the day's check-in is done.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/data/reminder.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';

const checkinMainReminder = 'checkin-main';
const checkinFallbackReminder = 'checkin-fallback';
const checkinMainDelay = 60;
const checkinFallbackDelay = 90;

bool hasCheckinReminders(Habit habit) =>
    habit.reminders.any((r) => r.id == checkinMainReminder);

List<Reminder> checkinReminders(
  Habit habit, {
  required bool on,
  required int wakeMinute,
  required String main,
  required String fallback,
}) {
  Reminder at(String id, int delay, String message) {
    final m = (wakeMinute + delay) % (24 * 60);
    return Reminder(
      id: id,
      hour: m ~/ 60,
      minute: m % 60,
      days: const [1, 2, 3, 4, 5, 6, 7],
      message: message,
    );
  }

  return [
    for (final r in habit.reminders)
      if (r.id != checkinMainReminder && r.id != checkinFallbackReminder) r,
    if (on) ...[
      at(checkinMainReminder, checkinMainDelay, main),
      at(checkinFallbackReminder, checkinFallbackDelay, fallback),
    ],
  ];
}

/// Moves the reminders to [wakeMinute] and rewords the main one, if they
/// are on and something changed.
Future<void> alignCheckinReminders(
  HabitsController habits,
  Habit habit, {
  required int wakeMinute,
  required String main,
  required String fallback,
}) async {
  if (!hasCheckinReminders(habit)) return;
  final next = checkinReminders(
    habit,
    on: true,
    wakeMinute: wakeMinute,
    main: main,
    fallback: fallback,
  );
  String key(List<Reminder> list) => [
        for (final r in list) '${r.id}@${r.hour}:${r.minute}:${r.message}',
      ].join('|');
  if (key(next) == key(habit.reminders)) return;
  await habits.update(habit.copyWith(reminders: next));
}
