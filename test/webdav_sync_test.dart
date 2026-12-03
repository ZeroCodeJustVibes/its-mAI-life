// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/features/sync/data/webdav_client.dart';
import 'package:its_mai_life/features/sync/data/webdav_sync.dart';

import 'support/app_harness.dart';

/// A tiny in-memory WebDAV server: one folder, flat files.
class _FakeDav {
  final files = <String, String>{};
  late HttpServer server;
  bool folder = false;
  String? requiredAuth;

  Uri get url => Uri.parse('http://127.0.0.1:${server.port}/dav/');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final res = req.response;
      if (requiredAuth != null &&
          req.headers.value(HttpHeaders.authorizationHeader) != requiredAuth) {
        res.statusCode = 401;
        await res.close();
        return;
      }
      final name = Uri.decodeComponent(
        req.uri.pathSegments.where((s) => s.isNotEmpty).skip(1).join('/'),
      );
      switch (req.method) {
        case 'MKCOL':
          res.statusCode = folder ? 405 : 201;
          folder = true;
        case 'PROPFIND':
          final body = StringBuffer(
            '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
            '<d:response><d:href>/dav/</d:href><d:propstat><d:prop>'
            '<d:resourcetype><d:collection/></d:resourcetype>'
            '</d:prop></d:propstat></d:response>',
          );
          for (final e in files.entries) {
            body.write(
              '<d:response><d:href>/dav/${Uri.encodeComponent(e.key)}</d:href>'
              '<d:propstat><d:prop><d:resourcetype/>'
              '<d:getcontentlength>${e.value.length}</d:getcontentlength>'
              '<d:getlastmodified>Tue, 01 Dec 2026 10:00:00 GMT</d:getlastmodified>'
              '</d:prop></d:propstat></d:response>',
            );
          }
          body.write('</d:multistatus>');
          res.statusCode = 207;
          res.write(body);
        case 'PUT':
          files[name] = await utf8.decoder.bind(req).join();
          res.statusCode = 201;
        case 'GET':
          final text = files[name];
          res.statusCode = text == null ? 404 : 200;
          if (text != null) res.write(text);
        case 'DELETE':
          res.statusCode = files.remove(name) == null ? 404 : 204;
        default:
          res.statusCode = 405;
      }
      await res.close();
    });
  }
}

void main() {
  useEmptyStore();

  late _FakeDav dav;
  late Directory mirror;

  setUp(() async {
    HttpOverrides.global = null;
    dav = _FakeDav();
    await dav.start();
    mirror = await Directory.systemTemp.createTemp('webdav_mirror');
    WebDavSync.mirrorOverride = mirror;
    WebDavSync.clientFactory = (c) => WebDavClient(
      url: dav.url.toString(),
      user: c.user,
      password: c.password,
    );
  });

  tearDown(() async {
    WebDavSync.clientFactory = null;
    WebDavSync.mirrorOverride = null;
    await dav.server.close(force: true);
    mirror.deleteSync(recursive: true);
  });

  test('parses a multistatus answer with any namespace prefix', () {
    const xml =
        '<D:multistatus xmlns:D="DAV:">'
        '<D:response><D:href>/f/</D:href><D:propstat><D:prop>'
        '<D:resourcetype><D:collection/></D:resourcetype></D:prop>'
        '</D:propstat></D:response>'
        '<D:response><D:href>/f/a%20b.json</D:href><D:propstat><D:prop>'
        '<D:getcontentlength>12</D:getcontentlength><D:resourcetype/>'
        '</D:prop></D:propstat></D:response></D:multistatus>';
    final list = WebDavClient.parseMultistatus(xml, Uri.parse('https://x/f/'));
    expect(list, hasLength(1));
    expect(list.single.name, 'a b.json');
    expect(list.single.size, 12);
    expect(list.single.isFolder, isFalse);
  });

  test('only https addresses can be turned on', () async {
    await WebDavSync.save(
      const WebDavConfig(enabled: true, url: 'http://insecure.example'),
    );
    expect(WebDavSync.isOn, isFalse);
    await WebDavSync.save(
      const WebDavConfig(enabled: true, url: 'https://cloud.example/dav'),
    );
    expect(WebDavSync.isOn, isTrue);
  });

  test('a wrong password is reported as a login problem', () async {
    dav.requiredAuth = 'Basic ${base64.encode(utf8.encode('me:right'))}';
    final error = await WebDavSync.test(
      const WebDavConfig(
        url: 'https://cloud.example',
        user: 'me',
        password: 'no',
      ),
    );
    expect(error, 'login');
    final ok = await WebDavSync.test(
      const WebDavConfig(
        url: 'https://cloud.example',
        user: 'me',
        password: 'right',
      ),
    );
    expect(ok, isNull);
  });

  test('uploads this device and brings in other devices', () async {
    await WebDavSync.save(
      const WebDavConfig(enabled: true, url: 'https://cloud.example/dav'),
    );
    await seedHabitsNow([testHabit(id: 'mine', name: 'Read')]);
    expect(await WebDavSync.push(), isTrue);
    final self = LocalStore.deviceId;
    expect(dav.files.keys.single, endsWith('_$self.json'));
    expect(WebDavSync.config.lastSync, isNotNull);

    // Another device's backup with a different habit.
    final theirs = jsonDecode(dav.files.values.single) as Map<String, dynamic>;
    final habits = (theirs['habits'] as List).cast<Map<String, dynamic>>();
    habits.single['id'] = 'theirs';
    habits.single['name'] = 'Run';
    theirs['device'] = 'other-device';
    theirs['exportedAt'] = DateTime.now()
        .add(const Duration(minutes: 1))
        .toIso8601String();
    final changes = theirs['changes'];
    if (changes is Map) {
      theirs['changes'] = {'theirs': DateTime.now().millisecondsSinceEpoch};
    }
    dav.files['streak_backup_2099-01-01_00-00-00_other-device.json'] =
        jsonEncode(theirs);

    await WebDavSync.fetch();
    final brought = await WebDavSync.merge();
    expect(brought, greaterThan(0));
    expect(LocalStore.readHabits().keys, containsAll(['mine', 'theirs']));
  });

  test('keeps only the last uploads of this device', () async {
    await WebDavSync.save(
      const WebDavConfig(enabled: true, url: 'https://cloud.example/dav'),
    );
    await seedHabitsNow([testHabit(id: 'mine', name: 'Read')]);
    final self = LocalStore.deviceId;
    for (var i = 1; i <= 4; i++) {
      dav.files['streak_backup_2000-01-0${i}_00-00-00_$self.json'] = '{}';
    }
    expect(await WebDavSync.push(), isTrue);
    expect(dav.files, hasLength(3));
  });
}

Future<void> seedHabitsNow(List<dynamic> habits) async {
  for (final h in habits) {
    await LocalStore.writeHabit(h);
  }
}
