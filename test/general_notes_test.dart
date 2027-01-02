import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit_note.dart';
import 'package:its_mai_life/features/habits/pages/all_notes_page.dart';
import 'package:its_mai_life/features/habits/pages/note_editor_page.dart';
import 'package:its_mai_life/features/habits/state/notes_controller.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('a general note for the day sits among the habit notes, under General', (tester) async {
    await seedHabits(tester, [testHabit(id: 'r', name: 'Read')]);
    await pumpScreen(tester, const AllNotesPage());
    await tester.tap(find.byKey(const ValueKey('notes-add-general')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notes-general-today')));
    await tester.pumpAndSettle();
    expect(find.byType(NoteEditorPage), findsOneWidget);

    final notes = tester.element(find.byType(NoteEditorPage)).read<NotesController>();
    await tester.runAsync(
      () => notes.create(
        habitId: HabitNote.dayHabitId,
        dayKey: AppClock.today().dayKey,
        type: NoteType.values.first,
        text: 'Long walk with an old friend',
      ),
    );
    Navigator.of(tester.element(find.byType(NoteEditorPage))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Long walk with an old friend'), findsOneWidget);
    expect(find.textContaining('General'), findsWidgets);
    expect(notes.byDate().single.isGeneral, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
