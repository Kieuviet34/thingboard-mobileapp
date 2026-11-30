import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/modules/profile/key_label_dialog.dart';

import '../../helpers/fake_app_preferences.dart';

void main() {
  testWidgets('a failed save keeps the dialog open and says so', (
    tester,
  ) async {
    final prefs = FakeAppPreferences()..failKeyLabelWrites = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [tbAppPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: tbLightTheme(),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () => showKeyLabelDialog(context, ref, 'fw_state'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('key-label-field')),
      'Firmware',
    );
    await tester.tap(find.byKey(const Key('key-label-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('key-label-field')), findsOneWidget);
    expect(find.text('Could not save the name. Try again.'), findsOneWidget);
  });

  testWidgets('Save stores a name and Reset returns the raw key', (
    tester,
  ) async {
    final prefs = FakeAppPreferences();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [tbAppPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: tbLightTheme(),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () => showKeyLabelDialog(context, ref, 'fw_state'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('key-label-field')),
      'Firmware state',
    );
    await tester.tap(find.byKey(const Key('key-label-save')));
    await tester.pumpAndSettle();
    expect(prefs.keyLabels, {'fw_state': 'Firmware state'});

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('key-label-reset')));
    await tester.pumpAndSettle();
    expect(prefs.keyLabels, isEmpty);
  });
}
