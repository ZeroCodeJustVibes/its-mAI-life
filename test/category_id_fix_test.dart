import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/features/habits/data/category.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('a habit filed under a category id shows the category name',
      (tester) async {
    await tester.runAsync(() async {
      await LocalStore.writeCategory(Category(
        id: '0b7e2c1a-uuid',
        name: 'Cognitive baseline',
        color: const Color(0xFF7C5CFF),
        icon: 'brain',
        order: 9,
      ));
    });
    await seedHabits(tester, [
      testHabit(id: 'a', name: 'Read', category: '0b7e2c1a-uuid'),
    ]);
    await pumpScreen(tester, const HomePage());
    expect(find.textContaining('0b7e2c1a'), findsNothing);
    expect(find.text('Cognitive baseline'), findsWidgets);
  });
}
