import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_plan.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/pages/sensor_page.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/trackers/data/recovery.dart';

Workout run(String id, DateTime start, int minutes, {Sport sport = Sport.running, int? avgHr}) => Workout(
  id: id,
  sport: sport,
  start: start,
  duration: Duration(minutes: minutes),
  avgHr: avgHr,
);

void main() {
  final start = DateTime(2026, 12, 1, 7);
  final ms = start.millisecondsSinceEpoch;

  test('distance intervals become a running total, overlaps counted once', () {
    final total = cumulative(
      [
        [ms, ms + 60000, 200],
        [ms + 60000, ms + 120000, 210],
        // A second app wrote the same minute again.
        [ms + 30000, ms + 90000, 205],
        [ms + 120000, ms + 180000, 190],
      ],
      ms,
      600,
    );
    expect(total.last, const Pt(180, 600));
    expect(total.first, const Pt(0, 0));
  });

  test('health data become a course clipped to the workout', () {
    final s = WorkoutSeries.fromHealth(
      {
        'hr': [
          [ms - 5000, 90],
          [ms + 10000, 120],
          [ms + 20000, 130],
          [ms + 999999999, 80],
        ],
        'distance': [
          [ms, ms + 300000, 1000],
        ],
      },
      start,
      start.add(const Duration(minutes: 30)),
    );
    expect(s.hr, const [Pt(10, 120), Pt(20, 130)]);
    expect(s.totalMeters, 1000);
    final back = WorkoutSeries.fromMap(s.toMap());
    expect(back.hr, s.hr);
    expect(back.distance, s.distance);
  });

  test('pace, cadence and splits from totals', () {
    // 5 min per km for 3.5 km, a point every 30 seconds.
    final s = WorkoutSeries(
      distance: [for (var t = 0; t <= 1050; t += 30) Pt(t.toDouble(), t / 300 * 1000)],
      steps: [for (var t = 0; t <= 1050; t += 30) Pt(t.toDouble(), t * 2.8)],
      hr: [for (var t = 0; t <= 1050; t += 10) Pt(t.toDouble(), t < 300 ? 140 : 160)],
    );
    expect(s.paceCourse.last.v, closeTo(5, 0.01));
    expect(s.cadenceCourse.last.v, closeTo(168, 0.5));
    final splits = s.splits();
    expect(splits.length, 4);
    expect(splits.first.seconds, closeTo(300, 0.01));
    expect(splits.first.avgHr, closeTo(140, 1));
    expect(splits[1].avgHr, closeTo(160, 0.5));
    expect(splits.last.meters, closeTo(500, 0.01));
    expect(splits.last.paceMinPerKm, closeTo(5, 0.01));
  });

  test('measured speed wins and stops do not count as pace', () {
    final s = WorkoutSeries(
      speed: [const Pt(0, 3), const Pt(10, 3), const Pt(40, 0), const Pt(80, 0)],
    );
    expect(s.paceCourse.length, lessThan(4));
    expect(s.paceCourse.first.v, closeTo(1000 / 60 / 3, 0.01));
  });

  test('zones, load and downsampling', () {
    final s = WorkoutSeries(
      hr: [for (var t = 0; t < 1800; t += 60) Pt(t.toDouble(), t < 900 ? 130 : 170)],
    );
    final z = s.zones(200);
    expect(z[2], 900); // 130 of 200 is 65 %: Z2
    expect(z[4], 840 + 1); // 85 %: Z4, the last sample counts a second
    // With a resting heart rate the zones come from the reserve: rest 55 and
    // max 190 put Z2 at 136–149 bpm.
    expect(zoneOf(145, 190, restHr: 55), 2);
    expect(zoneOf(150, 190, restHr: 55), 3);
    expect(zoneOf(100, 190, restHr: 55), 0);
    expect(zoneOf(125, 190, restHr: 55), 1);
    expect(zoneBpm(0.7, 190, restHr: 55), closeTo(149.5, 0.01));
    // Zones from the reserve only when the profile asks for them.
    const on = UserProfile(restingHeartRate: 55, hrManual: true);
    expect(on.hrZonesReserve, isTrue);
    expect(zoneRestHrFor(on), 55);
    final off = UserProfile.fromMap(on.copyWith(hrZonesReserve: false).toMap());
    expect(zoneRestHrFor(off), 0);
    final w = run('a', start, 30);
    expect(workoutLoad(w, s, 200), closeTo(15 * 2 + 841 / 60 * 4, 0.1));
    expect(workoutLoad(w, null, 200), 90);
    expect(workoutLoad(run('b', start, 30, avgHr: 150), null, 200), 90);
    expect(loadLevelOf(90), LoadLevel.moderate);
    // 3.5 h of bouldering: four minutes resting at 95, one climbing at 150.
    final boulder = WorkoutSeries(
      hr: [for (var t = 0; t < 210 * 60; t += 30) Pt(t.toDouble(), (t ~/ 60) % 5 == 4 ? 150 : 95)],
    );
    final session = Workout(id: 'b', sport: Sport.climbing, start: start, duration: const Duration(minutes: 210));
    final load = workoutLoad(session, boulder, 190, restHr: 55);
    expect(load, closeTo(42 * 3, 3));
    expect(loadLevelOf(load), LoadLevel.moderate);
    expect(hrLoadWeight(95, 190, 55), 0);
    expect(hrLoadWeight(90, 190, 0), 0); // under half the maximum
    expect(loadLevelOf(181), LoadLevel.hard);
    final many = [for (var i = 0; i < 5000; i++) Pt(i.toDouble(), i.isEven ? 100 : 110)];
    final d = downsample(many);
    expect(d.length, lessThanOrEqualTo(WorkoutSeries.maxPoints));
    expect(d.first.v, closeTo(105, 1));
  });

  test('max heart rate comes from the workouts, outliers left out', () {
    final day = start.add(const Duration(days: 1));
    WorkoutSeries? none(String id) => null;
    expect(detectMaxHr(const [], day, series: none), isNull);
    // One workout: believed as it is.
    expect(detectMaxHr([run('a', start, 30).copyWith(maxHr: 176)], day, series: none)!.bpm, 176);
    // A spike far above the rest is not.
    final ws = [
      run('a', start, 30).copyWith(maxHr: 214),
      run('b', start, 30).copyWith(maxHr: 186),
      run('c', start, 30).copyWith(maxHr: 183),
      run('d', start, 30).copyWith(maxHr: 160),
    ];
    final d = detectMaxHr(ws, day, series: none)!;
    expect(d.bpm, 186);
    expect(d.workouts, 4);
    // Within a workout, a reading has to hold for a few seconds.
    final s = WorkoutSeries(hr: [for (var t = 0; t < 20; t++) Pt(t.toDouble(), t == 10 ? 230 : 170.0 + t % 3)]);
    expect(sustainedPeak(s.hr), 172);
    expect(detectMaxHr([run('a', start, 30).copyWith(maxHr: 230)], day, series: (_) => s)!.bpm, 172);
  });

  test('the heart profile: detected, by age, or by hand', () {
    final day = start.add(const Duration(days: 1));
    final p = UserProfile(birthDate: DateTime(day.year - 30, 1, 1));
    expect(heartProfileOf(p, const [], day).maxHr, 190);
    expect(heartProfileOf(p, const [], day).maxSource, HrSource.age);
    final hand = p.copyWith(hrManual: true, maxHeartRate: 197, restingHeartRate: 48);
    final h = heartProfileOf(hand, const [], day);
    expect((h.maxHr, h.restHr, h.maxSource), (197, 48, HrSource.manual));
    final back = UserProfile.fromMap(hand.toMap());
    expect((back.hrManual, back.maxHeartRate, back.hrZonesReserve), (true, 197, true));
  });

  group('phone track', () {
    // A 5.2 km run, one fix a second: 5:00/km, a 2 minute stop at 2.05 km,
    // then 4:30/km. Barometer altitude climbs 30 m with ±1.5 m noise.
    List<double> track() {
      final out = <double>[];
      var m = 0.0;
      for (var t = 0; t <= 1590; t++) {
        final speed = t < 615
            ? 1000 / 300
            : t < 735
            ? 0.0
            : 1000 / 270;
        if (t > 0) m += speed;
        if (m > 5200) m = 5200;
        out.addAll([t.toDouble(), 50 + m / 1e5, 8 + m / 1e5, 100 + (t % 7) * 3.0, m, 5]);
      }
      return out;
    }

    List<double> baro() => [
      for (var t = 0; t <= 1590; t += 2) ...[
        t.toDouble(),
        200 + 30 * t / 1590 + ((t ~/ 2).isEven ? 1.5 : -1.5),
      ],
    ];

    test('splits, best pace and climb come from the native track', () {
      final r = phoneCourse(track: track(), baro: baro());
      final splits = r.course.splits();
      // Every kilometre is there, and the rest at the end.
      expect(splits.map((s) => s.index), [1, 2, 3, 4, 5, 6]);
      expect(splits[0].seconds, closeTo(300, 2));
      expect(splits[1].seconds, closeTo(300, 2));
      // The stop falls into the third kilometre.
      expect(splits[2].seconds, closeTo(15 + 120 + 256.5, 3));
      expect(splits[3].seconds, closeTo(270, 2));
      // Best pace is the fastest kilometre and beats the average.
      final best = r.course.bestPace!;
      expect(best, closeTo(4.5, 0.05));
      final avg = 1590 / 60 / 5.2;
      expect(best, lessThan(avg));
      // The barometer's noise adds nothing: about the 30 m it rose.
      expect(r.climb!, inInclusiveRange(25, 34));
      expect(r.course.altitude, isNotEmpty);
      expect(r.track.points.length, 1591);
      expect(r.track.toGpx(start), contains('<trkpt lat="50.000000"'));
    });

    test('a long climb: noise adds little, the barometer is set to sea level', () {
      // 60 minutes up from 508 to 869 m and back down to 540, the barometer
      // 90 m too high from the weather and wobbling by a few metres.
      double truth(int t) => t < 2400 ? 508 + 361 * t / 2400 : 869 - 329 * (t - 2400) / 1200;
      var seed = 7;
      double noise() {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return (seed / 0x7fffffff - 0.5) * 6;
      }

      final baro = [
        for (var t = 0; t <= 3600; t += 2) ...[t.toDouble(), truth(t) + 90 + noise()],
      ];
      final track = [
        for (var t = 0; t <= 3600; t += 5) ...[t.toDouble(), 47.0, 8.5, truth(t) + noise() * 3, t * 2.5, 8.0],
      ];
      final r = phoneCourse(track: track, baro: baro);
      // 361 m up; a little more from the noise at most.
      expect(r.climb!, inInclusiveRange(350, 400));
      final alt = statsOf(r.course.altitude);
      expect(alt.max!, closeTo(869, 15));
      expect(alt.min!, closeTo(508, 15));
    });

    test('without a barometer GPS altitude noise stays small', () {
      final r = phoneCourse(track: track());
      // GPS altitude only wobbles between 100 and 118 m: no real climb.
      expect(r.climb ?? 0, lessThan(20));
    });

    test('a thinned track keeps both ends', () {
      final t = GpsTrack([for (var i = 0; i < 10000; i++) (i.toDouble(), 50.0, 8.0 + i / 1e5)]);
      final thin = t.thinned(3000);
      expect(thin.points.length, 3000);
      expect(thin.points.first, t.points.first);
      expect(thin.points.last, t.points.last);
      final back = GpsTrack.fromMap({
        for (final e in thin.toMap().entries) e.key: [for (final v in e.value) v.toDouble()],
      });
      expect(back.points.length, 3000);
    });
  });

  group('plan', () {
    // A Wednesday.
    final today = DateTime(2026, 12, 9);

    WorkoutPlan plan(List<Workout> w, {RecoveryLevel? recovery, int goal = 3, Map<String, double>? loads}) =>
        WorkoutPlan.of(
          today: today,
          workouts: w,
          loads: loads ?? {for (final x in w) x.id: 60},
          goal: goal,
          recovery: recovery,
        );

    test('done today', () {
      final p = plan([run('a', today.add(const Duration(hours: 7)), 40)]);
      expect(p.today.intensity, Intensity.done);
      expect(p.weekDone, 1);
    });

    test('low recovery rests unless the week needs it', () {
      expect(plan(const [], recovery: RecoveryLevel.low).today.intensity, Intensity.rest);
      final behind = plan(const [], recovery: RecoveryLevel.low, goal: 6);
      expect(behind.today.intensity, Intensity.easy);
      expect(behind.today.reasons, contains(PlanReason.behind));
    });

    test('easy after a hard day, hard when well recovered', () {
      final y = run('y', today.addDays(-1).add(const Duration(hours: 18)), 60);
      final hardYesterday = plan([y], loads: {'y': 150});
      expect(hardYesterday.today.intensity, Intensity.easy);
      expect(hardYesterday.today.reasons, [PlanReason.hardYesterday]);
      final fresh = plan([run('o', today.addDays(-3), 40)], recovery: RecoveryLevel.high);
      expect(fresh.today.intensity, Intensity.hard);
      expect(fresh.today.zone, 4);
    });

    test('goal reached keeps it easy; the week is planned', () {
      final done = [
        run('m', today.addDays(-2).add(const Duration(hours: 7)), 40),
        run('t', today.addDays(-1).add(const Duration(hours: 7)), 40),
      ];
      final p = plan(done, goal: 2);
      expect(p.today.intensity, Intensity.easy);
      expect(p.today.reasons, [PlanReason.goalReached]);
      expect(p.week.length, 7);
      expect(p.week.where((d) => d.done.isNotEmpty).length, 2);
      final p4 = plan(done, goal: 5);
      final ahead = p4.week.where((d) => d.day.isAfter(today) && d.planned != Intensity.rest);
      // Trained two days in a row with room left: rest today, 3 to come.
      expect(p4.today.intensity, Intensity.rest);
      expect(p4.today.reasons, [PlanReason.spacing]);
      expect(ahead.length, 3);
    });

    test('training load ratio', () {
      final w = [
        for (var i = 1; i <= 27; i += 3) run('w$i', today.addDays(-i).add(const Duration(hours: 7)), 45),
      ];
      final p = plan(w, loads: {for (final x in w) x.id: 80});
      expect(p.load.daily.length, 28);
      expect(p.load.status, isNot(LoadStatus.none));
      final spike = plan(
        [...w, for (var i = 1; i <= 4; i++) run('s$i', today.addDays(-i).add(const Duration(hours: 19)), 90)],
        loads: {for (final x in w) x.id: 80, for (var i = 1; i <= 4; i++) 's$i': 200},
      );
      expect(spike.load.status, LoadStatus.veryHigh);
      expect(spike.today.intensity, isIn([Intensity.rest, Intensity.easy]));
    });

    test('a fresh start learns for two weeks, then compares fairly', () {
      // Four sessions in the last 10 days, all the training there is.
      final w = [
        for (final i in [1, 3, 6, 9]) run('f$i', today.addDays(-i).add(const Duration(hours: 7)), 45),
      ];
      final loads = {for (final x in w) x.id: 80.0};
      final p = plan(w, loads: loads);
      expect(p.load.days, 10);
      expect(p.load.status, LoadStatus.building);
      expect(p.load.daysToBaseline, 4);
      expect(p.load.ratio, isNull);
      expect(p.load.daily.take(18).every((v) => v == null), isTrue);
      // The weekly mean is over the 10 days, not 28.
      expect(p.load.chronic, closeTo(320 / 10 * 7, 0.01));
      // An explicit start day 20 days back: the same steady load is fine.
      final steady = [
        for (var i = 1; i <= 20; i += 3) run('s$i', today.addDays(-i).add(const Duration(hours: 7)), 45),
      ];
      final q = WorkoutPlan.of(
        today: today,
        workouts: steady,
        loads: {for (final x in steady) x.id: 80.0},
        goal: 3,
        since: today.addDays(-20),
      );
      expect(q.load.days, 21);
      expect(q.load.status, LoadStatus.optimal);
    });
  });

  group('heart rate sensor', () {
    test('the Helio Strap and the H59 come first', () {
      final list = sortSensors(const [
        FoundSensor(name: 'Speaker', address: 'a', rssi: -40, heartRate: false),
        FoundSensor(name: 'Polar H10', address: 'b', rssi: -60, heartRate: true),
        FoundSensor(name: 'H59 12AB', address: 'c', rssi: -80, heartRate: true),
        FoundSensor(name: 'Amazfit Helio Strap', address: 'd', rssi: -70, heartRate: true),
      ]);
      expect(list.map((f) => f.address), ['d', 'c', 'b', 'a']);
      expect(preferredSensor('helio strap pro'), isTrue);
    });

    test('state from the native side', () {
      final s = SensorState.fromMap({
        'address': 'AA',
        'connected': true,
        'ready': true,
        'name': 'Helio Strap',
        'battery': 82,
        'hr': 151,
        'contact': 0,
        'rr': true,
        'rmssd': 31.5,
        'speed': -1.0,
        'cadence': -1,
      });
      expect(s.hr, 151);
      expect(s.noContact, isTrue);
      expect(s.rmssd, 31.5);
      expect(s.battery, 82);
      expect(const SensorState().noContact, isFalse);
    });

    test('the strap recording becomes a course with HRV', () {
      final course = sensorCourse({
        'hr': [
          for (var t = 0; t < 600; t++) [t.toDouble(), 140 + t % 5],
        ],
        'rr': [
          for (var i = 0; i < 900; i++) [i * 0.4, i.isEven ? 400.0 : 420.0],
        ],
        'cadence': [
          [1.0, 170],
          [2.0, 0],
        ],
        'energyKj': 300,
      });
      expect(course.hr.length, lessThanOrEqualTo(WorkoutSeries.maxPoints));
      expect(course.rr.length, 900, reason: 'beat intervals are kept whole');
      expect(course.cadence, const [Pt(1, 170)]);
      expect(course.rmssd, closeTo(20, 0.01));
      final hrv = course.hrvCourse();
      expect(hrv, isNotEmpty);
      expect(hrv.first.v, closeTo(20, 0.01));
      final back = WorkoutSeries.fromMap(course.toMap());
      expect(back.rr.length, 900);
    });

    test('what the sensor offers and sends', () {
      final s = SensorState.fromMap({
        'connected': true,
        'services': ['0x1800', '0x180D', '0x180A'],
        'hrFlags': 0x00,
        'packets': 42,
        'rrPackets': 0,
        'batteryRead': 'none',
      });
      expect(s.hasBattery, isFalse);
      expect(s.packets, 42);
      expect(s.batteryRead, 'none');
      expect(hrFlagsText(0x00), '8-bit, no contact info');
      expect(hrFlagsText(0x16), '8-bit, contact, RR');
      expect(const SensorState().services, isEmpty);
    });

    test('RMSSD leaves out artefacts', () {
      expect(rmssdOf([800, 810, 800, 810, 800, 810, 800]), closeTo(10, 0.01));
      expect(rmssdOf([800, 810, 2500, 800, 810, 800, 810, 800, 810]), closeTo(10, 0.01));
      expect(rmssdOf([800, 810]), isNull);
    });

    test('the paired sensor is kept in the workout settings', () {
      final p = const WorkoutPrefs().copyWith(sensorAddress: 'AA:BB', sensorName: 'H59');
      final back = WorkoutPrefs.fromMap(p.toMap());
      expect(back.sensorAddress, 'AA:BB');
      expect(back.sensorName, 'H59');
      expect(back.hasSensor, isTrue);
      expect(back.copyWith(useSensor: false).hasSensor, isFalse);
      expect(const WorkoutPrefs().hasSensor, isFalse);
    });
  });

  test("a Health Connect route turns into the workout's track", () {
    final start = DateTime(2026, 5, 1, 8);
    final ms = start.millisecondsSinceEpoch.toDouble();
    final track = GpsTrack.fromHealth([
      ms, 48.1, 11.5,
      ms + 10000, 48.1001, 11.5002,
      ms + 20000, 999, 11.5, // not a position
    ], start);
    expect(track.points, [(0.0, 48.1, 11.5), (10.0, 48.1001, 11.5002)]);
    expect(track.isEmpty, isFalse);
  });

  test('a quick workout counts by how hard it felt', () {
    final w = Workout(
      id: 'q',
      sport: Sport.other,
      start: DateTime(2026, 12, 9, 19),
      duration: const Duration(minutes: 40),
      effort: 3,
    );
    expect(workoutLoad(w, null, 190), closeTo(40 * 2.0 * 1.35, 0.01));
    expect(workoutLoad(w.copyWith(effort: 1), null, 190), closeTo(40 * 1.4, 0.01));
    // Two hours of climbing without heart rate: moderate, not very hard.
    final climb = Workout(
      id: 'c',
      sport: Sport.climbing,
      start: DateTime(2026, 12, 9, 18),
      duration: const Duration(hours: 2),
    );
    expect(workoutLoad(climb, null, 190), closeTo((60 + 60 * 0.6) * 1.4, 0.01));
    expect(loadLevelOf(workoutLoad(climb, null, 190)), LoadLevel.moderate);
    expect(loadLevelOf(workoutLoad(climb.copyWith(effort: 3), null, 190)), LoadLevel.hard);
    final back = Workout.fromMap(w.toMap());
    expect(back.effort, 3);
    expect(back.copyWith(effort: 0).effort, isNull);
    expect(back.copyWith(title: 'x').effort, 3);
  });
}
