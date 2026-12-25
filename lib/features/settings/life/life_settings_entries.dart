// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/agenda/pages/agenda_page.dart';
import 'package:its_mai_life/features/experimental/pages/experimental_page.dart';
import 'package:its_mai_life/features/motivation/pages/motivation_page.dart';
import 'package:its_mai_life/features/planner/pages/planner_settings_page.dart';
import 'package:its_mai_life/features/planner/pages/time_perception_settings_page.dart';
import 'package:its_mai_life/features/today/day_cards_page.dart';
import 'package:its_mai_life/features/profile/pages/health_page.dart';
import 'package:its_mai_life/features/profile/pages/profile_page.dart';
import 'package:its_mai_life/features/special/pages/workouts_page.dart';
import 'package:its_mai_life/features/special/widgets/recommended_sheet.dart';
import 'package:its_mai_life/features/sync/pages/influx_page.dart';
import 'package:its_mai_life/features/sync/pages/webdav_page.dart';
import 'package:its_mai_life/features/today/smart_settings.dart';
import 'package:its_mai_life/features/weather/weather_widgets.dart';

/// One row of the "Your life" settings group. Each app style (Classic,
/// Minimal, Express, Neon) draws these with its own row widget.
typedef LifeSettingsEntry = ({
  IconData icon,
  String title,
  String subtitle,
  Widget Function() page,
});

List<LifeSettingsEntry> lifeSettingsEntries(BuildContext context) {
  final l = context.l10n;
  return [
    (
      icon: LucideIcons.userRound,
      title: l.profile_title,
      subtitle: l.profile_sub,
      page: () => const ProfilePage(),
    ),
    (
      icon: LucideIcons.heartPulse,
      title: l.health_title,
      subtitle: l.health_sub,
      page: () => const HealthPage(),
    ),
    (
      icon: LucideIcons.layoutTemplate,
      title: l.templates_title,
      subtitle: l.templates_sub,
      page: () => const TemplatesPage(),
    ),
    (
      icon: LucideIcons.sparkles,
      title: l.smart_views,
      subtitle: l.smart_settings_sub,
      page: () => const SmartViewsSettingsPage(),
    ),
    (
      icon: LucideIcons.dumbbell,
      title: l.workouts_title,
      subtitle: l.workouts_sub,
      page: () => const WorkoutsPage(),
    ),
    (
      icon: LucideIcons.calendarCheck,
      title: l.agenda_title,
      subtitle: l.agenda_sub,
      page: () => const AgendaPage(),
    ),
    (
      icon: LucideIcons.calendarRange,
      title: l.planner_settings,
      subtitle: l.planner_settings_sub,
      page: () => const PlannerSettingsPage(),
    ),
    (
      icon: LucideIcons.hourglass,
      title: l.time_layer,
      subtitle: l.time_layer_entry_sub,
      page: () => const TimePerceptionSettingsPage(),
    ),
    (
      icon: LucideIcons.sunrise,
      title: l.day_cards_title,
      subtitle: l.day_cards_sub,
      page: () => const DayCardsPage(),
    ),
    (
      icon: LucideIcons.cloudSun,
      title: l.weather_title,
      subtitle: l.weather_sub,
      page: () => const WeatherPage(),
    ),
    (
      icon: LucideIcons.trophy,
      title: l.motivation_title,
      subtitle: l.motivation_sub,
      page: () => const MotivationPage(),
    ),
    (
      icon: LucideIcons.cloud,
      title: l.webdav_title,
      subtitle: l.webdav_sub,
      page: () => const WebDavPage(),
    ),
    (
      icon: LucideIcons.database,
      title: l.influx_title,
      subtitle: l.influx_sub,
      page: () => const InfluxPage(),
    ),
    (
      icon: LucideIcons.flaskConical,
      title: l.exp_title,
      subtitle: l.exp_sub,
      page: () => const ExperimentalPage(),
    ),
  ];
}
