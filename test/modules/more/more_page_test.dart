import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/user_models.dart';
import 'package:thingsboard_democloud_app/modules/more/more_page.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';
import '../../helpers/mock_dio_adapter.dart';

class _StubAuthController extends AuthController {
  _StubAuthController(this._initial);

  final AuthState _initial;
  int logoutCalls = 0;

  @override
  Future<AuthState> build() async => _initial;

  @override
  Future<void> logout() async {
    logoutCalls++;
    state = const AsyncData<AuthState>(AuthUnauthenticated());
  }
}

AuthAuthenticated _buildAuth({
  required Authority authority,
  required SessionMode mode,
}) {
  return AuthAuthenticated(
    session: TbAuthSession(
      accessToken: 'jwt',
      refreshToken: 'refresh',
      userId: 'u-1',
      email: 'ops@tb.io',
      authority: authority,
    ),
    user: TbUserProfile(
      id: 'u-1',
      email: 'ops@tb.io',
      authority: authority,
      firstName: 'Alex',
      lastName: 'Chen',
    ),
    mode: mode,
  );
}

void main() {
  Widget buildApp({
    required _StubAuthController authController,
    int unreadCount = 3,
    ThemeData? theme,
    double textScale = 1.0,
    bool disableAnimations = false,
    GoRouter? router,
  }) {
    return ProviderScope(
      overrides: [
        tbStorageProvider.overrideWithValue(FakeSecureStorage()),
        tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
        tbHttpClientAdapterProvider.overrideWithValue(MockDioAdapter()),
        wsChannelFactoryProvider.overrideWithValue(
          (_) => FakeWebSocketChannel(),
        ),
        authProvider.overrideWith(() => authController),
        unreadNotificationsCountProvider.overrideWith(
          (ref) => Stream<int>.value(unreadCount),
        ),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: router == null
            ? MaterialApp(
                theme: theme ?? tbLightTheme(),
                home: const MorePage(),
              )
            : MaterialApp.router(
                theme: theme ?? tbLightTheme(),
                routerConfig: router,
              ),
      ),
    );
  }

  group('MorePage', () {
    testWidgets(
      'Tenant Admin sees Tenant, Customers, Assets, Audit Logs, Notifications badge, and Demo badge',
      (tester) async {
        final auth = _StubAuthController(
          _buildAuth(authority: Authority.tenantAdmin, mode: SessionMode.demo),
        );
        await tester.pumpWidget(buildApp(authController: auth, unreadCount: 5));
        await tester.pumpAndSettle();

        expect(find.text('Alex Chen'), findsOneWidget);
        expect(find.text('DEMO'), findsOneWidget);
        expect(find.text('Tenant'), findsOneWidget);
        expect(find.text('Customers'), findsOneWidget);
        expect(find.text('Assets'), findsOneWidget);
        expect(find.text('Audit Logs'), findsOneWidget);
        expect(find.text('Notifications'), findsOneWidget);
        expect(find.text('5'), findsOneWidget);
        expect(find.text('Profile & Settings'), findsOneWidget);
        expect(find.byType(TbIcon), findsWidgets);

        await tester.scrollUntilVisible(
          find.byKey(const Key('more_logout_button')),
          200,
        );
        final logoutRect = tester.getRect(
          find.byKey(const Key('more_logout_button')),
        );
        expect(
          logoutRect.height,
          greaterThanOrEqualTo(DesignTokens.minTouchTarget),
        );
      },
    );

    testWidgets('groups render as TbSectionCard with TbListRow and navigate', (
      tester,
    ) async {
      final auth = _StubAuthController(
        _buildAuth(authority: Authority.tenantAdmin, mode: SessionMode.demo),
      );
      final visited = <String>[];
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const MorePage()),
          for (final path in [
            AppRoutes.tenant,
            AppRoutes.customers,
            AppRoutes.assets,
            AppRoutes.auditLogs,
            AppRoutes.notifications,
            AppRoutes.profile,
          ])
            GoRoute(
              path: path,
              builder: (_, _) {
                visited.add(path);
                return const Scaffold(body: Text('TARGET'));
              },
            ),
        ],
      );
      await tester.pumpWidget(
        buildApp(authController: auth, disableAnimations: true, router: router),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TbSectionCard), findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byType(TbSectionCard),
          matching: find.text('Entities'),
        ),
        findsOneWidget,
      );
      expect(find.text('Account'), findsOneWidget);
      expect(find.byType(TbListRow), findsNWidgets(6));

      const targets = {
        'Tenant': AppRoutes.tenant,
        'Customers': AppRoutes.customers,
        'Assets': AppRoutes.assets,
        'Audit Logs': AppRoutes.auditLogs,
        'Notifications': AppRoutes.notifications,
        'Profile & Settings': AppRoutes.profile,
      };
      for (final entry in targets.entries) {
        await tester.ensureVisible(find.text(entry.key));
        await tester.tap(find.text(entry.key));
        await tester.pumpAndSettle();
        expect(visited.last, entry.value, reason: entry.key);
        router.pop();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('header has gradient avatar and entity rows have tonal tiles', (
      tester,
    ) async {
      final auth = _StubAuthController(
        _buildAuth(authority: Authority.tenantAdmin, mode: SessionMode.demo),
      );
      await tester.pumpWidget(
        buildApp(authController: auth, disableAnimations: true),
      );
      await tester.pumpAndSettle();

      final avatar = tester.widget<Container>(
        find.byKey(const Key('more_avatar')),
      );
      expect(
        (avatar.decoration! as BoxDecoration).gradient,
        isA<LinearGradient>(),
      );
      expect(find.byKey(const Key('more_header_gradient')), findsOneWidget);
      // Tenant, Customers, Assets, Audit, Notifications, Profile.
      expect(find.byKey(const Key('more_row_tile')), findsNWidgets(6));
      final tile = tester.getSize(find.byKey(const Key('more_row_tile')).first);
      expect(tile, const Size(44, 44));
    });

    testWidgets('cards share one width and rows share one height', (
      tester,
    ) async {
      final auth = _StubAuthController(
        _buildAuth(authority: Authority.tenantAdmin, mode: SessionMode.demo),
      );
      await tester.pumpWidget(
        buildApp(authController: auth, disableAnimations: true),
      );
      await tester.pumpAndSettle();

      final cardWidths = {
        for (final e in find.byType(TbSectionCard).evaluate())
          tester.getSize(find.byWidget(e.widget)).width,
        tester.getSize(find.byKey(const Key('more_header_gradient'))).width,
      };
      // Header border is drawn outside the gradient box by 1dp per side.
      expect(cardWidths.length, lessThanOrEqualTo(2));
      expect(
        (cardWidths.reduce((a, b) => a > b ? a : b) -
            cardWidths.reduce((a, b) => a < b ? a : b)),
        lessThanOrEqualTo(2.0),
      );
      final heights = {
        for (final e in find.byType(TbListRow).evaluate())
          tester.getSize(find.byWidget(e.widget)).height,
      };
      expect(heights.length, 1);
    });

    testWidgets('SYS_ADMIN sees Tenants & profiles entry', (tester) async {
      final auth = _StubAuthController(
        _buildAuth(authority: Authority.sysAdmin, mode: SessionMode.live),
      );
      await tester.pumpWidget(buildApp(authController: auth, unreadCount: 0));
      await tester.pumpAndSettle();

      expect(find.text('Tenants'), findsOneWidget);
      expect(find.text('Tenants & profiles'), findsOneWidget);
    });

    testWidgets('CUSTOMER_USER hides Tenant and Customers entries', (
      tester,
    ) async {
      final auth = _StubAuthController(
        _buildAuth(authority: Authority.customerUser, mode: SessionMode.live),
      );
      await tester.pumpWidget(buildApp(authController: auth, unreadCount: 0));
      await tester.pumpAndSettle();

      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('Tenant'), findsNothing);
      expect(find.text('Tenants'), findsNothing);
      expect(find.text('Customers'), findsNothing);
      expect(find.text('Assets'), findsOneWidget);
      expect(find.text('Audit Logs'), findsOneWidget);
    });

    testWidgets('logout button opens confirmation dialog and invokes logout', (
      tester,
    ) async {
      final auth = _StubAuthController(
        _buildAuth(authority: Authority.tenantAdmin, mode: SessionMode.demo),
      );
      await tester.pumpWidget(
        buildApp(authController: auth, disableAnimations: true),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('more_logout_button')),
        200,
      );
      await tester.tap(find.byKey(const Key('more_logout_button')));
      await tester.pumpAndSettle();

      expect(find.text('Log out?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
      await tester.pumpAndSettle();

      expect(auth.logoutCalls, 1);
    });

    testWidgets('renders cleanly in Dark theme at 2.0x text scale', (
      tester,
    ) async {
      final auth = _StubAuthController(
        _buildAuth(authority: Authority.tenantAdmin, mode: SessionMode.demo),
      );
      await tester.pumpWidget(
        buildApp(
          authController: auth,
          theme: tbDarkTheme(),
          textScale: 2.0,
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('More'), findsOneWidget);
      expect(find.text('Tenant'), findsOneWidget);
      expect(find.text('Customers'), findsOneWidget);
    });
  });
}
