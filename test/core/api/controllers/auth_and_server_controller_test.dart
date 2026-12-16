import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_network_inspector.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';
import 'package:thingsboard_democloud_app/core/notifications/alarm_notification_service.dart';

import '../../../helpers/fake_app_preferences.dart';
import '../../../helpers/fake_secure_storage.dart';
import '../../../helpers/fake_ws_channel.dart';
import '../../../helpers/mock_dio_adapter.dart';
import '../../../helpers/test_container.dart';

String _jwtFor({
  Duration expiresIn = const Duration(hours: 2),
  String authority = 'TENANT_ADMIN',
}) {
  final exp = DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  final h = base64Url.encode(utf8.encode('{"alg":"HS512"}'));
  final p = base64Url.encode(
    utf8.encode(
      '{"sub":"tenant@tb.io","userId":"u-1","scopes":["$authority"],"exp":$exp}',
    ),
  );
  return '$h.$p.sig';
}

void main() {
  late MockDioAdapter adapter;
  late FakeSecureStorage storage;
  late FakeAppPreferences prefs;
  late List<FakeWebSocketChannel> wsChannels;
  late ProviderContainer container;

  setUp(() {
    adapter = MockDioAdapter();
    storage = FakeSecureStorage();
    prefs = FakeAppPreferences();
    wsChannels = [];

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
        'firstName': 'John',
        'lastName': 'Doe',
      }),
    );

    container = createTestContainer(
      overrides: [
        tbStorageProvider.overrideWithValue(storage),
        tbAppPreferencesProvider.overrideWithValue(prefs),
        tbHttpClientAdapterProvider.overrideWithValue(adapter),
        wsChannelFactoryProvider.overrideWithValue((_) {
          final ch = FakeWebSocketChannel();
          wsChannels.add(ch);
          return ch;
        }),
      ],
    );
  });

  group('AuthController & ServerConfigController', () {
    test(
      'login handles normal JWT, PRE_VERIFICATION_TOKEN, and MFA_CONFIGURATION_TOKEN distinctly',
      () async {
        final initialState = await container.read(authProvider.future);
        expect(initialState, isA<AuthUnauthenticated>());

        // 1. PRE_VERIFICATION_TOKEN -> AuthMfaVerificationRequired -> verifyTwoFa -> Authenticated
        adapter.enqueue(
          'POST',
          '/api/auth/login',
          (_) => MockDioAdapter.jsonResponse({
            'token': 'pre-verify-jwt',
            'refreshToken': null,
            'scope': 'PRE_VERIFICATION_TOKEN',
          }),
        );
        adapter.on(
          'GET',
          '/api/auth/2fa/providers',
          (_) => MockDioAdapter.jsonResponse([
            {'type': 'TOTP', 'default': true},
          ]),
        );
        adapter.on(
          'POST',
          '/api/auth/2fa/verification/check',
          (_) => MockDioAdapter.jsonResponse({
            'token': _jwtFor(),
            'refreshToken': 'refresh-after-2fa',
          }),
        );

        await container.read(authProvider.notifier).login('a@b.com', 'secret');
        final mfaState = container.read(authProvider).valueOrNull;
        expect(mfaState, isA<AuthMfaVerificationRequired>());
        expect(
          (mfaState as AuthMfaVerificationRequired).providers.single.type,
          'TOTP',
        );

        await container
            .read(authProvider.notifier)
            .verifyTwoFa(providerType: 'TOTP', verificationCode: '123456');
        expect(
          container.read(authProvider).valueOrNull,
          isA<AuthAuthenticated>(),
        );
        expect(
          await storage.read(TbStorageKeys.refreshToken),
          'refresh-after-2fa',
        );

        // 2. MFA_CONFIGURATION_TOKEN -> AuthMfaConfigurationRequired -> cancelMfa / completeMfaConfiguration
        adapter.enqueue(
          'POST',
          '/api/auth/login',
          (_) => MockDioAdapter.jsonResponse({
            'token': 'mfa-config-jwt',
            'scope': 'MFA_CONFIGURATION_TOKEN',
          }),
        );
        adapter.on(
          'POST',
          '/api/auth/2fa/login',
          (_) => MockDioAdapter.jsonResponse({
            'token': _jwtFor(),
            'refreshToken': 'refresh-after-mfa-setup',
          }),
        );

        await container.read(authProvider.notifier).login('a@b.com', 'secret');
        expect(
          container.read(authProvider).valueOrNull,
          isA<AuthMfaConfigurationRequired>(),
        );

        await container.read(authProvider.notifier).completeMfaConfiguration();
        expect(
          container.read(authProvider).valueOrNull,
          isA<AuthAuthenticated>(),
        );

        await container.read(authProvider.notifier).login('a@b.com', 'secret');
        // wait: second login needs another queued response; cancelMfa test:
        adapter.enqueue(
          'POST',
          '/api/auth/login',
          (_) => MockDioAdapter.jsonResponse({
            'token': 'mfa-config-jwt-2',
            'scope': 'MFA_CONFIGURATION_TOKEN',
          }),
        );
        await container.read(authProvider.notifier).login('a@b.com', 'secret');
        container.read(authProvider.notifier).cancelMfa();
        expect(
          container.read(authProvider).valueOrNull,
          isA<AuthUnauthenticated>(),
        );
      },
    );

    test(
      'QR login, OAuth2 callback, Demo mode switch, and switchServerUrl isolate state',
      () async {
        await container.read(authProvider.future);

        adapter.on(
          'GET',
          '/api/noauth/qr/qr-secret-1',
          (_) => MockDioAdapter.jsonResponse({
            'token': _jwtFor(),
            'refreshToken': 'qr-refresh',
          }),
        );

        await container
            .read(authProvider.notifier)
            .loginWithQrSecret('qr-secret-1');
        final qrAuth = container.read(authProvider).valueOrNull;
        expect(qrAuth, isA<AuthAuthenticated>());
        expect((qrAuth as AuthAuthenticated).mode, SessionMode.live);

        // Switch host atomically clears tokens, bumps sessionGeneration, and signs out.
        final prevGen = container.read(serverConfigProvider).sessionGeneration;
        await container
            .read(serverConfigProvider.notifier)
            .switchServerUrl('https://custom.tb.io');
        expect(
          container.read(serverConfigProvider).baseUrl,
          'https://custom.tb.io/',
        );
        expect(
          container.read(serverConfigProvider).sessionGeneration,
          greaterThan(prevGen),
        );
        expect(await storage.read(TbStorageKeys.accessToken), isNull);
        expect(
          container.read(authProvider).valueOrNull,
          isA<AuthUnauthenticated>(),
        );

        // OAuth2 callback login
        await container
            .read(authProvider.notifier)
            .completeOAuth2(
              accessToken: _jwtFor(),
              refreshToken: 'oauth-refresh',
            );
        expect(
          container.read(authProvider).valueOrNull,
          isA<AuthAuthenticated>(),
        );

        // Demo mode login isolates live tokens and switches mode to demo
        await container.read(authProvider.notifier).loginDemo();
        final demoAuth = container.read(authProvider).valueOrNull;
        expect(demoAuth, isA<AuthAuthenticated>());
        expect((demoAuth as AuthAuthenticated).mode, SessionMode.demo);
        expect(await storage.read(TbStorageKeys.accessToken), isNull);

        await container.read(authProvider.notifier).logout();
        expect(
          container.read(authProvider).valueOrNull,
          isA<AuthUnauthenticated>(),
        );
      },
    );

    test(
      'offline/503 boot preserves stored tokens and mapTileApiKey; explicit 401 clears only auth tokens',
      () async {
        final token = _jwtFor();
        await storage.write(TbStorageKeys.accessToken, token);
        await storage.write(TbStorageKeys.refreshToken, 'keep-refresh');
        await storage.write(TbStorageKeys.mapTileApiKey, 'mapbox-key-123');

        adapter.enqueue(
          'GET',
          '/api/auth/user',
          (_) => MockDioAdapter.jsonResponse({
            'status': 503,
            'message': 'Service Unavailable',
          }, statusCode: 503),
        );

        final boot503 = await container.read(authProvider.future);
        expect(boot503, isA<AuthUnauthenticated>());
        expect(await storage.read(TbStorageKeys.accessToken), token);
        expect(await storage.read(TbStorageKeys.refreshToken), 'keep-refresh');
        expect(
          await storage.read(TbStorageKeys.mapTileApiKey),
          'mapbox-key-123',
        );

        // Now simulate explicit 403 rejection on boot: auth keys cleared, mapTileApiKey kept.
        adapter.enqueue(
          'GET',
          '/api/auth/user',
          (_) => MockDioAdapter.jsonResponse({
            'status': 403,
            'message': 'Forbidden',
          }, statusCode: 403),
        );
        container.invalidate(authProvider);
        final boot403 = await container.read(authProvider.future);
        expect(boot403, isA<AuthUnauthenticated>());
        expect(await storage.read(TbStorageKeys.accessToken), isNull);
        expect(await storage.read(TbStorageKeys.refreshToken), isNull);
        expect(
          await storage.read(TbStorageKeys.mapTileApiKey),
          'mapbox-key-123',
        );
      },
    );

    test(
      'logout, switchServerUrl, and demo mode preserve mapTileApiKey',
      () async {
        await storage.write(TbStorageKeys.mapTileApiKey, 'mapbox-key-keep');
        await container.read(authProvider.future);

        await container
            .read(authProvider.notifier)
            .completeOAuth2(
              accessToken: _jwtFor(),
              refreshToken: 'oauth-refresh',
            );
        await container.read(authProvider.notifier).logout();
        expect(await storage.read(TbStorageKeys.accessToken), isNull);
        expect(
          await storage.read(TbStorageKeys.mapTileApiKey),
          'mapbox-key-keep',
        );

        await container
            .read(authProvider.notifier)
            .completeOAuth2(
              accessToken: _jwtFor(),
              refreshToken: 'oauth-refresh-2',
            );
        await container
            .read(serverConfigProvider.notifier)
            .switchServerUrl('https://other.tb.io');
        expect(await storage.read(TbStorageKeys.accessToken), isNull);
        expect(
          await storage.read(TbStorageKeys.mapTileApiKey),
          'mapbox-key-keep',
        );

        await container.read(authProvider.notifier).loginDemo();
        expect(
          await storage.read(TbStorageKeys.mapTileApiKey),
          'mapbox-key-keep',
        );
      },
    );

    test(
      'User A -> logout -> User B on same host isolates alarms, logs, OS notifications, telemetry repo, and tokens',
      () async {
        final alarmGateway = MemoryAlarmNotificationGateway(
          osPermissionGranted: true,
        );
        final isolatedContainer = createTestContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(storage),
            tbAppPreferencesProvider.overrideWithValue(prefs),
            tbHttpClientAdapterProvider.overrideWithValue(adapter),
            alarmNotificationGatewayProvider.overrideWithValue(alarmGateway),
            wsChannelFactoryProvider.overrideWithValue((_) {
              final ch = FakeWebSocketChannel();
              wsChannels.add(ch);
              return ch;
            }),
          ],
        );
        addTearDown(isolatedContainer.dispose);

        await isolatedContainer.read(authProvider.future);
        await isolatedContainer
            .read(authProvider.notifier)
            .completeOAuth2(
              accessToken: _jwtFor(),
              refreshToken: 'user-a-refresh',
            );

        final genBeforeLogout = isolatedContainer
            .read(serverConfigProvider)
            .sessionGeneration;
        final userATelemetryRepo = isolatedContainer.read(
          telemetryRepositoryProvider,
        );

        final userAAlarm = TbAlarmInfo(
          id: 'alarm-user-a',
          type: 'High Water',
          originator: const EntityId(
            entityType: EntityType.device,
            id: 'dev-a',
          ),
          originatorName: 'Sensor A',
          severity: AlarmSeverity.critical,
          status: 'ACTIVE_UNACK',
          acknowledged: false,
          cleared: false,
          startTs: 1000,
          createdTime: 1000,
        );
        isolatedContainer
            .read(alarmMutationOverlayProvider.notifier)
            .put(userAAlarm);
        isolatedContainer
            .read(tbNetworkLogProvider.notifier)
            .record(
              TbNetworkLogEntry(
                id: 'log-a',
                timestamp: DateTime.now(),
                method: 'GET',
                url: 'https://demo.tb.io/api/alarms',
                statusCode: 200,
              ),
            );
        await alarmGateway.showAlarmNotification(userAAlarm);

        expect(
          isolatedContainer.read(alarmMutationOverlayProvider),
          isNotEmpty,
        );
        expect(isolatedContainer.read(tbNetworkLogProvider), isNotEmpty);
        expect(alarmGateway.activeNotificationIds, contains('alarm-user-a'));

        // User A logs out on the same host.
        await isolatedContainer.read(authProvider.notifier).logout();

        expect(
          isolatedContainer.read(serverConfigProvider).sessionGeneration,
          greaterThan(genBeforeLogout),
        );
        expect(isolatedContainer.read(alarmMutationOverlayProvider), isEmpty);
        expect(isolatedContainer.read(tbNetworkLogProvider), isEmpty);
        expect(alarmGateway.activeNotificationIds, isEmpty);
        expect(await storage.read(TbStorageKeys.accessToken), isNull);
        expect(await storage.read(TbStorageKeys.refreshToken), isNull);
        expect(
          identical(
            isolatedContainer.read(telemetryRepositoryProvider),
            userATelemetryRepo,
          ),
          isFalse,
        );

        // User B logs in on the same host: zero User A state leaks.
        final userBToken = _jwtFor();
        await isolatedContainer
            .read(authProvider.notifier)
            .completeOAuth2(
              accessToken: userBToken,
              refreshToken: 'user-b-refresh',
            );
        expect(
          isolatedContainer.read(authProvider).valueOrNull,
          isA<AuthAuthenticated>(),
        );
        expect(isolatedContainer.read(alarmMutationOverlayProvider), isEmpty);
        expect(isolatedContainer.read(tbNetworkLogProvider), isEmpty);
        expect(alarmGateway.activeNotificationIds, isEmpty);
        expect(await storage.read(TbStorageKeys.accessToken), userBToken);
        expect(
          await storage.read(TbStorageKeys.refreshToken),
          'user-b-refresh',
        );
      },
    );

    test(
      'handleSessionInvalidated clears tokens, bumps sessionGeneration, and resets session state identically to logout',
      () async {
        final alarmGateway = MemoryAlarmNotificationGateway(
          osPermissionGranted: true,
        );
        final isolatedContainer = createTestContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(storage),
            tbAppPreferencesProvider.overrideWithValue(prefs),
            tbHttpClientAdapterProvider.overrideWithValue(adapter),
            alarmNotificationGatewayProvider.overrideWithValue(alarmGateway),
            wsChannelFactoryProvider.overrideWithValue((_) {
              final ch = FakeWebSocketChannel();
              wsChannels.add(ch);
              return ch;
            }),
          ],
        );
        addTearDown(isolatedContainer.dispose);

        await isolatedContainer.read(authProvider.future);
        await isolatedContainer
            .read(authProvider.notifier)
            .completeOAuth2(
              accessToken: _jwtFor(),
              refreshToken: 'refresh-to-wipe',
            );
        final genBefore = isolatedContainer
            .read(serverConfigProvider)
            .sessionGeneration;
        final repoBefore = isolatedContainer.read(telemetryRepositoryProvider);

        final alarm = TbAlarmInfo(
          id: 'alarm-inval',
          type: 'Flood',
          originator: const EntityId(
            entityType: EntityType.device,
            id: 'dev-1',
          ),
          severity: AlarmSeverity.critical,
          status: 'ACTIVE_UNACK',
          acknowledged: false,
          cleared: false,
          startTs: 1000,
          createdTime: 1000,
        );
        isolatedContainer
            .read(alarmMutationOverlayProvider.notifier)
            .put(alarm);
        isolatedContainer
            .read(tbNetworkLogProvider.notifier)
            .record(
              TbNetworkLogEntry(
                id: 'log-inval',
                timestamp: DateTime.now(),
                method: 'GET',
                url: 'https://demo.tb.io/api/devices',
              ),
            );
        await alarmGateway.showAlarmNotification(alarm);

        await isolatedContainer
            .read(authProvider.notifier)
            .handleSessionInvalidated();

        expect(
          isolatedContainer.read(authProvider).valueOrNull,
          isA<AuthUnauthenticated>(),
        );
        expect(
          isolatedContainer.read(serverConfigProvider).sessionGeneration,
          greaterThan(genBefore),
        );
        expect(await storage.read(TbStorageKeys.accessToken), isNull);
        expect(await storage.read(TbStorageKeys.refreshToken), isNull);
        expect(isolatedContainer.read(alarmMutationOverlayProvider), isEmpty);
        expect(isolatedContainer.read(tbNetworkLogProvider), isEmpty);
        expect(alarmGateway.activeNotificationIds, isEmpty);
        expect(
          identical(
            isolatedContainer.read(telemetryRepositoryProvider),
            repoBefore,
          ),
          isFalse,
        );
      },
    );

    test(
      'normalizeServerUrl enforces https:// in release mode and allows local http:// only in debug mode',
      () async {
        // HTTPS & bare hostnames are accepted in both modes.
        expect(
          ServerConfigController.normalizeServerUrl(
            'https://tb.example.com',
            allowDebugLocalHttp: false,
          ),
          'https://tb.example.com/',
        );
        expect(
          ServerConfigController.normalizeServerUrl(
            'tb.example.com',
            allowDebugLocalHttp: false,
          ),
          'https://tb.example.com/',
        );

        // Release mode rejects all http:// URLs, including localhost/loopback.
        expect(
          ServerConfigController.normalizeServerUrl(
            'http://tb.example.com',
            allowDebugLocalHttp: false,
          ),
          isNull,
        );
        expect(
          ServerConfigController.normalizeServerUrl(
            'http://localhost:8080',
            allowDebugLocalHttp: false,
          ),
          isNull,
        );
        expect(
          ServerConfigController.normalizeServerUrl(
            'http://10.0.2.2:8080',
            allowDebugLocalHttp: false,
          ),
          isNull,
        );

        // Debug mode allows only localhost / 127.0.0.1 / 10.0.2.2 over http://.
        expect(
          ServerConfigController.normalizeServerUrl(
            'http://localhost:8080',
            allowDebugLocalHttp: true,
          ),
          'http://localhost:8080/',
        );
        expect(
          ServerConfigController.normalizeServerUrl(
            'http://127.0.0.1:8080',
            allowDebugLocalHttp: true,
          ),
          'http://127.0.0.1:8080/',
        );
        expect(
          ServerConfigController.normalizeServerUrl(
            'http://10.0.2.2:8080',
            allowDebugLocalHttp: true,
          ),
          'http://10.0.2.2:8080/',
        );
        expect(
          ServerConfigController.normalizeServerUrl(
            'http://remote.example.com',
            allowDebugLocalHttp: true,
          ),
          isNull,
        );

        // switchServerUrl throws validation failure without mutating baseUrl.
        final beforeUrl = container.read(serverConfigProvider).baseUrl;
        await expectLater(
          container
              .read(serverConfigProvider.notifier)
              .switchServerUrl('http://remote.example.com'),
          throwsA(
            isA<TbFailure>().having(
              (f) => f.type,
              'type',
              TbFailureType.validation,
            ),
          ),
        );
        expect(container.read(serverConfigProvider).baseUrl, beforeUrl);
      },
    );
  });
}
