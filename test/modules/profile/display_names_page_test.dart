import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/modules/profile/display_names_page.dart';

import '../../helpers/fake_app_preferences.dart';

void main() {
  Widget app(FakeAppPreferences prefs) => ProviderScope(
    overrides: [tbAppPreferencesProvider.overrideWithValue(prefs)],
    child: MaterialApp(theme: tbLightTheme(), home: const DisplayNamesPage()),
  );

  testWidgets('lists each saved name with its raw key beneath', (tester) async {
    final prefs = FakeAppPreferences()
      ..keyLabels = {'fw_state': 'Firmware state'};
    await tester.pumpWidget(app(prefs));
    await tester.pumpAndSettle();

    expect(find.text('Firmware state'), findsOneWidget);
    expect(find.text('fw_state'), findsOneWidget);
  });

  testWidgets('shows an empty state when no names are saved', (tester) async {
    await tester.pumpWidget(app(FakeAppPreferences()));
    await tester.pumpAndSettle();

    expect(find.text('No display names yet'), findsOneWidget);
  });
}
