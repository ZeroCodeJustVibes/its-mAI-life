// its mAI life: the facts about the user that trackers can use.
// SPDX-License-Identifier: GPL-3.0-only

enum ProfileSex { unspecified, female, male, other }

enum ActivityLevel { unspecified, sedentary, light, moderate, active, athlete }

/// Life areas the user cares about. Used to suggest habits and, later, by the
/// AI features to understand what matters to the user.
enum FocusArea { health, fitness, sleep, mind, work, learning, social, finance }

/// Personal data and daily goals. Everything is optional: a value of 0 (or
/// null) means "not set", and every tracker has a sensible fallback.
class UserProfile {
  const UserProfile({
    this.birthDate,
    this.sex = ProfileSex.unspecified,
    this.heightCm = 0,
    this.weightKg = 0,
    this.restingHeartRate = 0,
    this.maxHeartRate = 0,
    this.hrManual = false,
    this.hrZonesReserve = true,
    this.activity = ActivityLevel.unspecified,
    this.sleepGoalMinutes = 480,
    this.bedtimeMinute = 23 * 60,
    this.wakeMinute = 7 * 60,
    this.stepGoal = 8000,
    this.waterGoalMl = 2000,
    this.weeklyWorkouts = 3,
    this.focusAreas = const {},
    this.about = '',
  });

  final DateTime? birthDate;
  final ProfileSex sex;
  final double heightCm;
  final double weightKg;
  final int restingHeartRate;

  /// Maximum heart rate set by hand; 0 when not set.
  final int maxHeartRate;

  /// Resting and maximum heart rate as set by hand instead of detected from
  /// what was recorded.
  final bool hrManual;

  /// Heart rate zones from the heart rate reserve (Karvonen), the default,
  /// instead of the share of the maximum.
  final bool hrZonesReserve;
  final ActivityLevel activity;

  /// Wanted sleep per night, in minutes.
  final int sleepGoalMinutes;

  /// Minutes after midnight.
  final int bedtimeMinute;
  final int wakeMinute;
  final int stepGoal;
  final int waterGoalMl;
  final int weeklyWorkouts;
  final Set<FocusArea> focusAreas;

  /// Free text: "what matters to me". Kept for later AI features.
  final String about;

  int? ageOn(DateTime day) {
    final born = birthDate;
    if (born == null) return null;
    var age = day.year - born.year;
    if (day.month < born.month || (day.month == born.month && day.day < born.day)) {
      age--;
    }
    return age < 0 ? null : age;
  }

  double? get bmi {
    if (heightCm <= 0 || weightKg <= 0) return null;
    final m = heightCm / 100;
    return weightKg / (m * m);
  }

  /// The common 220 - age estimate. Null without a birth date.
  int? maxHeartRateOn(DateTime day) {
    final age = ageOn(day);
    return age == null ? null : 220 - age;
  }

  /// Rough energy use for an activity with the given MET value, in kcal.
  /// Uses 70 kg when no weight is set.
  double kcalFor({required double met, required Duration duration}) {
    final weight = weightKg > 0 ? weightKg : 70.0;
    return met * weight * duration.inSeconds / 3600;
  }

  UserProfile copyWith({
    DateTime? birthDate,
    bool clearBirthDate = false,
    ProfileSex? sex,
    double? heightCm,
    double? weightKg,
    int? restingHeartRate,
    int? maxHeartRate,
    bool? hrManual,
    bool? hrZonesReserve,
    ActivityLevel? activity,
    int? sleepGoalMinutes,
    int? bedtimeMinute,
    int? wakeMinute,
    int? stepGoal,
    int? waterGoalMl,
    int? weeklyWorkouts,
    Set<FocusArea>? focusAreas,
    String? about,
  }) => UserProfile(
    birthDate: clearBirthDate ? null : birthDate ?? this.birthDate,
    sex: sex ?? this.sex,
    heightCm: heightCm ?? this.heightCm,
    weightKg: weightKg ?? this.weightKg,
    restingHeartRate: restingHeartRate ?? this.restingHeartRate,
    maxHeartRate: maxHeartRate ?? this.maxHeartRate,
    hrManual: hrManual ?? this.hrManual,
    hrZonesReserve: hrZonesReserve ?? this.hrZonesReserve,
    activity: activity ?? this.activity,
    sleepGoalMinutes: sleepGoalMinutes ?? this.sleepGoalMinutes,
    bedtimeMinute: bedtimeMinute ?? this.bedtimeMinute,
    wakeMinute: wakeMinute ?? this.wakeMinute,
    stepGoal: stepGoal ?? this.stepGoal,
    waterGoalMl: waterGoalMl ?? this.waterGoalMl,
    weeklyWorkouts: weeklyWorkouts ?? this.weeklyWorkouts,
    focusAreas: focusAreas ?? this.focusAreas,
    about: about ?? this.about,
  );

  Map<String, dynamic> toMap() => {
    if (birthDate != null)
      'birthDate':
          '${birthDate!.year.toString().padLeft(4, '0')}-'
          '${birthDate!.month.toString().padLeft(2, '0')}-'
          '${birthDate!.day.toString().padLeft(2, '0')}',
    'sex': sex.name,
    'heightCm': heightCm,
    'weightKg': weightKg,
    'restingHeartRate': restingHeartRate,
    'maxHeartRate': maxHeartRate,
    'hrManual': hrManual,
    'hrZonesKarvonen': hrZonesReserve,
    'activity': activity.name,
    'sleepGoalMinutes': sleepGoalMinutes,
    'bedtimeMinute': bedtimeMinute,
    'wakeMinute': wakeMinute,
    'stepGoal': stepGoal,
    'waterGoalMl': waterGoalMl,
    'weeklyWorkouts': weeklyWorkouts,
    'focusAreas': [for (final a in focusAreas) a.name],
    'about': about,
  };

  factory UserProfile.fromMap(Map<dynamic, dynamic> map) {
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      return fallback;
    }

    num n(Object? v, num fallback) => v is num ? v : fallback;
    const d = UserProfile();
    return UserProfile(
      birthDate: DateTime.tryParse('${map['birthDate'] ?? ''}'),
      sex: pick(ProfileSex.values, map['sex'], ProfileSex.unspecified),
      heightCm: n(map['heightCm'], 0).toDouble(),
      weightKg: n(map['weightKg'], 0).toDouble(),
      restingHeartRate: n(map['restingHeartRate'], 0).toInt(),
      maxHeartRate: n(map['maxHeartRate'], 0).toInt(),
      hrManual: map['hrManual'] == true,
      hrZonesReserve: map['hrZonesKarvonen'] != false,
      activity: pick(
        ActivityLevel.values,
        map['activity'],
        ActivityLevel.unspecified,
      ),
      sleepGoalMinutes: n(map['sleepGoalMinutes'], d.sleepGoalMinutes).toInt(),
      bedtimeMinute: n(map['bedtimeMinute'], d.bedtimeMinute).toInt(),
      wakeMinute: n(map['wakeMinute'], d.wakeMinute).toInt(),
      stepGoal: n(map['stepGoal'], d.stepGoal).toInt(),
      waterGoalMl: n(map['waterGoalMl'], d.waterGoalMl).toInt(),
      weeklyWorkouts: n(map['weeklyWorkouts'], d.weeklyWorkouts).toInt(),
      focusAreas: {
        for (final name in (map['focusAreas'] as List? ?? const []))
          for (final a in FocusArea.values)
            if (a.name == name) a,
      },
      about: '${map['about'] ?? ''}',
    );
  }
}
