// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/agenda/data/agenda.dart';
import 'package:its_mai_life/features/agenda/state/agenda_controller.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/todos/pages/todos_page.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

const _channel = MethodChannel('itsmai/dav');

void _fakeDav({List<Map<String, Object>> tasks = const []}) {
  DavSource.useChannelInTests = true;
  addTearDown(() {
    DavSource.useChannelInTests = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, (call) async {
        return switch (call.method) {
          'taskLists' => [
            {'id': 1, 'title': 'Persönlich'},
            {'id': 2, 'title': 'Shopping'},
          ],
          'tasks' => tasks,
          'calendars' => <Object>[],
          'events' => <Object>[],
          _ => null,
        };
      });
}

const _agenda = {
  'provider': 'tasksorg',
  'lists': [
    {'id': 1, 'title': 'Persönlich'},
    {'id': 2, 'title': 'Shopping'},
  ],
};

void main() {
  useEmptyStore();

  testWidgets('picked DAVx5 lists show on the To-Do tab, one per list', (
    tester,
  ) async {
    _fakeDav(
      tasks: [
        {'id': 10, 'list': 1, 'title': 'Call mum'},
        {'id': 11, 'list': 2, 'title': 'Buy milk'},
      ],
    );
    await seedTodos(tester, [testTodo(id: 'l', text: 'Local thing')]);
    await pumpScreen(
      tester,
      const TodosPage(),
      settings: {AgendaController.storeKey: _agenda},
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Persönlich (1)'), findsOneWidget);
    expect(find.text('Shopping (1)'), findsOneWidget);
    expect(find.text('Call mum'), findsOneWidget);
    expect(find.text('Buy milk'), findsOneWidget);
  });

  testWidgets('the task habit counts DAVx5 tasks and to-dos, as a card', (
    tester,
  ) async {
    final now = DateTime.now();
    _fakeDav(
      tasks: [
        {
          'id': 10,
          'list': 1,
          'title': 'Call mum',
          'status': 2,
          'completed': now.millisecondsSinceEpoch,
        },
      ],
    );
    await seedTodos(tester, [
      testTodo(id: 'l', text: 'Local thing', done: true),
    ]);
    await seedHabits(tester, [
      testHabit(
        id: 't',
        name: 'Finish tasks',
        kind: HabitKind.quantitative,
        perDayTarget: 3,
        daysOld: 3,
      ).copyWith(special: 'tasks'),
    ]);
    await pumpScreen(
      tester,
      const HomePage(),
      settings: {AgendaController.storeKey: _agenda},
    );
    final ctx = tester.element(find.byType(HomePage));
    final habits = Provider.of<HabitsController>(ctx, listen: false);
    await tester.runAsync(
      () => Provider.of<AgendaController>(
        ctx,
        listen: false,
      ).refresh(habits: habits),
    );
    await tester.pumpAndSettle();
    await openSmartViews(tester);
    await tester.pumpAndSettle();

    expect(habits.byId('t')!.amountOn(AppClock.today()), 2);
    expect(find.text('2 of 3 finished today'), findsOneWidget);
  });

  testWidgets('subtasks sit under their parent task', (tester) async {
    _fakeDav(
      tasks: [
        {'id': 10, 'list': 2, 'title': 'Groceries'},
        {'id': 11, 'list': 2, 'title': 'Milk', 'parent': 10},
        {'id': 12, 'list': 2, 'title': 'Bread', 'parent': 10},
        {'id': 13, 'list': 2, 'title': 'Orphan', 'parent': 99},
      ],
    );
    await pumpScreen(
      tester,
      const TodosPage(),
      settings: {AgendaController.storeKey: _agenda},
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    double x(String t) => tester.getTopLeft(find.text(t)).dx;
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(x('Milk'), greaterThan(x('Groceries')));
    expect(x('Bread'), x('Milk'));
    expect(x('Orphan'), x('Groceries'));
    expect(y('Milk'), greaterThan(y('Groceries')));
  });
}
