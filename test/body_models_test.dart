import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/body_models.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';

void main() {
  test("strain follows unstrap's table", () {
    expect(BodyModels.strain(0), 0);
    expect(BodyModels.strain(50), closeTo(5.1, 0.05));
    expect(BodyModels.strain(100), closeTo(9.0, 0.05));
    expect(BodyModels.strain(180), closeTo(13.3, 0.05));
    expect(BodyModels.strain(360), closeTo(18.2, 0.05));
  });

  test('fitness rises slowly, fatigue fast, and form drops after a hard block', () {
    expect(BodyModels.fitnessFatigue([1, 2, 3]), isNull);
    final steady = BodyModels.fitnessFatigue(List.filled(60, 50))!;
    expect(steady.fitness, closeTo(50, 0.01));
    expect(steady.form, closeTo(0, 0.01));
    final hard = BodyModels.fitnessFatigue([...List.filled(50, 50.0), ...List.filled(10, 150.0)])!;
    expect(hard.fatigue, greaterThan(hard.fitness));
    expect(hard.form, lessThan(0));
  });

  SleepNight night(DateTime day, {int bedShift = 0}) {
    final start = day.subtract(Duration(minutes: 60 - bedShift));
    final end = day.add(const Duration(hours: 7));
    return SleepNight(day: day.dayKey, start: start, end: end, asleepMinutes: end.difference(start).inMinutes);
  }

  test('the same night every day is fully regular, a shifting one less so', () {
    final today = DateTime(2026, 12, 21);
    final same = {for (var i = 0; i < 8; i++) today.addDays(-i).dayKey: night(today.addDays(-i))};
    expect(BodyModels.regularity(today, nights: same), closeTo(100, 0.01));
    final shifting = {
      for (var i = 0; i < 8; i++) today.addDays(-i).dayKey: night(today.addDays(-i), bedShift: i.isEven ? 0 : 150),
    };
    final sri = BodyModels.regularity(today, nights: shifting)!;
    expect(sri, lessThan(90));
    expect(BodyModels.regularity(today, nights: {today.dayKey: night(today)}), isNull);
    final h = BodyModels.sleepHealth(today, nights: same)!;
    expect((h.duration, h.continuity, h.regular, h.count), (true, true, true, 3));
  });
}
