import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/ws/device_live_status.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';

/// Live active state of all devices, pushed over the shared WebSocket as an
/// entity-data subscription (one subscription replaces per-device polling).
/// Demo mode has static data, so it emits nothing and the REST values stand.
final deviceLiveStatusProvider = StreamProvider.autoDispose<DeviceLiveSnapshot>(
  (ref) {
    final mode = ref.watch(serverConfigProvider.select((s) => s.mode));
    if (mode == SessionMode.demo) return const Stream.empty();

    final ws = ref.watch(telemetryWsServiceProvider);
    final frames = ws.subscribe(
      type: WsCommandType.entityData,
      payload: const <String, dynamic>{
        'query': <String, dynamic>{
          'entityFilter': <String, dynamic>{
            'type': 'entityType',
            'entityType': 'DEVICE',
          },
          'entityFields': <Map<String, dynamic>>[
            {'type': 'ENTITY_FIELD', 'key': 'type'},
          ],
          'latestValues': <Map<String, dynamic>>[
            {'type': 'SERVER_ATTRIBUTE', 'key': 'active'},
          ],
          // ThingsBoard caps EntityDataQuery pageSize at 100.
          'pageLink': <String, dynamic>{'pageSize': 100, 'page': 0},
        },
        'latestCmd': <String, dynamic>{
          'keys': <Map<String, dynamic>>[
            {'type': 'SERVER_ATTRIBUTE', 'key': 'active'},
          ],
        },
      },
    );

    var snapshot = const DeviceLiveSnapshot();
    return frames.map(
      (frame) => snapshot = applyDeviceLiveFrame(snapshot, frame),
    );
  },
);

/// Device profiles with active/inactive counts. The live snapshot supplies them
/// once it covers every device; until then, or when the socket is unavailable,
/// the REST counts stand in (see [deviceProfileCountsProvider]).
final liveDeviceProfilesProvider =
    Provider.autoDispose<AsyncValue<PagedListState<TbDeviceProfileSummary>>>((
      ref,
    ) {
      final base = ref.watch(deviceProfilesListProvider);
      final snapshot = ref.watch(deviceLiveStatusProvider).valueOrNull;
      final Map<String, ({int active, int inactive})> counts;
      if (snapshot != null && snapshot.complete && !snapshot.isEmpty) {
        counts = snapshot.countsByType();
      } else {
        // Without live counts the profile list waits for the REST counts, so a
        // pending or failed scan never shows as zero online and zero offline.
        final rest = ref.watch(deviceProfileCountsProvider);
        if (rest.hasError) return AsyncError(rest.error!, rest.stackTrace!);
        if (!rest.hasValue) return const AsyncLoading();
        counts = rest.requireValue;
      }
      return base.whenData(
        (page) => page.copyWith(
          items: [
            for (final p in page.items)
              p.copyWith(
                activeCount: counts[p.name]?.active ?? 0,
                inactiveCount: counts[p.name]?.inactive ?? 0,
              ),
          ],
        ),
      );
    });
