// Renders real-looking screenshots (with the app's fonts) for review.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> loadAppFonts() async {
  final manifest = json.decode(
    await rootBundle.loadString('FontManifest.json'),
  ) as List<dynamic>;
  for (final entry in manifest) {
    final family = entry['family'] as String;
    final loader = FontLoader(family);
    for (final font in entry['fonts'] as List<dynamic>) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
  const dir = '/opt/flutter-sdk/flutter/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final f in Directory(dir).listSync()) {
    if (f.path.contains('Roboto') && f.path.endsWith('.ttf')) {
      roboto.addFont(Future.value(
        ByteData.sublistView(File(f.path).readAsBytesSync()),
      ));
    }
  }
  await roboto.load();
}

Future<void> shoot(WidgetTester tester, String name) async {
  await expectLater(
    find.byWidgetPredicate((w) => w.runtimeType.toString() == 'MaterialApp'),
    matchesGoldenFile('out/$name.png'),
  );
}
