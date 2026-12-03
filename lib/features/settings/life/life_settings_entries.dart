// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/motivation/pages/motivation_page.dart';
import 'package:its_mai_life/features/profile/pages/health_page.dart';
import 'package:its_mai_life/features/profile/pages/profile_page.dart';
import 'package:its_mai_life/features/sync/pages/webdav_page.dart';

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
  ];
}
