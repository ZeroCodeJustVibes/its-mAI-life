// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';

enum WorkoutSource { manual, recorded, health }

/// One workout. Metrics that do not fit the sport stay null.
class Workout {
  const Workout({
    required this.id,
    required this.sport,
    required this.start,
    required this.duration,
    this.source = WorkoutSource.manual,
    this.healthId = '',
    this.app = '',
    this.title = '',
    this.meters,
    this.elevation,
    this.steps,
    this.kcal,
    this.avgHr,
    this.maxHr,
    this.laps,
    this.routes,
    this.grade = '',
    this.sets,
    this.reps,
    this.notes = '',
    this.effort,
  });

  final String id;
  final Sport sport;
  final DateTime start;
  final Duration duration;
  final WorkoutSource source;

  /// The Health Connect record this came from, so it is imported once.
  final String healthId;

  /// The app that wrote it to Health Connect (a package name), e.g. Strava.
  final String app;
  final String title;
  final double? meters;
  final double? elevation;
  final int? steps;
  final double? kcal;
  final int? avgHr;
  final int? maxHr;
  final int? laps;
  final int? routes;
  final String grade;
  final int? sets;
  final int? reps;
  final String notes;

  /// How hard it felt, for a workout logged without a course: 1 easy,
  /// 2 medium, 3 hard.
  final int? effort;

  DateTime get end => start.add(duration);

  /// Minutes per kilometre.
  double? get paceMinPerKm {
    final m = meters;
    if (m == null || m <= 0 || duration.inSeconds <= 0) return null;
    return duration.inSeconds / 60 / (m / 1000);
  }

  double? get speedKmh {
    final m = meters;
    if (m == null || m <= 0 || duration.inSeconds <= 0) return null;
    return (m / 1000) / (duration.inSeconds / 3600);
  }

  Workout copyWith({
    Sport? sport,
    DateTime? start,
    Duration? duration,
    WorkoutSource? source,
    String? app,
    String? title,
    double? meters,
    double? elevation,
    int? steps,
    double? kcal,
    int? avgHr,
    int? maxHr,
    int? laps,
    int? routes,
    String? grade,
    int? sets,
    int? reps,
    String? notes,
    int? effort,
  }) => Workout(
    id: id,
    sport: sport ?? this.sport,
    start: start ?? this.start,
    duration: duration ?? this.duration,
    source: source ?? this.source,
    healthId: healthId,
    app: app ?? this.app,
    title: title ?? this.title,
    meters: meters ?? this.meters,
    elevation: elevation ?? this.elevation,
    steps: steps ?? this.steps,
    kcal: kcal ?? this.kcal,
    avgHr: avgHr ?? this.avgHr,
    maxHr: maxHr ?? this.maxHr,
    laps: laps ?? this.laps,
    routes: routes ?? this.routes,
    grade: grade ?? this.grade,
    sets: sets ?? this.sets,
    reps: reps ?? this.reps,
    notes: notes ?? this.notes,
    // 0 clears it.
    effort: effort == null ? this.effort : (effort == 0 ? null : effort),
  );

  /// Drops metrics that do not belong to the sport (after a sport change).
  Workout fitted() => Workout(
    id: id,
    sport: sport,
    start: start,
    duration: duration,
    source: source,
    healthId: healthId,
    app: app,
    title: title,
    meters: sport.has(SportMetric.distance) ? meters : null,
    elevation: sport.has(SportMetric.elevation) ? elevation : null,
    steps: sport.has(SportMetric.steps) ? steps : null,
    kcal: kcal,
    avgHr: avgHr,
    maxHr: maxHr,
    laps: sport.has(SportMetric.laps) ? laps : null,
    routes: sport.has(SportMetric.routes) ? routes : null,
    grade: sport.has(SportMetric.grade) ? grade : '',
    sets: sport.has(SportMetric.sets) ? sets : null,
    reps: sport.has(SportMetric.reps) ? reps : null,
    notes: notes,
    effort: effort,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'sport': sport.name,
    'start': start.toIso8601String(),
    'seconds': duration.inSeconds,
    'source': source.name,
    if (healthId.isNotEmpty) 'healthId': healthId,
    if (app.isNotEmpty) 'app': app,
    if (title.isNotEmpty) 'title': title,
    if (meters != null) 'meters': meters,
    if (elevation != null) 'elevation': elevation,
    if (steps != null) 'steps': steps,
    if (kcal != null) 'kcal': kcal,
    if (avgHr != null) 'avgHr': avgHr,
    if (maxHr != null) 'maxHr': maxHr,
    if (laps != null) 'laps': laps,
    if (routes != null) 'routes': routes,
    if (grade.isNotEmpty) 'grade': grade,
    if (sets != null) 'sets': sets,
    if (reps != null) 'reps': reps,
    if (notes.isNotEmpty) 'notes': notes,
    if (effort != null) 'effort': effort,
  };

  factory Workout.fromMap(Map<dynamic, dynamic> map) {
    double? d(Object? v) => (v as num?)?.toDouble();
    int? i(Object? v) => (v as num?)?.toInt();
    return Workout(
      id: '${map['id'] ?? ''}',
      sport: Sport.byName(map['sport'] as String?),
      start: DateTime.tryParse('${map['start'] ?? ''}') ?? DateTime(2000),
      duration: Duration(seconds: i(map['seconds']) ?? 0),
      source: WorkoutSource.values.asNameMap()[map['source']] ?? WorkoutSource.manual,
      healthId: '${map['healthId'] ?? ''}',
      app: '${map['app'] ?? ''}',
      title: '${map['title'] ?? ''}',
      meters: d(map['meters']),
      elevation: d(map['elevation']),
      steps: i(map['steps']),
      kcal: d(map['kcal']),
      avgHr: i(map['avgHr']),
      maxHr: i(map['maxHr']),
      laps: i(map['laps']),
      routes: i(map['routes']),
      grade: '${map['grade'] ?? ''}',
      sets: i(map['sets']),
      reps: i(map['reps']),
      notes: '${map['notes'] ?? ''}',
      effort: i(map['effort']),
    );
  }
}

