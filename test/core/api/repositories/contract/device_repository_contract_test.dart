import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';

import '../../../../helpers/fake_secure_storage.dart';
import '../../../../helpers/mock_dio_adapter.dart';
import '../../../../helpers/openapi_contract.dart';

/// Contract test: every request `RestDeviceRepository` sends must exist in the
/// ThingsBoard 4.4.x OpenAPI, and every response shape must parse correctly.
void main() {
  late MockDioAdapter adapter;
  late RestDeviceRepository repo;
  final contract = OpenApiContract.load();

  // Shape: DeviceInfo (spec schema).
  const deviceJson = <String, dynamic>{
    'id': {'entityType': 'DEVICE', 'id': 'd-1'},
    'createdTime': 1700000000000,
    'tenantId': {'entityType': 'TENANT', 'id': 't-1'},
    'customerId': {'entityType': 'CUSTOMER', 'id': 'c-1'},
    'name': 'Thermostat 1',
    'type': 'Thermostat',
    'label': 'Lobby',
    'deviceProfileId': {'entityType': 'DEVICE_PROFILE', 'id': 'dp-1'},
    'version': 1,
    'ownerName': 'Acme',
    'groups': <dynamic>[],
    'active': true,
    'ownerId': {'entityType': 'CUSTOMER', 'id': 'c-1'},
    'additionalInfo': {'description': 'Ground floor'},
  };

  // Shape: DeviceProfileInfo (spec schema).
  const profileJson = <String, dynamic>{
    'id': {'entityType': 'DEVICE_PROFILE', 'id': 'dp-1'},
    'tenantId': {'entityType': 'TENANT', 'id': 't-1'},
    'name': 'Thermostat',
    'image': 'profile.png',
    'defaultDashboardId': {'entityType': 'DASHBOARD', 'id': 'db-1'},
    'type': 'DEFAULT',
    'transportType': 'MQTT',
  };

  // Shape: Device (claim response payload, spec schema `Device`).
  const claimedDeviceJson = <String, dynamic>{
    'id': {'entityType': 'DEVICE', 'id': 'd-9'},
    'createdTime': 1700000000005,
    'tenantId': {'entityType': 'TENANT', 'id': 't-1'},
    'customerId': {'entityType': 'CUSTOMER', 'id': 'c-1'},
    'name': 'SN-001',
    'type': 'Thermostat',
    'label': '',
    'deviceProfileId': {'entityType': 'DEVICE_PROFILE', 'id': 'dp-1'},
    'version': 1,
    'additionalInfo': {},
  };

  Map<String, dynamic> page(List<Map<String, dynamic>> items) => {
    'data': items,
    'totalPages': 1,
    'totalElements': items.length,
    'hasNext': false,
  };

  setUp(() {
    adapter = MockDioAdapter();
    repo = RestDeviceRepository(
      client: TbApiClient(
        baseUrl: 'https://thingsboard.democloud.xyz/',
        storage: FakeSecureStorage(),
        httpClientAdapter: adapter,
      ),
    );
  });

  test(
    'getDevices (all filters) sends spec-valid query and parses page',
    () async {
      adapter.on(
        'GET',
        '/api/deviceInfos/all',
        (_) => MockDioAdapter.jsonResponse(page([deviceJson])),
      );

      final result = await repo.getDevices(
        const PageQuery(
          page: 2,
          pageSize: 10,
          textSearch: 'therm',
          sortProperty: 'name',
          sortOrder: SortOrder.asc,
        ),
        const TbDeviceQuery(
          deviceProfileId: 'dp-1',
          active: true,
          textSearch: 'therm',
        ),
      );

      contract.expectAllConform(adapter);
      expect(adapter.capturedRequests.single.queryParameters, {
        'page': 2,
        'pageSize': 10,
        'textSearch': 'therm',
        'sortProperty': 'name',
        'sortOrder': 'ASC',
        'includeCustomers': true,
        'deviceProfileId': 'dp-1',
        'active': true,
      });
      final device = result.data.single;
      expect(device.id, 'd-1');
      expect(device.name, 'Thermostat 1');
      expect(device.type, 'Thermostat');
      expect(device.label, 'Lobby');
      expect(device.deviceProfileId, 'dp-1');
      expect(device.customerId, 'c-1');
      expect(device.ownerName, 'Acme');
      expect(device.active, isTrue);
      expect(device.createdTime, 1700000000000);
      expect(result.totalElements, 1);
      expect(result.hasNext, isFalse);
      expect(
        contract.coveredOperations(adapter.capturedRequests),
        contains('GET /api/deviceInfos/all'),
      );
    },
  );

  test(
    'getDevices drops blank/empty filters and still sends active=false',
    () async {
      adapter.on(
        'GET',
        '/api/deviceInfos/all',
        (_) => MockDioAdapter.jsonResponse(page([])),
      );

      await repo.getDevices(
        const PageQuery(),
        const TbDeviceQuery(
          deviceProfileId: '',
          active: false,
          textSearch: '  ',
        ),
      );

      contract.expectAllConform(adapter);
      expect(adapter.capturedRequests.single.queryParameters, {
        'page': 0,
        'pageSize': 20,
        'sortProperty': 'createdTime',
        'sortOrder': 'DESC',
        'includeCustomers': true,
        'active': false,
      });
    },
  );

  test(
    'getDevices falls back to /api/tenant/deviceInfos only on HTTP 404',
    () async {
      adapter
        ..enqueue(
          'GET',
          '/api/deviceInfos/all',
          (_) => MockDioAdapter.jsonResponse({'status': 404}, statusCode: 404),
        )
        ..on(
          'GET',
          '/api/tenant/deviceInfos',
          (_) => MockDioAdapter.jsonResponse(page([deviceJson])),
        );

      final result = await repo.getDevices(
        const PageQuery(),
        const TbDeviceQuery(),
      );

      contract.expectAllConform(adapter);
      expect(adapter.capturedRequests.map((r) => r.path).toList(), [
        '/api/deviceInfos/all',
        '/api/tenant/deviceInfos',
      ]);
      expect(result.data.single.id, 'd-1');
      expect(
        contract.coveredOperations(adapter.capturedRequests),
        contains('GET /api/deviceInfos/all'),
      );
    },
  );

  test('getDevices rethrows HTTP 403 without the tenant fallback', () async {
    adapter.on(
      'GET',
      '/api/deviceInfos/all',
      (_) => MockDioAdapter.jsonResponse({'status': 403}, statusCode: 403),
    );

    await expectLater(
      repo.getDevices(const PageQuery(), const TbDeviceQuery()),
      throwsA(
        isA<TbFailure>().having(
          (f) => f.type,
          'type',
          TbFailureType.permissionDenied,
        ),
      ),
    );

    contract.expectAllConform(adapter);
    expect(
      adapter.capturedRequests.map((r) => r.path),
      isNot(contains('/api/tenant/deviceInfos')),
    );
  });

  // Rows of POST /api/entitiesQuery/find: one device per profile name, with
  // the `active` server attribute as the app requests it.
  Map<String, dynamic> findRow(String type, {required bool active}) => {
    'entityId': {'entityType': 'DEVICE', 'id': 'd-$type-$active'},
    'latest': {
      'ENTITY_FIELD': {
        'type': {'ts': 1, 'value': type},
      },
      'SERVER_ATTRIBUTE': {
        'active': {'ts': 1, 'value': '$active'},
      },
    },
  };

  test(
    'getDeviceProfiles sends spec query, parses profile and active/inactive counts',
    () async {
      adapter
        ..on(
          'GET',
          '/api/deviceProfileInfos',
          (_) => MockDioAdapter.jsonResponse(page([profileJson])),
        )
        ..on(
          'POST',
          '/api/entitiesQuery/find',
          (_) => MockDioAdapter.jsonResponse(
            page([
              findRow('Thermostat', active: true),
              findRow('Thermostat', active: true),
              findRow('Thermostat', active: true),
              findRow('Thermostat', active: false),
              findRow('Other', active: true),
            ]),
          ),
        );

      final result = await repo.getDeviceProfiles(
        const PageQuery(textSearch: 'Thermo'),
      );

      // /api/entitiesQuery/find is a reviewed deviation (known_deviations.json).
      contract.expectAllConform(adapter);
      expect(adapter.capturedRequests.first.path, '/api/deviceProfileInfos');
      expect(adapter.capturedRequests.first.queryParameters, {
        'page': 0,
        'pageSize': 20,
        'textSearch': 'Thermo',
        'sortProperty': 'createdTime',
        'sortOrder': 'DESC',
      });

      final profile = result.data.single;
      expect(profile.id, 'dp-1');
      expect(profile.name, 'Thermostat');
      expect(profile.image, 'profile.png');
      expect(profile.defaultDashboardId, 'db-1');
      expect(profile.transportType, 'MQTT');
      expect(profile.activeCount, 3);
      expect(profile.inactiveCount, 1);

      final find = adapter.capturedRequests.where(
        (r) => r.path == '/api/entitiesQuery/find',
      );
      expect((find.single.data as Map)['entityFilter'], {
        'type': 'entityType',
        'entityType': 'DEVICE',
      });
      expect(
        contract.coveredOperations(adapter.capturedRequests),
        contains('GET /api/deviceProfileInfos'),
      );
    },
  );

  test(
    'getDeviceProfiles keeps the profiles with zero counts when entitiesQuery/find is 404',
    () async {
      adapter
        ..on(
          'POST',
          '/api/entitiesQuery/find',
          (_) => MockDioAdapter.jsonResponse({'status': 404}, statusCode: 404),
        )
        ..on(
          'GET',
          '/api/deviceProfileInfos',
          (_) => MockDioAdapter.jsonResponse(page([profileJson])),
        );

      final result = await repo.getDeviceProfiles(const PageQuery());

      contract.expectAllConform(adapter);
      final profile = result.data.single;
      expect(profile.name, 'Thermostat');
      expect(profile.activeCount, 0);
      expect(profile.inactiveCount, 0);
      expect(
        adapter.capturedRequests.map((r) => r.path),
        isNot(contains('/api/deviceInfos/all')),
      );
    },
  );

  test('getDeviceInfo uses /api/device/info/{deviceId}', () async {
    adapter.on(
      'GET',
      '/api/device/info/d-1',
      (_) => MockDioAdapter.jsonResponse(deviceJson),
    );

    final device = await repo.getDeviceInfo('d-1');

    contract.expectAllConform(adapter);
    expect(device.id, 'd-1');
    expect(device.name, 'Thermostat 1');
    expect(device.active, isTrue);
    expect(device.deviceProfileId, 'dp-1');
    expect(device.customerId, 'c-1');
    expect(
      contract.coveredOperations(adapter.capturedRequests),
      contains('GET /api/device/info/{deviceId}'),
    );
  });

  test(
    'getDeviceCredentials uses /api/device/{deviceId}/credentials',
    () async {
      adapter.on(
        'GET',
        '/api/device/d-1/credentials',
        (_) => MockDioAdapter.jsonResponse({
          'id': {'id': 'cr-1'},
          'createdTime': 1700000000010,
          'deviceId': {'entityType': 'DEVICE', 'id': 'd-1'},
          'credentialsType': 'ACCESS_TOKEN',
          'credentialsId': 'cid-1',
          'credentialsValue': 'tok-1',
          'version': 1,
        }),
      );

      final credentials = await repo.getDeviceCredentials('d-1');

      contract.expectAllConform(adapter);
      expect(credentials.id, 'cr-1');
      expect(credentials.deviceId, 'd-1');
      expect(credentials.credentialsType, 'ACCESS_TOKEN');
      expect(credentials.credentialsId, 'cid-1');
      expect(credentials.credentialsValue, 'tok-1');
      expect(
        contract.coveredOperations(adapter.capturedRequests),
        contains('GET /api/device/{deviceId}/credentials'),
      );
    },
  );

  test('claimDevice sends secretKey in body and parses result', () async {
    adapter.on(
      'POST',
      '/api/customer/device/SN-001/claim',
      (_) => MockDioAdapter.jsonResponse({
        'response': 'SUCCESS',
        'device': claimedDeviceJson,
      }),
    );

    final result = await repo.claimDevice('SN-001', secretKey: 'SECRET');

    contract.expectAllConform(adapter);
    expect(adapter.capturedRequests.single.data, {'secretKey': 'SECRET'});
    expect(result.response, 'SUCCESS');
    expect(result.device?.id, 'd-9');
    expect(result.device?.name, 'SN-001');
    expect(
      contract.coveredOperations(adapter.capturedRequests),
      contains('POST /api/customer/device/{deviceName}/claim'),
    );
  });

  test('claimDevice without secret sends an empty body', () async {
    adapter.on(
      'POST',
      '/api/customer/device/SN-001/claim',
      (_) => MockDioAdapter.jsonResponse({'response': 'CLAIMED'}),
    );

    final result = await repo.claimDevice('SN-001');

    contract.expectAllConform(adapter);
    expect(adapter.capturedRequests.single.data, isEmpty);
    expect(result.response, 'CLAIMED');
    expect(result.device, isNull);
  });

  test(
    'claimDevice URL-encodes a user-typed name with reserved characters',
    () async {
      // `/`, `#`, `?` and spaces must not change which route is called.
      const name = 'Boiler #1/A b?';
      const encoded = 'Boiler%20%231%2FA%20b%3F';
      adapter.on(
        'POST',
        '/api/customer/device/$encoded/claim',
        (_) => MockDioAdapter.jsonResponse({'response': 'SUCCESS'}),
      );

      final result = await repo.claimDevice(name);

      expect(result.response, 'SUCCESS');
      expect(
        adapter.capturedRequests.single.path,
        '/api/customer/device/$encoded/claim',
      );
      contract.expectAllConform(adapter);
    },
  );

  test(
    'getDevices falls back to client-side accent-insensitive filter when textSearch returns empty page 0',
    () async {
      adapter
        ..enqueue(
          'GET',
          '/api/deviceInfos/all',
          (_) => MockDioAdapter.jsonResponse(page([])),
        )
        ..on(
          'GET',
          '/api/deviceInfos/all',
          (_) => MockDioAdapter.jsonResponse(
            page([
              {
                ...deviceJson,
                'id': {'entityType': 'DEVICE', 'id': 'd-vn'},
                'name': 'Cảm biến Cầu Giấy',
                'label': 'Hà Nội',
              },
              {
                ...deviceJson,
                'id': {'entityType': 'DEVICE', 'id': 'd-other'},
                'name': 'Other Node',
                'label': 'Đà Nẵng',
              },
            ]),
          ),
        );

      final result = await repo.getDevices(
        const PageQuery(textSearch: 'cau giay ha noi'),
        const TbDeviceQuery(textSearch: 'cau giay ha noi'),
      );

      contract.expectAllConform(adapter);
      expect(result.data.map((d) => d.id).toList(), ['d-vn']);
      expect(adapter.capturedRequests.length, 2);
      expect(
        adapter.capturedRequests.first.queryParameters['textSearch'],
        'cau giay ha noi',
      );
      expect(
        adapter.capturedRequests.last.queryParameters.containsKey('textSearch'),
        isFalse,
      );
    },
  );
}
