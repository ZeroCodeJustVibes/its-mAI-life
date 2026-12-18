// its mAI life: debug data to share when something looks wrong.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/utils/app_snackbar.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/services/debug_export.dart';

class DebugPage extends StatefulWidget {
  const DebugPage({super.key});

  @override
  State<DebugPage> createState() => _DebugPageState();
}

class _DebugPageState extends State<DebugPage> {
  int? _recordings;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    DebugExport.recordings().then((n) {
      if (mounted) setState(() => _recordings = n);
    });
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      await DebugExport.share(
        profile: context.read<ProfileController>().profile,
        workouts: context.read<WorkoutsController>().workouts,
        version: '${info.version}+${info.buildNumber}',
      );
    } catch (e) {
      if (mounted) AppSnackbar.error(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    return Scaffold(
      appBar: AppBar(title: Text(l.debug_title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(l.debug_body, style: TextStyle(height: 1.45, color: muted)),
          const SizedBox(height: 12),
          Text(
            l.debug_recordings(_recordings ?? 0, DebugExport.keep),
            style: TextStyle(fontSize: 12.5, color: muted),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _export,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(LucideIcons.share2),
            label: Text(l.debug_export),
          ),
        ],
      ),
    );
  }
}
