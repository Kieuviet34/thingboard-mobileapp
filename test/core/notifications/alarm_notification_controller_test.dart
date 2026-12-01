import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/notifications/alarm_notification_service.dart';

class _DemoServerConfigController extends ServerConfigController {
  @override
  ServerConfigState build() => const ServerConfigState(
    baseUrl: 'https://thingsboard.democloud.xyz',
    mode: SessionMode.demo,
  );
}

void main() {
  group('AlarmNotificationController', () {
    test(
      'prioritizes unacknowledged active alarms and dispatches OS alerts once granted',
      () async {
        final gateway = MemoryAlarmNotificationGateway(
          osPermissionGranted: false,
        );
        final container = ProviderContainer(
          overrides: [
            serverConfigProvider.overrideWith(_DemoServerConfigController.new),
            alarmNotificationGatewayProvider.overrideWithValue(gateway),
          ],
        );
        addTearDown(container.dispose);

        await container.read(alarmsListProvider(const TbAlarmFilter()).future);
        final initial = await container.read(
          alarmNotificationControllerProvider.future,
        );

        expect(initial.osPermissionGranted, isFalse);
        expect(initial.isFullyAuthorized, isFalse);
        expect(initial.topAlarm, isNotNull);
        expect(initial.topAlarm!.severity, AlarmSeverity.critical);
        expect(gateway.dispatchedAlarms, isEmpty);

        final granted = await container
            .read(alarmNotificationControllerProvider.notifier)
            .grantAlarmAuthority();

        expect(granted, isTrue);
        expect(gateway.requestCount, 1);
        expect(gateway.dispatchedAlarms, isNotEmpty);
        expect(gateway.dispatchedAlarms.first.severity, AlarmSeverity.critical);

        final afterGrant = container
            .read(alarmNotificationControllerProvider)
            .valueOrNull!;
        expect(afterGrant.isFullyAuthorized, isTrue);

        // Toggling ThingsBoard ALARM delivery updates authority state.
        await container
            .read(alarmNotificationControllerProvider.notifier)
            .setThingsBoardAlarmDelivery(false);
        expect(
          container
              .read(alarmNotificationControllerProvider)
              .valueOrNull!
              .isFullyAuthorized,
          isFalse,
        );

        // Acknowledging top alarm removes it from activeUnacknowledgedAlarms.
        final topId = afterGrant.topAlarm!.id;
        await container
            .read(alarmNotificationControllerProvider.notifier)
            .acknowledgeAlarm(topId);

        final afterAck = await container.read(
          alarmNotificationControllerProvider.future,
        );
        expect(
          afterAck.activeUnacknowledgedAlarms.any((a) => a.id == topId),
          isFalse,
        );
      },
    );

    test('ignores the Alarms page status chips', () async {
      final container = ProviderContainer(
        overrides: [
          serverConfigProvider.overrideWith(_DemoServerConfigController.new),
          alarmNotificationGatewayProvider.overrideWithValue(
            MemoryAlarmNotificationGateway(osPermissionGranted: false),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(alarmFilterProvider, (_, _) {});
      container.read(alarmFilterProvider.notifier).state = const TbAlarmFilter(
        statusList: {AlarmSearchStatus.cleared},
      );

      final state = await container.read(
        alarmNotificationControllerProvider.future,
      );

      expect(state.topAlarm, isNotNull);
      expect(state.topAlarm!.cleared, isFalse);
    });
  });
}