/// Options of the Workout card.
class WorkoutPrefs {
  const WorkoutPrefs({
    this.autoImport = true,
    this.useGps = true,
    this.useStepCounter = true,
    this.keepScreenOn = false,
    this.lastSport = Sport.running,
    this.hidden = const {},
    this.useSensor = true,
    this.sensorAddress = '',
    this.sensorName = '',
    this.loadSince,
    this.goals = const [],
  });

  /// What the training is for, most important first.
  final List<TrainingGoal> goals;

  /// The day the training load and the plan start counting from; null
  /// for the day of the first workout.
  final DateTime? loadSince;

  /// Record from the paired Bluetooth heart rate sensor.
  final bool useSensor;
  final String sensorAddress;
  final String sensorName;

  bool get hasSensor => useSensor && sensorAddress.isNotEmpty;

  /// Import workouts from Health Connect (watch, band, Gadgetbridge…).
  final bool autoImport;
  final bool useGps;
  final bool useStepCounter;
  final bool keepScreenOn;
  final Sport lastSport;

  /// Sports left out of the quick picker.
  final Set<Sport> hidden;

  WorkoutPrefs copyWith({
    bool? autoImport,
    bool? useGps,
    bool? useStepCounter,
    bool? keepScreenOn,
    Sport? lastSport,
    Set<Sport>? hidden,
    bool? useSensor,
    String? sensorAddress,
    String? sensorName,
    DateTime? loadSince,
    bool clearLoadSince = false,
    List<TrainingGoal>? goals,
  }) => WorkoutPrefs(
    autoImport: autoImport ?? this.autoImport,
    useGps: useGps ?? this.useGps,
    useStepCounter: useStepCounter ?? this.useStepCounter,
    keepScreenOn: keepScreenOn ?? this.keepScreenOn,
    lastSport: lastSport ?? this.lastSport,
    hidden: hidden ?? this.hidden,
    useSensor: useSensor ?? this.useSensor,
    sensorAddress: sensorAddress ?? this.sensorAddress,
    sensorName: sensorName ?? this.sensorName,
    loadSince: clearLoadSince ? null : loadSince ?? this.loadSince,
    goals: goals ?? this.goals,
  );

  Map<String, dynamic> toMap() => {
    'autoImport': autoImport,
    'useGps': useGps,
    'useStepCounter': useStepCounter,
    'keepScreenOn': keepScreenOn,
    'lastSport': lastSport.name,
    'hidden': [for (final s in hidden) s.name],
    'useSensor': useSensor,
    if (sensorAddress.isNotEmpty) 'sensorAddress': sensorAddress,
    if (sensorName.isNotEmpty) 'sensorName': sensorName,
    if (loadSince != null) 'loadSince': loadSince!.toIso8601String().substring(0, 10),
    'goals': [for (final g in goals) g.name],
  };

  factory WorkoutPrefs.fromMap(Map<dynamic, dynamic> map) => WorkoutPrefs(
    autoImport: map['autoImport'] as bool? ?? true,
    useGps: map['useGps'] as bool? ?? true,
    useStepCounter: map['useStepCounter'] as bool? ?? true,
    keepScreenOn: map['keepScreenOn'] as bool? ?? false,
    lastSport: Sport.byName(map['lastSport'] as String?),
    hidden: {
      for (final n in (map['hidden'] as List? ?? const []))
        if (Sport.values.asNameMap()[n] case final s?) s,
    },
    useSensor: map['useSensor'] as bool? ?? true,
    sensorAddress: '${map['sensorAddress'] ?? ''}',
    sensorName: '${map['sensorName'] ?? ''}',
    loadSince: DateTime.tryParse('${map['loadSince'] ?? ''}'),
    goals: [
      for (final n in (map['goals'] as List? ?? const []))
        if (TrainingGoal.values.asNameMap()[n] case final g?) g,
    ],
  );
}

/// Names of apps that write workouts to Health Connect. Empty when unknown.
String workoutAppName(String package) => switch (package) {
  'com.strava' => 'Strava',
  'com.garmin.android.apps.connectmobile' => 'Garmin Connect',
  'com.google.android.apps.fitness' => 'Google Fit',
  'com.samsung.android.app.health' || 'com.sec.android.app.shealth' => 'Samsung Health',
  'com.fitbit.FitbitMobile' => 'Fitbit',
  'fi.polar.polarflow' => 'Polar Flow',
  'com.stt.android.suunto' => 'Suunto',
  'com.huawei.health' => 'Huawei Health',
  'com.mi.health' || 'com.xiaomi.wearable' => 'Mi Fitness',
  'com.huami.watch.hmwatchmanager' => 'Zepp',
  'com.withings.wiscale2' => 'Withings',
  'com.wahoofitness.fitness' => 'Wahoo',
  'com.komoot.android' => 'komoot',
  'com.nike.plusgps' => 'Nike Run Club',
  'com.runtastic.android' => 'adidas Running',
  'com.google.android.apps.fitness.wear' || 'com.google.android.wearable.healthservices' => 'Pixel Watch',
  _ => '',
};
