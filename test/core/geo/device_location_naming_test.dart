import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/geo/device_location_naming.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/core/models/user_models.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/utils/ui/qr_code_scanner/qr_code_scanner_page.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_sensor_location_sheet.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';
import '../../helpers/mock_dio_adapter.dart';

String _testJwt() {
  final header = base64Url
      .encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'))
      .replaceAll('=', '');
  final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode({
            'sub': 'tech@xsmartbin.vn',
            'userId': 'u-tech',
            'tenantId': 't-1',
            'scopes': ['TENANT_ADMIN'],
            'exp': exp,
          }),
        ),
      )
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

final class _FakeLocationService implements DeviceLocationService {
  _FakeLocationService(this.fix);
  final DeviceLocationFix fix;

  @override
  Future<DeviceLocationFix> fetchCurrentLocation() async => fix;
}

final class _RecordingSensorMapController extends SensorMapController {
  _RecordingSensorMapController(this.initialNodes, {this.errorOnSave});
  final List<SensorMapNode> initialNodes;
  final Object? errorOnSave;

  final List<Map<String, dynamic>> savedCalls = <Map<String, dynamic>>[];

  @override
  Future<SensorMapSnapshot> build() async =>
      SensorMapSnapshot(nodes: initialNodes);

  @override
  Future<void> refresh() async {}

  @override
  Future<void> saveSensorCoordinates({
    required String deviceId,
    required double latitude,
    required double longitude,
    String? address,
    String? province,
    String? ward,
    String? renameTo,
  }) async {
    savedCalls.add(<String, dynamic>{
      'deviceId': deviceId,
      'latitude': latitude,
      'longitude': longitude,
      'address': address,
      'province': province,
      'ward': ward,
      'renameTo': renameTo,
    });
    if (errorOnSave != null) throw errorOnSave!;
  }
}

