import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/focus/state/focus_audio.dart';
import 'package:its_mai_life/features/settings/state/settings_controller.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('own tracks go up to the limit the sheet shows', (tester) async {
    await tester.runAsync(() async {
      final settings = SettingsController();
      for (var i = 0; i < FocusAudio.maxTracks + 2; i++) {
        await settings.addFocusTrack('track$i');
      }
      expect(settings.focusTracks.length, FocusAudio.maxTracks);
    });
  });
}
