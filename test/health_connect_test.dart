// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_sync.dart';

int _ms(DateTime t) => t.millisecondsSinceEpoch;

void main() {
  final night = DateTime(2026, 11, 30, 23);
  final morning = DateTime(2026, 12, 1, 7);

  test('sleep counts stages without awake time', () {
    final s = SleepSession.fromMap({
      'start': _ms(night),
      'end': _ms(morning),
      'stages': [
        {
          'start': _ms(night),
          'end': _ms(night.add(const Duration(minutes: 20))),
          'type': SleepStage.awakeInBed,
        },
        {
          'start': _ms(night.add(const Duration(minutes: 20))),
          'end': _ms(morning),
          'type': SleepStage.light,
        },
      ],
    });
    expect(s.inBed, const Duration(hours: 8));
    expect(s.asleep, const Duration(hours: 7, minutes: 40));
  });

  test('a session without stages counts fully', () {
    final s = SleepSession.fromMap({'start': _ms(night), 'end': _ms(morning)});
    expect(s.asleep, const Duration(hours: 8));
  });

  test('sleep belongs to the day you wake up, naps add up', () {
    final minutes = HealthSync.sleepByWakeDay([
      SleepSession(start: night, end: morning),
      SleepSession(
        start: DateTime(2026, 12, 1, 14),
        end: DateTime(2026, 12, 1, 14, 30),
      ),
    ]);
    expect(minutes[DateTime(2026, 12, 1).atMidnight], 510);
    expect(minutes, hasLength(1));
  });

  test('workouts map Health Connect types to sports', () {
    expect(Sport.fromHealthType(8), Sport.cycling);
    expect(Sport.fromHealthType(57), Sport.running);
    expect(Sport.fromHealthType(51), Sport.climbing);
    expect(Sport.fromHealthType(999), Sport.other);
    expect(Sport.cycling.has(SportMetric.steps), isFalse);
    expect(Sport.running.has(SportMetric.steps), isTrue);
  });

  test('exercise prefers total energy and falls back to active', () {
    final w = ExerciseSession.fromMap({
      'id': 'x',
      'start': _ms(morning),
      'end': _ms(morning.add(const Duration(minutes: 45))),
      'type': 56,
      'kcal': 0,
      'activeKcal': 320.5,
      'meters': 7200,
    });
    expect(w.kcal, 320.5);
    expect(w.duration, const Duration(minutes: 45));
  });

  test('most used sports come first', () {
    final list = Sport.byUse({Sport.climbing: 5, Sport.cycling: 2});
    expect(list.take(3), [Sport.climbing, Sport.cycling, Sport.running]);
  });
}
