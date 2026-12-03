// its mAI life: sync through a WebDAV folder (Nextcloud, ownCloud, any
// WebDAV server). Off until the user turns it on.
// SPDX-License-Identifier: GPL-3.0-only
//
// Works like Streak's shared-folder sync: every device uploads its own
// backup file and merges the others'. Remote files are mirrored into a
// private folder first, then the folder-sync merge runs on that mirror.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/features/sync/data/webdav_client.dart';
import 'package:its_mai_life/services/backup_service.dart';
import 'package:its_mai_life/services/folder_sync.dart';

class WebDavConfig {
  const WebDavConfig({
    this.enabled = false,
    this.url = '',
    this.user = '',
    this.password = '',
    this.lastSync,
    this.lastError = '',
  });

  final bool enabled;
  final String url;
  final String user;
  final String password;
  final DateTime? lastSync;
  final String lastError;

  bool get complete => url.trim().isNotEmpty;

  /// Only https is allowed: Android blocks plain http and passwords would
  /// travel unencrypted.
  bool get secure => Uri.tryParse(url.trim())?.scheme == 'https';

  WebDavConfig copyWith({
    bool? enabled,
    String? url,
    String? user,
    String? password,
    DateTime? lastSync,
    String? lastError,
  }) =>
      WebDavConfig(
        enabled: enabled ?? this.enabled,
        url: url ?? this.url,
        user: user ?? this.user,
        password: password ?? this.password,
        lastSync: lastSync ?? this.lastSync,
        lastError: lastError ?? this.lastError,
      );

  Map<String, dynamic> toMap() => {
        'enabled': enabled,
        'url': url,
        'user': user,
        'password': password,
        if (lastSync != null) 'lastSync': lastSync!.toIso8601String(),
        'lastError': lastError,
      };

  factory WebDavConfig.fromMap(Map<dynamic, dynamic> map) => WebDavConfig(
        enabled: map['enabled'] == true,
        url: '${map['url'] ?? ''}',
        user: '${map['user'] ?? ''}',
        password: '${map['password'] ?? ''}',
        lastSync: DateTime.tryParse('${map['lastSync'] ?? ''}'),
        lastError: '${map['lastError'] ?? ''}',
      );
}

class WebDavSync {
  const WebDavSync._();

  /// Device-local: never part of a backup, so the password stays here.
  static const storeKey = 'lifeWebDav';
  static const _seenKey = 'webdavSeenAt';
  static const _seenByKey = 'webdavSeenBy';
  static const _prefix = 'streak_backup_';
  static const _keepOwn = 3;

  @visibleForTesting
  static WebDavClient Function(WebDavConfig config)? clientFactory;

  @visibleForTesting
  static Directory? mirrorOverride;

  static WebDavConfig get config =>
      WebDavConfig.fromMap(LocalStore.settingMap(storeKey));

  static bool get isOn {
    final c = config;
    return c.enabled && c.complete && c.secure;
  }

  static Future<void> save(WebDavConfig config) =>
      LocalStore.writeSetting(storeKey, config.toMap());

  static WebDavClient _client(WebDavConfig c) =>
      clientFactory?.call(c) ??
      WebDavClient(url: c.url.trim(), user: c.user, password: c.password);

  static Future<Directory> _mirror() async {
    final dir = mirrorOverride ??
        Directory('${(await getApplicationSupportDirectory()).path}/webdav');
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  static bool _isBackup(String name) =>
      name.startsWith(_prefix) && name.endsWith('.json');

  /// Checks that the server answers and the folder can be used.
  static Future<String?> test(WebDavConfig c) async {
    if (!c.secure) return 'https';
    final client = _client(c);
    try {
      await client.ensureFolder();
      await client.list();
      return null;
    } on WebDavException catch (e) {
      return e.unauthorized ? 'login' : e.message;
    } catch (e) {
      return '$e';
    } finally {
      client.close();
    }
  }

  /// Downloads the other devices' new backups into the mirror. Network only,
  /// so it runs outside the store's write guard.
  static Future<void> fetch() async {
    final c = config;
    if (!isOn) return;
    final client = _client(c);
    try {
      await client.ensureFolder();
      final remote = [
        for (final e in await client.list())
          if (!e.isFolder && _isBackup(e.name)) e,
      ];
      final dir = await _mirror();
      final self = LocalStore.deviceId;
      final names = {for (final e in remote) e.name};
      for (final f in dir.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        if (_isBackup(name) && !names.contains(name)) await f.delete();
      }
      for (final e in remote) {
        if (e.name.endsWith('_$self.json')) continue;
        final local = File('${dir.path}/${e.name}');
        if (local.existsSync()) continue;
        final text = await client.getText(e.name);
        await local.writeAsString(text, flush: true);
      }
      await save(config.copyWith(lastError: ''));
    } catch (e) {
      debugPrint('WebDAV fetch failed: $e');
      await save(config.copyWith(lastError: '$e'));
      rethrow;
    } finally {
      client.close();
    }
  }

  /// Merges what [fetch] downloaded. Returns how many records changed.
  static Future<int> merge() async {
    if (!isOn) return 0;
    final dir = await _mirror();
    return FolderSync.pull(
      folder: dir.path,
      seenKey: _seenKey,
      seenByKey: _seenByKey,
    );
  }

  /// Uploads this device's state and removes its older uploads.
  static Future<bool> push() async {
    final c = config;
    if (!isOn) return false;
    final dir = await _mirror();
    final out = Directory('${dir.path}/out');
    final path = await BackupService.runAuto(
      folder: out.path,
      readable: false,
      archive: false,
    );
    if (path == null) return false;
    final file = File(path);
    final name = file.uri.pathSegments.last;
    final client = _client(c);
    try {
      await client.ensureFolder();
      await client.putText(name, await file.readAsString());
      final self = LocalStore.deviceId;
      final own = [
        for (final e in await client.list())
          if (_isBackup(e.name) && e.name.endsWith('_$self.json')) e.name,
      ]..sort((a, b) => b.compareTo(a));
      for (final old in own.skip(_keepOwn)) {
        await client.delete(old);
      }
      await save(config.copyWith(lastSync: DateTime.now(), lastError: ''));
      return true;
    } catch (e) {
      debugPrint('WebDAV upload failed: $e');
      await save(config.copyWith(lastError: '$e'));
      return false;
    } finally {
      client.close();
      try {
        await out.delete(recursive: true);
      } catch (_) {}
    }
  }
}
