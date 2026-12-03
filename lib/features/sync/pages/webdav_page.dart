// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/settings/settings_actions.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/sync/data/webdav_sync.dart';
import 'package:its_mai_life/services/auto_sync.dart';

class WebDavPage extends StatefulWidget {
  const WebDavPage({super.key});

  @override
  State<WebDavPage> createState() => _WebDavPageState();
}

class _WebDavPageState extends State<WebDavPage> {
  late WebDavConfig _config = WebDavSync.config;
  bool _busy = false;
  String? _status;
  bool _good = false;

  Future<void> _save(WebDavConfig next) async {
    setState(() => _config = next);
    await WebDavSync.save(next);
  }

  String _explain(String? error) {
    final l = context.l10n;
    return switch (error) {
      null => l.webdav_ok,
      'https' => l.webdav_https_only,
      'login' => l.webdav_login_failed,
      _ => l.webdav_failed(error),
    };
  }

  Future<void> _test() async {
    setState(() => _busy = true);
    final error = await WebDavSync.test(_config);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _good = error == null;
      _status = _explain(error);
    });
  }

  Future<void> _syncNow() async {
    setState(() => _busy = true);
    String? error;
    try {
      await WebDavSync.fetch();
      final brought = await LocalStore.guardWrites(WebDavSync.merge);
      if (brought > 0 && mounted) await SettingsActions.reloadAll(context);
      if (!await WebDavSync.push()) error = WebDavSync.config.lastError;
    } catch (e) {
      error = '$e';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _config = WebDavSync.config;
      _good = error == null || error.isEmpty;
      _status = _good ? context.l10n.webdav_ok : _explain(error);
    });
  }

  Future<void> _edit(
    String title,
    String value,
    WebDavConfig Function(String) apply, {
    String? hint,
    bool obscure = false,
    TextInputType? keyboard,
  }) async {
    final v = await showTextInputDialog(
      context,
      title: title,
      initial: obscure ? '' : value,
      hint: hint,
      obscure: obscure,
      keyboard: keyboard,
    );
    if (v != null) await _save(apply(v.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = _config;
    final last = c.lastSync;
    return Scaffold(
      appBar: AppBar(title: Text(l.webdav_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Text(l.webdav_intro),
          ),
          Card(
            child: SettingRow(
              icon: LucideIcons.cloud,
              title: l.webdav_enabled,
              subtitle: last == null
                  ? l.webdav_never
                  : l.webdav_last_sync(DateFormat.yMMMd().add_Hm().format(last)),
              trailing: Switch(
                value: c.enabled,
                onChanged: c.complete && c.secure
                    ? (v) async {
                        await _save(c.copyWith(enabled: v));
                        if (v) {
                          AutoSync.resume();
                          AutoSync.changed();
                        }
                      }
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                PickerRow(
                  icon: LucideIcons.link,
                  title: l.webdav_url,
                  subtitle: c.url.isEmpty
                      ? null
                      : c.secure
                          ? c.url
                          : l.webdav_https_only,
                  value: c.url.isEmpty ? l.webdav_not_set : null,
                  onTap: () => _edit(
                    l.webdav_url,
                    c.url,
                    (v) => c.copyWith(
                      url: v,
                      enabled: c.enabled && v.startsWith('https://'),
                    ),
                    hint: l.webdav_url_hint,
                    keyboard: TextInputType.url,
                  ),
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.user,
                  title: l.webdav_user,
                  value: c.user.isEmpty ? l.webdav_not_set : c.user,
                  onTap: () => _edit(
                    l.webdav_user,
                    c.user,
                    (v) => c.copyWith(user: v),
                  ),
                ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.keyRound,
                  title: l.webdav_password,
                  subtitle: l.webdav_password_hint,
                  value: c.password.isEmpty
                      ? l.webdav_not_set
                      : l.webdav_password_set,
                  onTap: () => _edit(
                    l.webdav_password,
                    c.password,
                    (v) => c.copyWith(password: v),
                    obscure: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy || !c.complete ? null : _test,
                  icon: const Icon(LucideIcons.plugZap, size: 18),
                  label: Text(l.webdav_test),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy || !WebDavSync.isOn ? null : _syncNow,
                  icon: const Icon(LucideIcons.refreshCw, size: 18),
                  label: Text(l.webdav_sync_now),
                ),
              ),
            ],
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          if (_status != null || c.lastError.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _status ?? _explain(c.lastError),
              style: TextStyle(
                color: _good || (_status == null && c.lastError.isEmpty)
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              l.webdav_private,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
