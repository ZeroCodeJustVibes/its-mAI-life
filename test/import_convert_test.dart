// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/settings/pages/import_review_page.dart';
import 'package:its_mai_life/services/import_convert.dart';
import 'package:its_mai_life/services/import_service.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();
  final today = AppClock.today();
  Habit rated(List<double> values) => testHabit(
    id: 'd',
    name: 'Day rating',
    kind: HabitKind.quantitative,
    perDayTarget: 10,
  ).copyWith(
    completions: {
      for (final (i, v) in values.indexed)
        today.addDays(-i).dayKey: Completion(
          date: today.addDays(-i).dayKey,
          count: v,
        ),
    },
  );

  test('0–10 day ratings become faces 1–5', () {
    final h = rated([0, 5, 10, 8]);
    final map = defaultMap(h, ImportTarget.faces)!;
    expect(map.fromMin, 0);
    expect(map.fromMax, 10);
    final out = convertImported(h, target: ImportTarget.faces, map: map);
    expect(out.isScale, isTrue);
    expect(out.completions[today.dayKey]!.count, 1);
    expect(out.completions[today.addDays(-1).dayKey]!.count, 3);
    expect(out.completions[today.addDays(-2).dayKey]!.count, 5);
    expect(out.completions[today.addDays(-3).dayKey]!.count, 4);
  });

  test('a custom map and a rename', () {
    final h = rated([2, 4]);
    final out = convertImported(
      h,
      name: 'Mood',
      target: ImportTarget.amount,
      map: const ValueMap(fromMin: 0, fromMax: 4, toMin: 0, toMax: 100),
    );
    expect(out.name, 'Mood');
    expect(out.completions[today.dayKey]!.count, 50);
    expect(out.completions[today.addDays(-1).dayKey]!.count, 100);
  });

  test('yes/no keeps the days with a value', () {
    final out = convertImported(rated([0, 3]), target: ImportTarget.yesNo);
    expect(out.kind, HabitKind.positive);
    expect(out.completions.containsKey(today.dayKey), isFalse);
    expect(out.completions[today.addDays(-1).dayKey]!.count, 1);
  });

  testWidgets('the review page turns a 0–10 rating into faces', (
    tester,
  ) async {
    ImportOutcome? result;
    final outcome = ImportOutcome(
      habits: [rated([0, 10, 6])],
      source: 'CSV',
      entries: 3,
      skipped: 0,
    );
    await pumpScreen(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await Navigator.of(context).push<ImportOutcome>(
              MaterialPageRoute(
                builder: (_) => ImportReviewPage(outcome: outcome),
              ),
            );
          },
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<ImportTarget>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Faces 1–5').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('10 → 5'), findsOneWidget);
    await tester.tap(find.text('Import 1 habit'));
    await tester.pumpAndSettle();
    final h = result!.habits.single;
    expect(h.isScale, isTrue);
    expect(h.completions[today.addDays(-2).dayKey]!.count, 3);
  });
}
