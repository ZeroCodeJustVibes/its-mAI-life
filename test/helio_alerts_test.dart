import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/wearables/pages/helio_alerts_page.dart';
import 'package:its_mai_life/features/wearables/pages/helio_firmware_page.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test("the strap's workout takes Zepp's sport ids", () {
    expect(helioSportOf(Sport.running), 1);
    expect(helioSportOf(Sport.cycling), 4);
    expect(helioSportOf(Sport.strength), 52);
    expect(helioSportOf(Sport.yoga), 24);
  });

  testWidgets('alerts page shows the native settings and writes changes', (tester) async {
    final calls = <MethodCall>[];
    var settings = <String, Object?>{
      'stay': false,
      'notify': true,
      'calls': true,
      'quiet': false,
      'quietCalls': true,
      'healthAlerts': true,
      'wearReminder': false,
      'quietFrom': 1320,
      'quietTo': 420,
      'callLength': 0,
      'pattern': 'two',
      'callStyle': 'steady',
      'muted': <String>[],
      'apps': [
        {'package': 'org.chat', 'label': 'Chat'},
      ],
      'access': true,
      'worn': true,
    };
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('itsmai/helio'), (call) async {
      calls.add(call);
      if (call.method == 'setLink') {
        final m = Map<String, Object?>.from(call.arguments as Map);
        m.removeWhere((k, _) => k == 'texts' || k == 'address' || k == 'key');
        settings = {...settings, ...m};
      }
      return settings;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('itsmai/helio'), null),
    );
    await pumpScreen(tester, const HelioAlertsPage());
    await tester.pumpAndSettle();
    // The notification texts go over first, in the app's language.
    final texts = (calls.first.arguments as Map)['texts'] as Map;
    expect(texts['alert_1'], 'Your heart rate is high: {v} bpm');
    expect(find.text('Buzz for notifications'), findsOneWidget);
    expect(find.textContaining('On the wrist'), findsOneWidget);
    await tester.tap(find.text('3 short'));
    await tester.pumpAndSettle();
    expect(settings['pattern'], 'three');
    await tester.scrollUntilVisible(find.text('10 s'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Pulsed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pulsed'));
    await tester.pumpAndSettle();
    expect(settings['callStyle'], 'pulsed');
    await tester.tap(find.text('10 s'));
    await tester.pumpAndSettle();
    expect(settings['callLength'], 10);
  });

  testWidgets('firmware page shows an update and its progress', (tester) async {
    var fw = <String, Object?>{
      'status': 'idle',
      'check': {
        'upToDate': false,
        'forced': false,
        'changeLog': 'Better sleep tracking',
        'parts': [
          {'part': 'firmware', 'version': '3.26.0.1', 'bytes': 1000},
        ],
      },
    };
    var installs = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('itsmai/helio'), (call) async {
      if (call.method == 'firmwareInstall') {
        installs++;
        fw = {'status': 'installing', 'part': 'firmware', 'progress': 0.4};
      }
      return fw;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('itsmai/helio'), null),
    );
    await pumpScreen(tester, const HelioFirmwarePage(installed: '3.25.0.3'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Installed: 3.25.0.3'), findsOneWidget);
    expect(find.text('Firmware 3.26.0.1'), findsOneWidget);
    expect(find.text('Better sleep tracking'), findsOneWidget);
    await tester.tap(find.text('Install'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(installs, 1);
    expect(find.text('Installing Firmware…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });
}
