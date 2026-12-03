import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/app/theme/app_theme.dart';
import 'package:its_mai_life/features/settings/pages/settings_page.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('neon keeps the classic settings and names the style', (
    tester,
  ) async {
    await pumpScreen(tester, const SettingsPage(), settings: {'appStyle': 3});

    expect(find.byType(ClassicSettingsPage), findsOneWidget);
    expect(find.text('Neon'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('About you'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('About you'), findsOneWidget);
  });

  test('neon cards glow with the accent and sit on near-black', () {
    const accent = Color(0xFF7C5CFF);
    final theme = AppTheme.dark(accent, 3, null);
    final shape = theme.cardTheme.shape! as RoundedRectangleBorder;

    expect(shape.side.color.a, greaterThan(0.3));
    expect(theme.cardTheme.elevation, greaterThan(0));
    expect(theme.colorScheme.surface.computeLuminance(), lessThan(0.01));
    expect(theme.colorScheme.secondary, AppTheme.neonGreen);
  });
}
