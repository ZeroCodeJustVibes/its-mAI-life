// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/agenda/data/agenda.dart';
import 'package:its_mai_life/features/agenda/state/agenda_controller.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/today/day_cards.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  group('DavTask', () {
    final now = DateTime(2026, 12, 3, 10);

    test('an all-day task is overdue only from the next day', () {
      final t = DavTask(
        id: 1,
        list: 1,
        title: 'a',
        due: DateTime(2026, 12, 3),
        allDay: true,
      );
      expect(t.isOverdue(now), isFalse);
      expect(t.isDueOn(now), isTrue);
      expect(t.isOverdue(DateTime(2026, 12, 4, 0, 5)), isTrue);
    });

    test('urgency follows the deadline and the priority', () {
      DavTask task({DateTime? due, int priority = 0}) =>
          DavTask(id: 1, list: 1, title: 'a', due: due, priority: priority);
      expect(
        task(due: now.add(const Duration(hours: 5))).isUrgent(now),
        isTrue,
      );
      expect(
        task(due: now.add(const Duration(days: 2))).isUrgent(now),
        isFalse,
      );
      expect(
        task(due: now.add(const Duration(days: 2)), priority: 1).isUrgent(now),
        isTrue,
      );
      expect(
        task(due: now.add(const Duration(days: 5)), priority: 1).isUrgent(now),
        isFalse,
      );
      expect(task(priority: 2).isUrgent(now), isTrue);
      expect(task(priority: 9).isUrgent(now), isFalse);
      expect(
        task(
          due: now.add(const Duration(days: 2)),
        ).isUrgent(now, soon: const Duration(days: 3)),
        isTrue,
      );
    });

    test('a finished task keeps its completion time', () {
      final done = DateTime(2026, 12, 3, 15, 30);
      final t = DavTask.fromMap({
        'id': 4,
        'list': 2,
        'title': 'Report',
        'allDay': true,
        'due': DateTime.utc(2026, 12, 3).millisecondsSinceEpoch,
        'status': 2,
        'completed': done.millisecondsSinceEpoch,
      });
      expect(t.due, DateTime(2026, 12, 3));
      expect(t.completed, done);
      expect(t.done, isTrue);
    });
  });

  test('an all-day event covers its local day only', () {
    final e = CalendarEvent.fromMap({
      'id': 1,
      'title': 'Holiday',
      'allDay': true,
      'start': DateTime.utc(2026, 12, 24).millisecondsSinceEpoch,
      'end': DateTime.utc(2026, 12, 25).millisecondsSinceEpoch,
    });
    expect(e.start, DateTime(2026, 12, 24));
    expect(e.isOn(DateTime(2026, 12, 24)), isTrue);
    expect(e.isOn(DateTime(2026, 12, 25)), isFalse);
    expect(e.isOn(DateTime(2026, 12, 23)), isFalse);
  });

  test('picked lists are found by title, then by id', () {
    const available = [
      DavCollection(id: 7, title: 'Work', account: 'me'),
      DavCollection(id: 8, title: 'Home', account: 'me'),
    ];
    final ids = AgendaController.resolve(
      const [
        PickedCollection(1, 'Work'),
        PickedCollection(8, 'Renamed'),
        PickedCollection(99, 'Gone'),
      ],
      available,
    );
    expect(ids, [7, 8]);
  });

  test('day cards show in their window until ticked off', () async {
    final cards = DayCardsController();
    addTearDown(cards.dispose);
    final today = AppClock.today();
    DateTime at(int h, [int m = 0]) =>
        DateTime(today.year, today.month, today.day, h, m);
    const wake = 7 * 60;
    expect(cards.showStart(at(6, 59), wake), isFalse);
    expect(cards.showStart(at(7), wake), isTrue);
    expect(cards.showEnd(at(19, 59)), isFalse);
    expect(cards.showEnd(at(20)), isTrue);
    // Once the evening card is up, the morning one gives way.
    expect(cards.showStart(at(20, 30), wake), isFalse);

    await cards.ackStart();
    expect(cards.showStart(at(9), wake), isFalse);
    await cards.ackEnd();
    expect(cards.showEnd(at(21)), isFalse);

    await cards.setEndMinute(18 * 60);
    final again = DayCardsController();
    addTearDown(again.dispose);
    expect(again.endMinute, 18 * 60);
    expect(again.showEnd(at(21)), isFalse);
    expect(
      LocalStore.settingMap(DayCardsController.storeKey)['endAck'],
      today.dayKey,
    );
  });

  testWidgets('the end-of-day card is pinned until it is ticked off', (
    tester,
  ) async {
    await seedHabits(tester, [testHabit(id: 'h', name: 'Read')]);
    await pumpScreen(
      tester,
      const HomePage(),
      settings: {
        DayCardsController.storeKey: {'start': false, 'end': true, 'endMinute': 0},
      },
    );
    expect(find.text('Wrapping up the day'), findsOneWidget);
    await tester.tap(find.text('Done for today'));
    await tester.pumpAndSettle();
    expect(find.text('Wrapping up the day'), findsNothing);
    final ctx = tester.element(find.byType(Scaffold).first);
    expect(Provider.of<AgendaController>(ctx, listen: false).isSetUp, isFalse);
  });
}
