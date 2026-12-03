// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/today/day_cards.dart';

/// Settings for the start-of-day and end-of-day cards.
class DayCardsPage extends StatelessWidget {
  const DayCardsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cards = context.watch<DayCardsController>();
    return Scaffold(
      appBar: AppBar(title: Text(l.day_cards_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Column(
              children: [
                SettingRow(
                  icon: LucideIcons.sunrise,
                  title: l.day_cards_start,
                  subtitle: l.day_cards_start_sub,
                  trailing: Switch(
                    value: cards.startEnabled,
                    onChanged: cards.setStart,
                  ),
                ),
                settingsDivider(context),
                SettingRow(
                  icon: LucideIcons.sunset,
                  title: l.day_cards_end,
                  subtitle: l.day_cards_end_sub,
                  trailing: Switch(
                    value: cards.endEnabled,
                    onChanged: cards.setEnd,
                  ),
                ),
                if (cards.endEnabled) ...[
                  settingsDivider(context),
                  PickerRow(
                    icon: LucideIcons.clock,
                    title: l.day_cards_end_time,
                    value: formatMinuteOfDay(context, cards.endMinute),
                    onTap: () async {
                      final v = await pickMinuteOfDay(context, cards.endMinute);
                      if (v != null) await cards.setEndMinute(v);
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