void main() {
  group('Device location naming rules', () {
    test('abbreviateVietnamAdminName strips prefixes and takes initials', () {
      expect(abbreviateVietnamAdminName('Hà Nội', isProvince: true), 'HN');
      expect(abbreviateVietnamAdminName('TP. Hà Nội', isProvince: true), 'HN');
      expect(
        abbreviateVietnamAdminName('Thành phố Hồ Chí Minh', isProvince: true),
        'HCM',
      );
      expect(abbreviateVietnamAdminName('TP. Đà Nẵng', isProvince: true), 'DN');
      expect(
        abbreviateVietnamAdminName('Phường Cửa Nam', isProvince: false),
        'CN',
      );
      expect(abbreviateVietnamAdminName('Cua Nam', isProvince: false), 'CN');
      expect(
        abbreviateVietnamAdminName('Xã Đông Anh', isProvince: false),
        'DA',
      );
      expect(abbreviateVietnamAdminName('Phường 12', isProvince: false), '12');
    });

    test(
      'abbreviateVietnamAdminName strips trailing English admin suffixes',
      () {
        expect(
          abbreviateVietnamAdminName('Cua Nam Ward', isProvince: false),
          'CN',
        );
        expect(
          abbreviateVietnamAdminName('Ho Chi Minh City', isProvince: true),
          'HCM',
        );
        expect(
          abbreviateVietnamAdminName('Ha Noi Province', isProvince: true),
          'HN',
        );
        expect(
          abbreviateVietnamAdminName('Dong Anh Commune', isProvince: false),
          'DA',
        );
        expect(
          abbreviateVietnamAdminName('Sa Pa Town', isProvince: false),
          'SP',
        );
      },
    );

    test(
      'generateLocationDeviceName increments per province-ward and preserves existing counter in same ward',
      () {
        expect(
          generateLocationDeviceName(
            provinceName: 'TP. Hà Nội',
            wardName: 'Phường Cửa Nam',
            existingDeviceNames: const ['DN-HC-001', 'FLD-9310A0EF99EEE02E'],
          ),
          'HN-CN-001',
        );

        expect(
          generateLocationDeviceName(
            provinceName: 'Hà Nội',
            wardName: 'Cửa Nam',
            existingDeviceNames: const ['HN-CN-001', 'HN-CN-002', 'HN-HK-005'],
          ),
          'HN-CN-003',
        );

        // Nudging coordinates inside the same ward keeps the device's counter.
        expect(
          generateLocationDeviceName(
            provinceName: 'Hà Nội',
            wardName: 'Phường Cửa Nam',
            existingDeviceNames: const ['HN-CN-001', 'HN-CN-002'],
            currentDeviceName: 'HN-CN-002',
          ),
          'HN-CN-002',
        );

        // Moving to a different province/ward allocates a fresh counter there.
        expect(
          generateLocationDeviceName(
            provinceName: 'Đà Nẵng',
            wardName: 'Phường Hải Châu',
            existingDeviceNames: const ['HN-CN-001', 'HN-CN-002'],
            currentDeviceName: 'HN-CN-002',
          ),
          'DN-HC-001',
        );
      },
    );
  });

  group('parseDeviceImportQr', () {
    test('parses SmartFlood 16-char hex sticker tokens from QR photo', () {
      final parsed = parseDeviceImportQr('9310A0EF99EEE02E');
      expect(parsed, isA<QrImportByToken>());
      final importAction = parsed! as QrImportByToken;
      expect(importAction.accessToken, '9310A0EF99EEE02E');
      expect(importAction.suggestedName, 'FLD-9310A0EF99EEE02E');

      final lower = parseDeviceImportQr('452f18c03d79146f')! as QrImportByToken;
      expect(lower.accessToken, '452F18C03D79146F');
    });

    test('parses JSON import, legacy claim, and rejects QR login secrets', () {
      final jsonImport = parseDeviceImportQr(
        '{"accessToken":"29243942C921D067","name":"FLD-2612-01-0024-8"}',
      );
      expect(jsonImport, isA<QrImportByToken>());
      expect(
        (jsonImport! as QrImportByToken).suggestedName,
        'FLD-2612-01-0024-8',
      );

      final claim = parseDeviceImportQr('claim:SN-001:secret-key');
      expect(claim, isA<QrClaimDevice>());
      expect((claim! as QrClaimDevice).deviceName, 'SN-001');

      expect(parseDeviceImportQr('demo-qr-login-secret'), isNull);
    });
  });

  group('TbSensorLocationSheet GPS + auto-rename', () {
    testWidgets(
      'fetches phone GPS, auto-picks HN-CN-002, and saves coordinates + new name',
      (WidgetTester tester) async {
        final hanoi = findVietnamAdminUnit('Hà Nội')!;
        final existingNode = SensorMapNode(
          device: const TbDeviceInfo(
            id: 'dev-existing',
            name: 'HN-CN-001',
            type: 'SmartFlood',
          ),
          snapshot: const SimplifiedTelemetrySnapshot(),
          geoPoint: const SensorGeoPoint(
            latitude: 21.0285,
            longitude: 105.8412,
          ),
          status: SensorNodeStatus.active,
          provinceUnit: hanoi,
        );
        final recordingController = _RecordingSensorMapController([
          existingNode,
        ]);

        final container = ProviderContainer(
          overrides: [
            sensorMapControllerProvider.overrideWith(() => recordingController),
            deviceLocationServiceProvider.overrideWithValue(
              _FakeLocationService(
                DeviceLocationFix(
                  latitude: 21.027764,
                  longitude: 105.841171,
                  province: hanoi,
                  provinceName: 'TP. Hà Nội',
                  wardName: 'Phường Cửa Nam',
                  address: 'Phường Cửa Nam, Hoàn Kiếm, Hà Nội',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: tbLightTheme(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () => showTbSensorLocationSheet(
                      context,
                      deviceId: 'dev-new',
                      deviceName: 'FLD-9310A0EF99EEE02E',
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('sensor-use-current-location-btn')),
        );
        await tester.pumpAndSettle();

        final nameField = tester.widget<TextField>(
          find.byKey(const Key('sensor-auto-name-input')),
        );
        expect(nameField.controller?.text, 'HN-CN-002');

        await tester.ensureVisible(
          find.byKey(const Key('sensor-location-save-btn')),
        );
        await tester.tap(find.byKey(const Key('sensor-location-save-btn')));
        await tester.pumpAndSettle();

        expect(recordingController.savedCalls, hasLength(1));
        final saved = recordingController.savedCalls.single;
        expect(saved['deviceId'], 'dev-new');
        expect(saved['province'], 'TP. Hà Nội');
        expect(saved['ward'], 'Phường Cửa Nam');
        expect(saved['renameTo'], 'HN-CN-002');
      },
    );

    testWidgets(
      'clears auto-generated name when ward field is cleared while auto-rename is enabled',
      (WidgetTester tester) async {
        final hanoi = findVietnamAdminUnit('Hà Nội')!;
        final recordingController = _RecordingSensorMapController(const []);

        final container = ProviderContainer(
          overrides: [
            sensorMapControllerProvider.overrideWith(() => recordingController),
            deviceLocationServiceProvider.overrideWithValue(
              _FakeLocationService(
                DeviceLocationFix(
                  latitude: 21.027764,
                  longitude: 105.841171,
                  province: hanoi,
                  provinceName: 'TP. Hà Nội',
                  wardName: 'Cua Nam Ward',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: tbLightTheme(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () => showTbSensorLocationSheet(
                      context,
                      deviceId: 'dev-new',
                      deviceName: 'FLD-9310A0EF99EEE02E',
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('sensor-use-current-location-btn')),
        );
        await tester.pumpAndSettle();

        final nameField = tester.widget<TextField>(
          find.byKey(const Key('sensor-auto-name-input')),
        );
        expect(nameField.controller?.text, 'HN-CN-001');

        await tester.enterText(find.byKey(const Key('sensor-ward-input')), '');
        await tester.pumpAndSettle();

        expect(nameField.controller?.text, isEmpty);
      },
    );

    testWidgets('surfaces TbFailure message when rename fails during save', (
      WidgetTester tester,
    ) async {
      final hanoi = findVietnamAdminUnit('Hà Nội')!;
      const failureMessage = 'Device with such name already exists';
      final failingController = _RecordingSensorMapController(
        const [],
        errorOnSave: const TbFailure(
          type: TbFailureType.conflict,
          message: failureMessage,
          statusCode: 400,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          sensorMapControllerProvider.overrideWith(() => failingController),
          deviceLocationServiceProvider.overrideWithValue(
            _FakeLocationService(
              DeviceLocationFix(
                latitude: 21.027764,
                longitude: 105.841171,
                province: hanoi,
                provinceName: 'TP. Hà Nội',
                wardName: 'Phường Cửa Nam',
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: tbLightTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showTbSensorLocationSheet(
                    context,
                    deviceId: 'dev-new',
                    deviceName: 'FLD-9310A0EF99EEE02E',
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('sensor-use-current-location-btn')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('sensor-location-save-btn')),
      );
      await tester.tap(find.byKey(const Key('sensor-location-save-btn')));
      await tester.pumpAndSettle();

      expect(find.text(failureMessage), findsOneWidget);
    });

    test(
      'saveSensorCoordinates invalidates entityAttributesProvider and rethrows TbFailure when rename fails',
      () async {
        const entityId = EntityId(entityType: EntityType.device, id: 'dev-1');
        const renameFailure = TbFailure(
          type: TbFailureType.conflict,
          message: 'Device with such name already exists',
          statusCode: 400,
        );
        final telemetryRepo = _FakeTelemetryRepo();
        final deviceRepo = _FailingRenameDeviceRepo(renameFailure);

        final container = ProviderContainer(
          overrides: [
            serverConfigProvider.overrideWith(_StaticDemoServerConfig.new),
            deviceRepositoryProvider.overrideWithValue(deviceRepo),
            telemetryRepositoryProvider.overrideWithValue(telemetryRepo),
          ],
        );
        addTearDown(container.dispose);

        final attrKey = (id: entityId, scope: TbAttributeScope.serverScope);
        final attrSub = container.listen(
          entityAttributesProvider(attrKey),
          (_, __) {},
        );
        addTearDown(attrSub.close);
        final mapSub = container.listen(
          sensorMapControllerProvider,
          (_, __) {},
        );
        addTearDown(mapSub.close);

        final beforeAttrs = await container.read(
          entityAttributesProvider(attrKey).future,
        );
        expect(beforeAttrs, isEmpty);
        await container.read(sensorMapControllerProvider.future);

        await expectLater(
          container
              .read(sensorMapControllerProvider.notifier)
              .saveSensorCoordinates(
                deviceId: 'dev-1',
                latitude: 21.0285,
                longitude: 105.8412,
                renameTo: 'HN-CN-001',
              ),
          throwsA(renameFailure),
        );

        // entityAttributesProvider was invalidated in finally so reading reflects saved coords.
        final afterAttrs = await container.read(
          entityAttributesProvider(attrKey).future,
        );
        expect(
          afterAttrs.firstWhere((a) => a.key == 'latitude').value,
          21.0285,
        );
        expect(telemetryRepo.savedPayloads, hasLength(1));
      },
    );
  });

  group('QrCodeScannerPage hardware device import', () {
    testWidgets(
      'imports device by 16-char hex access token and offers Set Location & Auto-Rename',
      (WidgetTester tester) async {
        final adapter = MockDioAdapter();
        final storage = FakeSecureStorage();
        await storage.write(TbStorageKeys.accessToken, _testJwt());
        await storage.write(TbStorageKeys.refreshToken, 'ref-1');

        adapter.on(
          'GET',
          '/api/system/info',
          (_) => MockDioAdapter.jsonResponse({'version': '4.4.1PE'}),
        );
        adapter.on(
          'GET',
          '/api/auth/user',
          (_) => MockDioAdapter.jsonResponse({
            'id': {'entityType': 'USER', 'id': 'u-tech'},
            'email': 'tech@xsmartbin.vn',
            'authority': 'TENANT_ADMIN',
            'firstName': 'Field',
            'lastName': 'Tech',
          }),
        );
        adapter.on(
          'GET',
          '/api/deviceProfileInfos',
          (_) => MockDioAdapter.jsonResponse({
            'data': [
              {
                'id': {'entityType': 'DEVICE_PROFILE', 'id': 'dp-sf'},
                'name': 'SmartFlood',
              },
            ],
            'totalPages': 1,
            'totalElements': 1,
            'hasNext': false,
          }),
        );
        String? capturedToken;
        adapter.on('POST', '/api/device', (req) {
          capturedToken = req.queryParameters['accessToken']?.toString();
          return MockDioAdapter.jsonResponse({
            'id': {'entityType': 'DEVICE', 'id': 'dev-imported-9310'},
            'name': 'FLD-9310A0EF99EEE02E',
            'type': 'SmartFlood',
          });
        });

        final recordingMap = _RecordingSensorMapController(const []);
        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(storage),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(adapter),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
            serverConfigProvider.overrideWith(() => _StaticLiveServerConfig()),
            authProvider.overrideWith(() => _StaticAuthenticatedAuth()),
            sensorMapControllerProvider.overrideWith(() => recordingMap),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: MaterialApp(
                theme: tbLightTheme(),
                home: const QrCodeScannerPage(enableCamera: false),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final state = tester.state(find.byType(QrCodeScannerPage)) as dynamic;
        final scanFuture = state.handleScannedPayload('9310A0EF99EEE02E');
        await tester.pumpAndSettle();
        await scanFuture;
        await tester.pumpAndSettle();

        expect(capturedToken, '9310A0EF99EEE02E');
        expect(
          find.byKey(const Key('qr-imported-device-card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('qr-set-location-button')), findsOneWidget);
        expect(find.text('FLD-9310A0EF99EEE02E'), findsOneWidget);
      },
    );

    testWidgets(
      'scanning an already-existing device preserves its name and never calls POST /api/device',
      (WidgetTester tester) async {
        final adapter = MockDioAdapter();
        final storage = FakeSecureStorage();
        await storage.write(TbStorageKeys.accessToken, _testJwt());
        await storage.write(TbStorageKeys.refreshToken, 'ref-1');

        adapter.on(
          'GET',
          '/api/system/info',
          (_) => MockDioAdapter.jsonResponse({'version': '4.4.1PE'}),
        );
        adapter.on(
          'GET',
          '/api/auth/user',
          (_) => MockDioAdapter.jsonResponse({
            'id': {'entityType': 'USER', 'id': 'u-tech'},
            'email': 'tech@xsmartbin.vn',
            'authority': 'TENANT_ADMIN',
          }),
        );
        adapter.on(
          'GET',
          '/api/deviceInfos/all',
          (_) => MockDioAdapter.jsonResponse({
            'data': [
              {
                'id': {'entityType': 'DEVICE', 'id': 'dev-existing-1'},
                'name': 'HN-CN-001',
                'type': 'SmartFlood',
              },
            ],
            'totalPages': 1,
            'totalElements': 1,
            'hasNext': false,
          }),
        );
        adapter.on(
          'GET',
          '/api/device/dev-existing-1/credentials',
          (_) => MockDioAdapter.jsonResponse({
            'id': {'entityType': 'DEVICE_CREDENTIALS', 'id': 'cred-1'},
            'deviceId': {'entityType': 'DEVICE', 'id': 'dev-existing-1'},
            'credentialsType': 'ACCESS_TOKEN',
            'credentialsId': '9310A0EF99EEE02E',
          }),
        );

        var postCalled = false;
        adapter.on('POST', '/api/device', (_) {
          postCalled = true;
          return MockDioAdapter.jsonResponse({}, statusCode: 500);
        });

        final recordingMap = _RecordingSensorMapController(const []);
        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(storage),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(adapter),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
            serverConfigProvider.overrideWith(() => _StaticLiveServerConfig()),
            authProvider.overrideWith(() => _StaticAuthenticatedAuth()),
            sensorMapControllerProvider.overrideWith(() => recordingMap),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: MaterialApp(
                theme: tbLightTheme(),
                home: const QrCodeScannerPage(enableCamera: false),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final state = tester.state(find.byType(QrCodeScannerPage)) as dynamic;
        final scanFuture = state.handleScannedPayload('9310A0EF99EEE02E');
        await tester.pumpAndSettle();
        await scanFuture;
        await tester.pumpAndSettle();

        expect(postCalled, isFalse);
        expect(find.text('HN-CN-001'), findsOneWidget);
        expect(find.textContaining('already exists'), findsOneWidget);
      },
    );

    testWidgets(
      'surfaces 400 duplicate-token error from POST /api/device cleanly without crashing',
      (WidgetTester tester) async {
        final adapter = MockDioAdapter();
        final storage = FakeSecureStorage();
        await storage.write(TbStorageKeys.accessToken, _testJwt());
        await storage.write(TbStorageKeys.refreshToken, 'ref-1');

        adapter.on(
          'GET',
          '/api/system/info',
          (_) => MockDioAdapter.jsonResponse({'version': '4.4.1PE'}),
        );
        adapter.on(
          'GET',
          '/api/auth/user',
          (_) => MockDioAdapter.jsonResponse({
            'id': {'entityType': 'USER', 'id': 'u-tech'},
            'email': 'tech@xsmartbin.vn',
            'authority': 'TENANT_ADMIN',
            'firstName': 'Field',
            'lastName': 'Tech',
          }),
        );
        adapter.on(
          'GET',
          '/api/deviceProfileInfos',
          (_) => MockDioAdapter.jsonResponse({
            'data': [
              {
                'id': {'entityType': 'DEVICE_PROFILE', 'id': 'dp-sf'},
                'name': 'SmartFlood',
              },
            ],
            'totalPages': 1,
            'totalElements': 1,
            'hasNext': false,
          }),
        );
        const duplicateMsg =
            'Device credentials with such token already exists';
        adapter.on(
          'POST',
          '/api/device',
          (_) => MockDioAdapter.jsonResponse({
            'status': 400,
            'errorCode': 31,
            'message': duplicateMsg,
          }, statusCode: 400),
        );

        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(storage),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(adapter),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
            serverConfigProvider.overrideWith(() => _StaticLiveServerConfig()),
            authProvider.overrideWith(() => _StaticAuthenticatedAuth()),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: MaterialApp(
                theme: tbLightTheme(),
                home: const QrCodeScannerPage(enableCamera: false),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final state = tester.state(find.byType(QrCodeScannerPage)) as dynamic;
        final scanFuture = state.handleScannedPayload('9310A0EF99EEE02E');
        await tester.pumpAndSettle();
        await scanFuture;
        await tester.pumpAndSettle();

        expect(find.text(duplicateMsg), findsOneWidget);
        expect(find.byKey(const Key('qr-imported-device-card')), findsNothing);
      },
    );
  });
}

final class _StaticLiveServerConfig extends ServerConfigController {
  @override
  ServerConfigState build() => const ServerConfigState(
    baseUrl: 'https://demo.thingsboard.io',
    mode: SessionMode.live,
  );
}

final class _StaticAuthenticatedAuth extends AuthController {
  @override
  Future<AuthState> build() async => AuthAuthenticated(
    session: TbAuthSession(
      accessToken: _testJwt(),
      refreshToken: 'ref-1',
      email: 'tech@xsmartbin.vn',
      authority: Authority.tenantAdmin,
      userId: 'u-tech',
      tenantId: 't-1',
    ),
    user: const TbUserProfile(
      id: 'u-tech',
      email: 'tech@xsmartbin.vn',
      authority: Authority.tenantAdmin,
      firstName: 'Field',
      lastName: 'Tech',
    ),
    mode: SessionMode.live,
  );
}

final class _StaticDemoServerConfig extends ServerConfigController {
  @override
  ServerConfigState build() => const ServerConfigState(
    baseUrl: 'https://demo.thingsboard.io',
    mode: SessionMode.demo,
  );
}

final class _FakeTelemetryRepo extends Fake implements TelemetryRepository {
  final List<Map<String, dynamic>> savedPayloads = <Map<String, dynamic>>[];

  @override
  Future<List<TbAttributeEntry>> getAttributes(
    EntityId entityId,
    TbAttributeScope scope,
  ) async {
    if (scope != TbAttributeScope.serverScope || savedPayloads.isEmpty) {
      return const <TbAttributeEntry>[];
    }
    final latest = savedPayloads.last;
    return <TbAttributeEntry>[
      for (final entry in latest.entries)
        TbAttributeEntry(
          key: entry.key,
          value: entry.value,
          lastUpdateTs: 1,
          scope: scope,
        ),
    ];
  }

  @override
  Future<void> saveAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    Map<String, dynamic> attributes,
  ) async {
    savedPayloads.add(attributes);
  }

  @override
  Future<Map<String, TbTsPoint>> getLatestTimeseries(
    EntityId entityId, {
    List<String>? keys,
  }) async => const <String, TbTsPoint>{};
}

final class _FailingRenameDeviceRepo extends Fake implements DeviceRepository {
  _FailingRenameDeviceRepo(this.failure);
  final TbFailure failure;

  @override
  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  }) async => const PageData<TbDeviceInfo>(
    data: <TbDeviceInfo>[
      TbDeviceInfo(id: 'dev-1', name: 'FLD-001', type: 'SmartFlood'),
    ],
    totalPages: 1,
    totalElements: 1,
    hasNext: false,
  );

  @override
  Future<TbDeviceInfo> updateDeviceDetails(
    String deviceId, {
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
    String? firmwareId,
    bool updateFirmware = false,
  }) async {
    throw failure;
  }
}
