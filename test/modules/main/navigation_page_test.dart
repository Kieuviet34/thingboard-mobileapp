import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/main.dart';
import 'package:thingsboard_democloud_app/modules/main/navigation_page.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';
import '../../helpers/mock_dio_adapter.dart';

void main() {
  late MockDioAdapter adapter;
  late FakeSecureStorage storage;
  late FakeAppPreferences prefs;

  setUp(() {
    adapter = MockDioAdapter();
    storage = FakeSecureStorage();
    prefs = FakeAppPreferences();

    adapter.on(
      'GET',
      '/api/v2/alarms',
      (_) => MockDioAdapter.jsonResponse({
        'data': <Object>[],
        'totalPages': 0,
        'totalElements': 0,
        'hasNext': false,
      }),
    );
    adapter.on(
      'GET',
      '/api/notifications/unread/count',
      (_) => MockDioAdapter.jsonResponse({'totalUnreadCount': 0}),
    );
    adapter.on(
      'GET',
      '/api/noauth/userPasswordPolicy',
      (_) => MockDioAdapter.jsonResponse({'minimumLength': 6}),
    );
    adapter.on(
      'POST',
      '/api/noauth/oauth2Clients',
      (_) => MockDioAdapter.jsonResponse([]),
    );
  });

  List<Override> buildOverrides() => [
    tbStorageProvider.overrideWithValue(storage),
    tbAppPreferencesProvider.overrideWithValue(prefs),
    tbHttpClientAdapterProvider.overrideWithValue(adapter),
    wsChannelFactoryProvider.overrideWithValue((_) => FakeWebSocketChannel()),
  ];

  group('NavigationPage adaptive M3 shell', () {
    testWidgets(
      'renders bottom NavigationBar on compact (<600dp) and NavigationRail on medium (>=600dp)',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: buildOverrides(),
            child: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844)),
              child: MaterialApp(
                theme: tbLightTheme(),
                home: const NavigationPage(child: Text('Body content')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.byType(TbIcon), findsWidgets);
        expect(NavigationPage.destinations, hasLength(5));

        await tester.pumpWidget(
          ProviderScope(
            overrides: buildOverrides(),
            child: MediaQuery(
              data: const MediaQueryData(size: Size(720, 1024)),
              child: MaterialApp(
                theme: tbDarkTheme(),
                home: const NavigationPage(child: Text('Tablet body')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.text('Tablet body'), findsOneWidget);
      },
    );

    testWidgets(
      'StatefulShellRoute switches Home, Alarms, Devices, OTA, and More tabs, keeps More selected on /tenant, and returns to Home on back',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(overrides: buildOverrides());

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const ThingsboardDemoCloudApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('try-demo-mode-button')));
        await tester.pumpAndSettle();

        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(Badge), findsWidgets);

        // Labels are hidden under the glass bar; destinations stay reachable by tooltip.
        final initialBar = tester.widget<NavigationBar>(
          find.byType(NavigationBar),
        );
        expect(
          initialBar.labelBehavior,
          NavigationDestinationLabelBehavior.alwaysHide,
        );
        expect(find.byTooltip('Home'), findsOneWidget);
        expect(find.byTooltip('OTA'), findsOneWidget);

        await tester.tap(find.byTooltip('Alarms'));
        await tester.pumpAndSettle();
        expect(find.text('Alarms'), findsWidgets);

        await tester.tap(find.byTooltip('Devices'));
        await tester.pumpAndSettle();
        expect(find.text('Devices'), findsWidgets);

        await tester.tap(find.byTooltip('OTA'));
        await tester.pumpAndSettle();
        expect(find.text('OTA Packages'), findsOneWidget);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          3,
        );

        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        expect(find.text('More'), findsWidgets);

        // Navigating to /tenant from More keeps tab 4 (More) highlighted.
        await tester.tap(find.text('Tenant'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          4,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();

        // System back from non-home tab returns to tab 0 (Home).
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(NavigationBar), findsOneWidget);
        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(navBar.selectedIndex, 0);

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump();
      },
    );
  });
}
