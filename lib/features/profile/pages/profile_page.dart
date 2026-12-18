// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/core/widgets/section_label.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/settings/settings_actions.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/settings/state/settings_controller.dart';
import 'package:its_mai_life/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';

/// "About you": personal data and daily goals used by the trackers.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final settings = context.watch<SettingsController>();
    final controller = context.watch<ProfileController>();
    final p = controller.profile;
    final today = DateTime.now();
    final age = p.ageOn(today);
    final bmi = p.bmi;
    Future<void> save(UserProfile next) => controller.update(next);
    final hp = heartProfileOf(p, context.watch<WorkoutsController>().workouts, AppClock.today());
    final zoneRest = p.hrZonesReserve ? hp.restHr : 0;

    Future<int?> number(String title, num value, {String unit = ''}) async {
      final v = await showNumberKeypadDialog(
        context,
        title: title,
        value: value.toDouble(),
        unit: unit,
      );
      return v?.round();
    }

    return Scaffold(
      appBar: AppBar(title: Text(l.profile_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SectionLabel(l.profile_section_you),
          Card(
            child: Column(
              children: [
                PickerRow(
                  icon: LucideIcons.user,
                  title: l.edit_name,
                  value: settings.profileName.isEmpty
                      ? l.default_user
                      : settings.profileName,
                  onTap: () => SettingsActions.editName(context),
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.image,
                  title: l.change_photo,
                  value: null,
                  onTap: () => SettingsActions.pickProfilePhoto(context),
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.cake,
                  title: l.profile_birth_date,
                  subtitle: age == null ? null : l.profile_age(age),
                  value: p.birthDate == null
                      ? l.profile_not_set
                      : DateFormat.yMMMd().format(p.birthDate!),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: p.birthDate ?? DateTime(today.year - 30),
                      firstDate: DateTime(1900),
                      lastDate: today,
                    );
                    if (picked != null) {
                      await save(p.copyWith(birthDate: picked));
                    }
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.venusAndMars,
                  title: l.profile_sex,
                  value: _sexLabel(context, p.sex),
                  onTap: () => showOptionSheet(
                    context,
                    title: l.profile_sex,
                    options: [
                      for (final s in ProfileSex.values) _sexLabel(context, s),
                    ],
                    index: p.sex.index,
                    onSelected: (i) =>
                        save(p.copyWith(sex: ProfileSex.values[i])),
                  ),
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.ruler,
                  title: l.profile_height,
                  value: p.heightCm > 0
                      ? '${p.heightCm.round()} cm'
                      : l.profile_not_set,
                  onTap: () async {
                    final v = await number(
                      l.profile_height,
                      p.heightCm > 0 ? p.heightCm : 170,
                      unit: 'cm',
                    );
                    if (v != null) {
                      await save(p.copyWith(heightCm: v.toDouble()));
                    }
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.weight,
                  title: l.profile_weight,
                  subtitle: bmi == null
                      ? null
                      : l.profile_bmi(bmi.toStringAsFixed(1)),
                  value: p.weightKg > 0
                      ? '${_trim(p.weightKg)} kg'
                      : l.profile_not_set,
                  onTap: () async {
                    final v = await showNumberKeypadDialog(
                      context,
                      title: l.profile_weight,
                      value: p.weightKg > 0 ? p.weightKg : 70,
                      unit: 'kg',
                      decimals: true,
                    );
                    if (v != null) await save(p.copyWith(weightKg: v));
                  },
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.pencil,
                  title: l.profile_hr_manual,
                  subtitle: l.profile_hr_manual_sub,
                  trailing: Switch(
                    value: p.hrManual,
                    onChanged: (v) => save(
                      p.copyWith(
                        hrManual: v,
                        // Start from what was detected.
                        maxHeartRate: v && p.maxHeartRate <= 0 ? hp.maxHr : null,
                        restingHeartRate: v && p.restingHeartRate <= 0 && hp.restHr > 0 ? hp.restHr : null,
                      ),
                    ),
                  ),
                ),
                settingsDivider(context),
                if (p.hrManual) ...[
                  PickerRow(
                    icon: LucideIcons.heartPulse,
                    title: l.profile_resting_hr,
                    subtitle: l.profile_hr_set_manually,
                    value: hp.restHr > 0 ? '${hp.restHr} bpm' : l.profile_not_set,
                    onTap: () async {
                      final v = await number(l.profile_resting_hr, hp.restHr > 0 ? hp.restHr : 60, unit: 'bpm');
                      if (v != null) await save(p.copyWith(restingHeartRate: v));
                    },
                  ),
                  settingsDivider(context),
                  PickerRow(
                    icon: LucideIcons.heartPulse,
                    title: l.profile_max_hr_title,
                    subtitle: l.profile_hr_set_manually,
                    value: '${hp.maxHr} bpm',
                    onTap: () async {
                      final v = await number(l.profile_max_hr_title, hp.maxHr, unit: 'bpm');
                      if (v != null) await save(p.copyWith(maxHeartRate: v));
                    },
                  ),
                ] else ...[
                  // Detected: shown, not edited; the switch above sets them by hand.
                  SettingRow(
                    key: const ValueKey('profile-rest-auto'),
                    icon: LucideIcons.heartPulse,
                    title: l.profile_resting_hr,
                    subtitle: hp.restSource == HrSource.detected
                        ? l.profile_hr_rest_detected(hp.restDays)
                        : l.profile_hr_rest_none,
                    trailing: Text(
                      hp.restHr > 0 ? '${hp.restHr} bpm' : l.profile_not_set,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  settingsDivider(context),
                  SettingRow(
                    key: const ValueKey('profile-max-auto'),
                    icon: LucideIcons.heartPulse,
                    title: l.profile_max_hr_title,
                    subtitle: switch (hp.maxSource) {
                      HrSource.detected => l.profile_hr_max_detected(hp.maxWorkouts),
                      HrSource.age => l.profile_hr_max_age,
                      _ => l.profile_hr_max_default,
                    },
                    trailing: Text('${hp.maxHr} bpm', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  settingsDivider(context),
                  PickerRow(
                    key: const ValueKey('profile-hr-recalc'),
                    icon: LucideIcons.refreshCw,
                    title: l.profile_hr_recalc,
                    subtitle: l.profile_hr_recalc_sub,
                    value: '',
                    onTap: () async {
                      final workouts = context.read<WorkoutsController>().workouts;
                      await recalculateHeartProfile(workouts, AppClock.today());
                      final again = heartProfileOf(p, workouts, AppClock.today());
                      // Saving the same profile redraws the page with the new values.
                      await save(p);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              l.profile_hr_recalc_done(again.restHr > 0 ? '${again.restHr}' : '–', again.maxHr),
                            ),
                          ),
                        );
                      }
                    },
                  ),
                ],
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.gauge,
                  title: l.profile_hr_zones_reserve,
                  subtitle: [
                    l.profile_hr_zones_reserve_sub,
                    for (var z = 1; z <= 5; z++)
                      'Z$z  ${zoneBpm(0.4 + z * 0.1, hp.maxHr, restHr: zoneRest).round()}'
                          '${z == 5 ? '+' : '–${zoneBpm(0.5 + z * 0.1, hp.maxHr, restHr: zoneRest).round() - 1}'} bpm',
                  ].join('\n'),
                  trailing: Switch(
                    value: p.hrZonesReserve,
                    onChanged: (v) => save(p.copyWith(hrZonesReserve: v)),
                  ),
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.activity,
                  title: l.profile_activity,
                  value: _activityLabel(context, p.activity),
                  onTap: () => showOptionSheet(
                    context,
                    title: l.profile_activity,
                    options: [
                      for (final a in ActivityLevel.values)
                        _activityLabel(context, a),
                    ],
                    index: p.activity.index,
                    onSelected: (i) =>
                        save(p.copyWith(activity: ActivityLevel.values[i])),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SectionLabel(l.profile_section_goals),
          Card(
            child: Column(
              children: [
                PickerRow(
                  icon: LucideIcons.moon,
                  title: l.profile_sleep_goal,
                  value: formatDuration(Duration(minutes: p.sleepGoalMinutes)),
                  onTap: () async {
                    final v = await showNumberKeypadDialog(
                      context,
                      title: l.profile_sleep_goal,
                      value: p.sleepGoalMinutes / 60,
                      unit: 'h',
                      decimals: true,
                    );
                    if (v != null) {
                      await save(
                        p.copyWith(sleepGoalMinutes: (v * 60).round()),
                      );
                    }
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.bedDouble,
                  title: l.profile_bedtime,
                  value: formatMinuteOfDay(context, p.bedtimeMinute),
                  onTap: () async {
                    final v = await pickMinuteOfDay(context, p.bedtimeMinute);
                    if (v != null) await save(p.copyWith(bedtimeMinute: v));
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.alarmClock,
                  title: l.profile_wake_time,
                  value: formatMinuteOfDay(context, p.wakeMinute),
                  onTap: () async {
                    final v = await pickMinuteOfDay(context, p.wakeMinute);
                    if (v != null) await save(p.copyWith(wakeMinute: v));
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.footprints,
                  title: l.profile_step_goal,
                  value: NumberFormat.decimalPattern().format(p.stepGoal),
                  onTap: () async {
                    final v = await number(l.profile_step_goal, p.stepGoal);
                    if (v != null && v > 0) await save(p.copyWith(stepGoal: v));
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.glassWater,
                  title: l.profile_water_goal,
                  value: '${p.waterGoalMl} ml',
                  onTap: () async {
                    final v = await number(
                      l.profile_water_goal,
                      p.waterGoalMl,
                      unit: 'ml',
                    );
                    if (v != null && v > 0) {
                      await save(p.copyWith(waterGoalMl: v));
                    }
                  },
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.dumbbell,
                  title: l.profile_weekly_workouts,
                  value: '${p.weeklyWorkouts}×',
                  onTap: () async {
                    final v = await number(
                      l.profile_weekly_workouts,
                      p.weeklyWorkouts,
                    );
                    if (v != null) await save(p.copyWith(weeklyWorkouts: v));
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SectionLabel(l.profile_section_focus),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final area in FocusArea.values)
                    FilterChip(
                      label: Text(_areaLabel(context, area)),
                      selected: p.focusAreas.contains(area),
                      onSelected: (on) => save(
                        p.copyWith(
                          focusAreas: on
                              ? {...p.focusAreas, area}
                              : ({...p.focusAreas}..remove(area)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: PickerRow(
              icon: LucideIcons.notebookPen,
              title: l.profile_about,
              subtitle: p.about.isEmpty ? l.profile_about_hint : p.about,
              value: null,
              onTap: () async {
                final v = await showTextInputDialog(
                  context,
                  title: l.profile_about,
                  initial: p.about,
                  hint: l.profile_about_hint,
                  maxLines: 6,
                );
                if (v != null) await save(p.copyWith(about: v.trim()));
              },
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              l.profile_privacy,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

String _trim(double v) =>
    v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

String _sexLabel(BuildContext context, ProfileSex s) => switch (s) {
  ProfileSex.unspecified => context.l10n.profile_not_set,
  ProfileSex.female => context.l10n.profile_sex_female,
  ProfileSex.male => context.l10n.profile_sex_male,
  ProfileSex.other => context.l10n.profile_sex_other,
};

String _activityLabel(BuildContext context, ActivityLevel a) => switch (a) {
  ActivityLevel.unspecified => context.l10n.profile_not_set,
  ActivityLevel.sedentary => context.l10n.activity_sedentary,
  ActivityLevel.light => context.l10n.activity_light,
  ActivityLevel.moderate => context.l10n.activity_moderate,
  ActivityLevel.active => context.l10n.activity_active,
  ActivityLevel.athlete => context.l10n.activity_athlete,
};

String _areaLabel(BuildContext context, FocusArea a) => switch (a) {
  FocusArea.health => context.l10n.area_health,
  FocusArea.fitness => context.l10n.area_fitness,
  FocusArea.sleep => context.l10n.area_sleep,
  FocusArea.mind => context.l10n.area_mind,
  FocusArea.work => context.l10n.area_work,
  FocusArea.learning => context.l10n.area_learning,
  FocusArea.social => context.l10n.area_social,
  FocusArea.finance => context.l10n.area_finance,
};
