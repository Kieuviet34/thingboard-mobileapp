import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/notification_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/asset_models.dart';
import 'package:thingsboard_democloud_app/core/models/audit_log_models.dart';
import 'package:thingsboard_democloud_app/core/models/customer_models.dart';
import 'package:thingsboard_democloud_app/core/models/dashboard_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/notification_models.dart';
import 'package:thingsboard_democloud_app/core/models/ota_models.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/core/models/tenant_models.dart';
import 'package:thingsboard_democloud_app/core/models/user_models.dart';

import '../../helpers/fake_secure_storage.dart';
import '../../helpers/mock_dio_adapter.dart';

void main() {
  const emptyEntityId = <String, dynamic>{'entityType': 'DEVICE', 'id': ''};

  group('Core models handle empty EntityId maps without TypeError', () {
    test(
      'EntityId.extractId / maybeExtractId handles String, Map, and invalid values',
      () {
        expect(EntityId.extractId(emptyEntityId), '');
        expect(EntityId.maybeExtractId(emptyEntityId), isNull);
        expect(
          EntityId.extractId({'entityType': 'DEVICE', 'id': 'd-1'}),
          'd-1',
        );
        expect(EntityId.extractId('raw-id'), 'raw-id');
        expect(EntityId.extractId(12345), '');
      },
    );

    test(
      'alarm_models factories accept empty EntityId and non-string comment',
      () {
        final alarm = TbAlarmInfo.fromJson({
          'id': emptyEntityId,
          'type': 'Flood',
        });
        expect(alarm.id, '');

        final comment = TbAlarmComment.fromJson({
          'id': emptyEntityId,
          'comment': 42,
        });
        expect(comment.id, '');
        expect(comment.text, '');

        final userEmail = TbUserEmailInfo.fromJson({
          'id': emptyEntityId,
          'email': 'a@tb.io',
        });
        expect(userEmail.id, '');
      },
    );

    test('device_models factories accept empty EntityId', () {
      final profile = TbDeviceProfileSummary.fromJson({
        'id': emptyEntityId,
        'name': 'SmartFlood',
      });
      expect(profile.id, '');

      final device = TbDeviceInfo.fromJson({
        'id': emptyEntityId,
        'name': 'Sensor-1',
      });
      expect(device.id, '');
    });

    test('telemetry_models TbPersistentRpc accepts empty EntityId', () {
      final rpc = TbPersistentRpc.fromJson({'id': emptyEntityId});
      expect(rpc.id, '');
    });

    test(
      'dashboard_models factories accept empty EntityId and non-string deviceTypes',
      () {
        final dashInfo = TbDashboardInfo.fromJson({
          'id': emptyEntityId,
          'title': 'Map',
        });
        expect(dashInfo.id, '');

        final dashEntry = TbUserDashboardEntry.fromJson({
          'id': emptyEntityId,
          'title': 'Map',
        });
        expect(dashEntry.id, '');

        final dashboard = TbDashboard(
          info: dashInfo,
          configuration: const {
            'entityAliases': {
              'a1': {
                'filter': {
                  'type': 'deviceType',
                  'deviceTypes': [123],
                },
              },
            },
          },
        );
        final aliasFilter = dashboard.extractDynamicDeviceAliasFilter();
        expect(aliasFilter, isNotNull);
        expect(aliasFilter!.deviceType, isNull);
      },
    );

    test(
      'user_models TbUserProfile accepts empty EntityId and non-string/non-bool additionalInfo',
      () {
        final user = TbUserProfile.fromJson({
          'id': emptyEntityId,
          'email': 'u@tb.io',
          'additionalInfo': {
            'homeDashboardId': emptyEntityId,
            'homeDashboardHideToolbar': 'false',
          },
        });
        expect(user.id, '');
        expect(user.homeDashboardId, isNull);
        expect(user.hideHomeDashboardToolbar, isFalse);

        final userWithMapHomeDash = TbUserProfile.fromJson({
          'id': emptyEntityId,
          'additionalInfo': {
            'homeDashboardId': {'entityType': 'DASHBOARD', 'id': 'dash-1'},
            'homeDashboardHideToolbar': 1,
          },
        });
        expect(userWithMapHomeDash.homeDashboardId, 'dash-1');
        expect(userWithMapHomeDash.hideHomeDashboardToolbar, isTrue);
      },
    );

    test(
      'remaining model factories (asset, audit, customer, notification, ota, tenant) accept empty EntityId',
      () {
        expect(
          TbAssetProfileInfo.fromJson({'id': emptyEntityId, 'name': 'Zone'}).id,
          '',
        );
        expect(
          TbAssetInfo.fromJson({'id': emptyEntityId, 'name': 'Site'}).id,
          '',
        );
        expect(
          TbAuditLog.fromJson({'id': emptyEntityId, 'actionType': 'LOGIN'}).id,
          '',
        );
        expect(
          TbCustomerInfo.fromJson({'id': emptyEntityId, 'title': 'Acme'}).id,
          '',
        );
        expect(
          TbNotification.fromJson({'id': emptyEntityId, 'subject': 'Alert'}).id,
          '',
        );
        expect(
          TbOtaPackageInfo.fromJson({'id': emptyEntityId, 'title': 'FW'}).id,
          '',
        );
        expect(
          TbTenantInfo.fromJson({'id': emptyEntityId, 'title': 'Tenant'}).id,
          '',
        );
        expect(
          TbTenantProfileInfo.fromJson({'id': emptyEntityId, 'name': 'Def'}).id,
          '',
        );
        expect(
          TbEntityViewInfo.fromJson({'id': emptyEntityId, 'name': 'View'}).id,
          '',
        );
        expect(
          TbEdgeInfo.fromJson({'id': emptyEntityId, 'name': 'Edge'}).id,
          '',
        );
      },
    );

    test(
      'RestTelemetryRepository handles non-list series values without TypeError',
      () async {
        final adapter = MockDioAdapter();
        final client = TbApiClient(
          baseUrl: 'https://demo.tb.io',
          storage: FakeSecureStorage(),
          httpClientAdapter: adapter,
        );
        final repo = RestTelemetryRepository(client: client);

        adapter.on(
          'GET',
          '/api/plugins/telemetry/DEVICE/dev-1/values/timeseries/history',
          (_) => MockDioAdapter.jsonResponse({
            'water_level_cm': [
              {'ts': 1000, 'value': '42'},
            ],
            'malformed_map': {'unexpected': true},
            'malformed_scalar': 'not-a-list',
          }),
        );

        final result = await repo.getTimeseriesHistory(
          const TbTsHistoryQuery(
            entityId: EntityId(entityType: EntityType.device, id: 'dev-1'),
            keys: ['water_level_cm'],
            startTs: 0,
            endTs: 2000,
          ),
        );
        expect(result['water_level_cm'], hasLength(1));
        expect(result['malformed_map'], isEmpty);
        expect(result['malformed_scalar'], isEmpty);
      },
    );

    test(
      'RestNotificationRepository.getUnreadCount handles Map, num, String, and malformed payloads',
      () async {
        final adapter = MockDioAdapter();
        final client = TbApiClient(
          baseUrl: 'https://demo.tb.io',
          storage: FakeSecureStorage(),
          httpClientAdapter: adapter,
        );
        final repo = RestNotificationRepository(client: client);

        adapter.enqueue(
          'GET',
          '/api/notifications/unread/count',
          (_) => MockDioAdapter.jsonResponse({'totalUnreadCount': 5}),
        );
        expect(await repo.getUnreadCount(), 5);

        adapter.enqueue(
          'GET',
          '/api/notifications/unread/count',
          (_) => MockDioAdapter.jsonResponse(7),
        );
        expect(await repo.getUnreadCount(), 7);

        adapter.enqueue(
          'GET',
          '/api/notifications/unread/count',
          (_) => MockDioAdapter.jsonResponse({'unexpected': 'x'}),
        );
        expect(await repo.getUnreadCount(), 0);
      },
    );
  });
}
