import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout_alerts.dart';
import 'package:its_mai_life/features/special/widgets/workout_alerts_sheet.dart';

void main() {
  test('alerts step, switch and go to the phone as they are on', () {
    var a = const WorkoutAlerts();
    expect(a.count, 0);
    expect(a.toNative(), isEmpty);
    a = a.toggled(AlertKind.hrAbove, true).stepped(AlertKind.hrAbove, 1);
    expect(a.toNative(), {'hrAbove': 165});
    a = a.stepped(AlertKind.everyMeters, 1).toggled(AlertKind.everyMeters, true);
    expect(a.value(AlertKind.everyMeters), 2000);
    a = a.stepped(AlertKind.paceSlower, -1);
    expect(a.value(AlertKind.paceSlower), 405);
    expect(a.toNative().keys, unorderedEquals(['hrAbove', 'everyMeters']));
    final back = WorkoutAlerts.fromMap(a.toMap());
    expect(back.toNative(), a.toNative());
    expect(back.value(AlertKind.paceSlower), 405);
    expect(a.toggled(AlertKind.hrAbove, false).count, 1);
  });

  test('distance and pace alerts only with GPS', () {
    expect(alertsFor(Sport.running), contains(AlertKind.paceFaster));
    expect(alertsFor(Sport.strength), isNot(contains(AlertKind.everyMeters)));
    expect(alertValue(AlertKind.everyMeters, 500), '500 m');
    expect(alertValue(AlertKind.everyMeters, 1000), '1 km');
    expect(alertValue(AlertKind.paceFaster, 300), '5:00 /km');
  });
}
