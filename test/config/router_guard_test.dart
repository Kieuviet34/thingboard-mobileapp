import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/core/auth/oauth/oauth_callback_page.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';
import 'package:thingsboard_democloud_app/main.dart';

import '../helpers/fake_app_preferences.dart';
import '../helpers/fake_secure_storage.dart';
import '../helpers/fake_ws_channel.dart';
import '../helpers/mock_dio_adapter.dart';

String _testJwt() {
  final exp =
      DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/
      1000;
  final h = base64Url.encode(utf8.encode('{"alg":"HS512"}'));
  final p = base64Url.encode(
    utf8.encode(
      '{"sub":"tenant@tb.io","userId":"u-1","scopes":["TENANT_ADMIN"],"exp":$exp}',
    ),
  );
  return '$h.$p.sig';
}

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
      '/api/noauth/userPasswordPolicy',
      (_) => MockDioAdapter.jsonResponse({'minimumLength': 6}),
    );
    adapter.on(
      'POST',
      '/api/noauth/oauth2Clients',
      (_) => MockDioAdapter.jsonResponse([]),
    );
    adapter.on(
      'GET',
      '/api/system/info',
      (_) => MockDioAdapter.jsonResponse({'version': '4.4.1PE'}),
    );
    adapter.on(
      'GET',
      '/api/auth/user',
      (_) => MockDioAdapter.jsonResponse({
        'id': {'entityType': 'USER', 'id': 'u-1'},
        'email': 'tenant@tb.io',
        'authority': 'TENANT_ADMIN',
        'firstName': 'Tenant',
        'lastName': 'Admin',
      }),
    );
  });

  List<Override> buildOverrides() => [
    tbStorageProvider.overrideWithValue(storage),
    tbAppPreferencesProvider.overrideWithValue(prefs),
    tbHttpClientAdapterProvider.overrideWithValue(adapter),
    wsChannelFactoryProvider.overrideWithValue((_) => FakeWebSocketChannel()),
  ];

  group('tbAuthRedirect pure redirect matrix', () {
    test(
      'redirects unauthenticated protected paths to /login with from param',
      () {
        const unauth = AsyncData<AuthState>(AuthUnauthenticated());

        expect(
          tbAuthRedirect(auth: unauth, uri: Uri.parse('/home')),
          AppRoutes.login,
        );
        expect(
          tbAuthRedirect(auth: unauth, uri: Uri.parse('/alarms')),
          '/login?from=%2Falarms',
        );
        expect(
          tbAuthRedirect(auth: unauth, uri: Uri.parse('/devices/deviceList')),
          '/login?from=%2Fdevices%2FdeviceList',
        );
        expect(tbAuthRedirect(auth: unauth, uri: Uri.parse('/login')), isNull);
        expect(
          tbAuthRedirect(
            auth: unauth,
            uri: Uri.parse('/login/resetPasswordRequest'),
          ),
          isNull,
        );
        expect(
          tbAuthRedirect(auth: unauth, uri: Uri.parse('/qrCodeScan')),
          isNull,
        );
      },
    );

    test(
      'routes PRE_VERIFICATION_TOKEN to /login/2fa and MFA_CONFIGURATION_TOKEN to /login/2fa-setup',
      () {
        const mfaVerify = AsyncData<AuthState>(
          AuthMfaVerificationRequired(
            preAuthToken: 'pre-token',
            providers: [TwoFaProviderInfo(type: 'TOTP', isDefault: true)],
          ),
        );
        const mfaConfig = AsyncData<AuthState>(
          AuthMfaConfigurationRequired(preAuthToken: 'cfg-token'),
        );

        expect(
          tbAuthRedirect(auth: mfaVerify, uri: Uri.parse('/login')),
          AppRoutes.twoFactor,
        );
        expect(
          tbAuthRedirect(auth: mfaVerify, uri: Uri.parse('/login/2fa')),
          isNull,
        );
        expect(
          tbAuthRedirect(auth: mfaConfig, uri: Uri.parse('/login')),
          AppRoutes.mfaSetup,
        );
        expect(
          tbAuthRedirect(auth: mfaConfig, uri: Uri.parse('/login/2fa-setup')),
          isNull,
        );
      },
    );

    test(
      'authenticated state redirects away from auth routes and validates safe from param',
      () {
        const authed = AsyncData<AuthState>(
          AuthAuthenticated(
            session: TbAuthSession(
              accessToken: 'jwt',
              refreshToken: 'ref',
              userId: 'u-1',
              email: 'tenant@tb.io',
              authority: Authority.tenantAdmin,
            ),
            user: TbUserProfile(
              id: 'u-1',
              email: 'tenant@tb.io',
              authority: Authority.tenantAdmin,
            ),
            mode: SessionMode.live,
          ),
        );

        expect(
          tbAuthRedirect(auth: authed, uri: Uri.parse('/login')),
          AppRoutes.home,
        );
        expect(
          tbAuthRedirect(
            auth: authed,
            uri: Uri.parse('/login?from=%2Fcustomers'),
          ),
          '/customers',
        );
        expect(
          tbAuthRedirect(
            auth: authed,
            uri: Uri.parse('/login?from=https://evil.example.com'),
          ),
          AppRoutes.home,
        );
        expect(
          tbAuthRedirect(auth: authed, uri: Uri.parse('/devices')),
          isNull,
        );
      },
    );

    test(
      'normalizes custom-scheme OAuth callback query onto /oauth2/callback only when pending',
      () {
        const unauth = AsyncData<AuthState>(AuthUnauthenticated());
        final callbackUri = Uri.parse(
          '/callback?accessToken=abc&refreshToken=def',
        );

        // Unsolicited callback without an in-app pending OAuth flow is rejected.
        expect(
          tbAuthRedirect(auth: unauth, uri: callbackUri),
          AppRoutes.login,
        );

        // Pending in-app OAuth flow is normalized onto /oauth2/callback.
        final redirected = tbAuthRedirect(
          auth: unauth,
          uri: callbackUri,
          hasPendingOAuth: true,
        );
        expect(redirected, '/oauth2/callback?accessToken=abc&refreshToken=def');
      },
    );

    test(
      'gates /home/dashboards and /dashboard/:id behind Admin authority + debug mode',
      () {
        const tenantAdmin = AsyncData<AuthState>(
          AuthAuthenticated(
            session: TbAuthSession(
              accessToken: 'jwt',
              refreshToken: 'ref',
              userId: 'u-1',
              email: 'tenant@tb.io',
              authority: Authority.tenantAdmin,
            ),
            user: TbUserProfile(
              id: 'u-1',
              email: 'tenant@tb.io',
              authority: Authority.tenantAdmin,
            ),
            mode: SessionMode.live,
          ),
        );
        const customerUser = AsyncData<AuthState>(
          AuthAuthenticated(
            session: TbAuthSession(
              accessToken: 'jwt',
              refreshToken: 'ref',
              userId: 'u-2',
              email: 'customer@tb.io',
              authority: Authority.customerUser,
            ),
            user: TbUserProfile(
              id: 'u-2',
              email: 'customer@tb.io',
              authority: Authority.customerUser,
            ),
            mode: SessionMode.live,
          ),
        );

        // Allowed ONLY when admin + isDebugMode == true
        expect(
          tbAuthRedirect(
            auth: tenantAdmin,
            uri: Uri.parse('/home/dashboards'),
            isDebugMode: true,
          ),
          isNull,
        );
        expect(
          tbAuthRedirect(
            auth: tenantAdmin,
            uri: Uri.parse('/dashboard/dash-1'),
            isDebugMode: true,
          ),
          isNull,
        );

        // Blocked for admin when debug mode is disabled
        expect(
          tbAuthRedirect(
            auth: tenantAdmin,
            uri: Uri.parse('/home/dashboards'),
            isDebugMode: false,
          ),
          AppRoutes.home,
        );
        expect(
          tbAuthRedirect(
            auth: tenantAdmin,
            uri: Uri.parse('/dashboard/dash-1'),
            isDebugMode: false,
          ),
          AppRoutes.home,
        );
        expect(
          tbAuthRedirect(
            auth: tenantAdmin,
            uri: Uri.parse('/login?from=%2Fdashboard%2Fdash-1'),
            isDebugMode: false,
          ),
          AppRoutes.home,
        );

        // Blocked for customer user even when debug mode is enabled
        expect(
          tbAuthRedirect(
            auth: customerUser,
            uri: Uri.parse('/home/dashboards'),
            isDebugMode: true,
          ),
          AppRoutes.home,
        );
        expect(
          tbAuthRedirect(
            auth: customerUser,
            uri: Uri.parse('/dashboard/dash-1'),
            isDebugMode: true,
          ),
          AppRoutes.home,
        );
      },
    );
  });

  group('GoRouter live widget redirect & shell integration', () {
    testWidgets(
      'boots to /login when unauthenticated and navigates to /home on Demo login',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: buildOverrides(),
            child: const ThingsboardDemoCloudApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Đăng nhập vào tài khoản'), findsOneWidget);
        expect(find.byKey(const Key('try-demo-mode-button')), findsOneWidget);

        await tester.tap(find.byKey(const Key('try-demo-mode-button')));
        await tester.pumpAndSettle();

        expect(find.text('DEMO'), findsOneWidget);
        expect(find.text('Trang chủ'), findsWidgets);
      },
    );

    testWidgets(
      'cold-start OAuth2 callback persists tokens and redirects to /home',
      (WidgetTester tester) async {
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

        final container = ProviderContainer(overrides: buildOverrides());

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const ThingsboardDemoCloudApp(),
          ),
        );
        await tester.pumpAndSettle();

        final router = container.read(routerProvider);
        final jwt = _testJwt();
        container.read(pendingOAuthFlowProvider.notifier).start();
        router.go('/oauth2/callback?accessToken=$jwt&refreshToken=oauth-ref');
        await tester.pumpAndSettle();

        expect(
          container.read(authProvider).valueOrNull,
          isA<AuthAuthenticated>(),
        );
        expect(router.routeInformationProvider.value.uri.path, AppRoutes.home);

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump();
      },
    );
  });
}
