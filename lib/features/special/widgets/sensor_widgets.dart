// its mAI life: the live heart rate of the strap while recording, and a
// small chip with the paired sensor.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/pages/workout_detail_page.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';

IconData batteryIcon(int pct) => pct >= 70
    ? LucideIcons.batteryFull
    : pct >= 35
    ? LucideIcons.batteryMedium
    : pct >= 10
    ? LucideIcons.batteryLow
    : LucideIcons.batteryWarning;

/// Heart rate, zone, HRV, battery and contact of the strap, big.
class LiveHeart extends StatelessWidget {
  const LiveHeart({super.key, required this.sensor, this.large = false});

  final SensorState sensor;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final profile = context.watch<ProfileController>().profile;
    final maxHr = maxHrFor(
      profile.maxHeartRateOn(AppClock.today()),
      context.read<WorkoutsController>().workouts,
    );
    final s = sensor;
    final muted = context.tokens.muted;
    final live = s.connected && s.hr > 0;
    final restHr = zoneRestHrFor(profile);
    final zone = live ? zoneOf(s.hr.toDouble(), maxHr, restHr: restHr) : -1;
    final color = zone < 0 ? muted : hrZoneColors[zone];
    final status = !s.connected
        ? l.sensor_connecting
        : s.noContact
        ? l.sensor_no_contact
        : s.hr <= 0
        ? l.sensor_waiting
        : 'Z$zone ${zoneName(context, zone)}';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(LucideIcons.heart, color: color, size: large ? 30 : 24),
              const SizedBox(width: 10),
              Text(
                live ? '${s.hr}' : '––',
                style: TextStyle(
                  fontSize: large ? 44 : 34,
                  fontWeight: FontWeight.w900,
                  color: live ? color : muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('bpm', style: TextStyle(color: muted)),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    status,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: s.noContact ? zoneColors[4] : color,
                    ),
                  ),
                  if (s.rmssd != null)
                    Text(
                      'HRV ${s.rmssd!.round()} ms',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                ],
              ),
            ],
          ),
          if (live) ...[
            const SizedBox(height: 8),
            _ZoneBar(hr: s.hr, maxHr: maxHr, restHr: restHr),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(LucideIcons.bluetooth, size: 13, color: muted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  s.name.isNotEmpty ? s.name : l.sensor_title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
              ),
              if (s.cadence > 0) ...[
                Text(
                  '${s.cadence} spm',
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
                const SizedBox(width: 10),
              ],
              if (s.battery >= 0) ...[
                Icon(batteryIcon(s.battery), size: 14, color: muted),
                const SizedBox(width: 3),
                Text(
                  '${s.battery} %',
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ZoneBar extends StatelessWidget {
  const _ZoneBar({required this.hr, required this.maxHr, required this.restHr});

  final int hr;
  final int maxHr;
  final int restHr;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Zones 1 to 5: from 50 % to 100 % of the reserve.
      final f = ((zoneShare(hr.toDouble(), maxHr, restHr: restHr) - 0.5) / 0.5).clamp(0.0, 1.0);
      return SizedBox(
        height: 14,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              top: 4,
              bottom: 4,
              child: Row(
                children: [
                  for (var i = 0; i < 5; i++)
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: hrZoneColors[i + 1].withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              left: (box.maxWidth - 14) * f,
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black26),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
