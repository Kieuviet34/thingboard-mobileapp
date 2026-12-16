import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/notification_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/notifications/alarm_notification_service.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';

/// Combined OS + ThingsBoard alarm notification authority & active banner state.
@immutable
class AlarmNotificationAuthorityState {
  const AlarmNotificationAuthorityState({
    required this.osPermissionGranted,
    required this.tbAlarmDeliveryEnabled,
    this.activeUnacknowledgedAlarms = const <TbAlarmInfo>[],
    this.isUpdating = false,
  });

  final bool osPermissionGranted;
  final bool tbAlarmDeliveryEnabled;
  final List<TbAlarmInfo> activeUnacknowledgedAlarms;
  final bool isUpdating;

  /// True when both OS system-tray permission and ThingsBoard `ALARM` delivery are enabled.
  bool get isFullyAuthorized => osPermissionGranted && tbAlarmDeliveryEnabled;

  /// Highest-severity unacknowledged active alarm for the top banner.
  TbAlarmInfo? get topAlarm => activeUnacknowledgedAlarms.isEmpty
      ? null
      : activeUnacknowledgedAlarms.first;

  AlarmNotificationAuthorityState copyWith({
    bool? osPermissionGranted,
    bool? tbAlarmDeliveryEnabled,
    List<TbAlarmInfo>? activeUnacknowledgedAlarms,
    bool? isUpdating,
  }) {
    return AlarmNotificationAuthorityState(
      osPermissionGranted: osPermissionGranted ?? this.osPermissionGranted,
      tbAlarmDeliveryEnabled:
          tbAlarmDeliveryEnabled ?? this.tbAlarmDeliveryEnabled,
      activeUnacknowledgedAlarms:
          activeUnacknowledgedAlarms ?? this.activeUnacknowledgedAlarms,
      isUpdating: isUpdating ?? this.isUpdating,
    );
  }
}

bool _extractAlarmDeliveryEnabled(TbUserNotificationSettings settings) {
  final alarmPrefs = settings.prefs['ALARM'];
  if (alarmPrefs is Map) {
    final mobile = alarmPrefs['MOBILE_APP'];
    final web = alarmPrefs['WEB'];
    if (mobile is bool || web is bool) {
      return (mobile == true) || (web == true);
    }
  }
  // When ThingsBoard returns empty prefs map, default delivery is enabled unless explicitly false.
  return true;
}

List<TbAlarmInfo> _prioritizeActiveUnacknowledged(List<TbAlarmInfo> items) {
  final activeUnack = items
      .where((a) => a.isActive && !a.acknowledged)
      .toList(growable: false);
  final sorted = [...activeUnack]
    ..sort((a, b) {
      final sevCmp = a.severity.index.compareTo(b.severity.index);
      if (sevCmp != 0) return sevCmp;
      return b.createdTime.compareTo(a.createdTime);
    });
  return sorted;
}

/// Manages OS device-alarm authority, ThingsBoard `ALARM` delivery settings,
/// automatic water-over-threshold device alarm triggering, deduplicated OS
/// device alarms, and one-tap alarm acknowledgement / stop.
class AlarmNotificationController
    extends AutoDisposeAsyncNotifier<AlarmNotificationAuthorityState> {
  static const String waterThresholdAlarmPrefix = 'water-threshold:';

  static bool isWaterThresholdAlarmId(String alarmId) =>
      alarmId.startsWith(waterThresholdAlarmPrefix);

  static String waterThresholdAlarmIdFor(String deviceId) =>
      '$waterThresholdAlarmPrefix$deviceId';

  final Set<String> _dispatchedAlarmIds = <String>{};
  final Set<String> _acknowledgedWaterThresholdIds = <String>{};
  List<TbAlarmInfo> _latestServerAlarms = const <TbAlarmInfo>[];
  SensorMapSnapshot? _latestSensorSnapshot;
  bool _disposed = false;

  @override
  Future<AlarmNotificationAuthorityState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final gateway = ref.watch(alarmNotificationGatewayProvider);
    final notifRepo = ref.watch(notificationRepositoryProvider);
    try {
      final persistedSilenced = await ref
          .read(tbAppPreferencesProvider)
          .getSilencedWaterAlarmIds();
      _acknowledgedWaterThresholdIds.addAll(persistedSilenced);
    } catch (_) {}

    ref.listen<Map<String, TbAlarmInfo>>(alarmMutationOverlayProvider, (
      _,
      overlay,
    ) {
      if (state.isLoading || !state.hasValue) return;
      final prev = state.valueOrNull;
      if (prev == null || overlay.isEmpty) return;
      _syncLiveState(gateway: gateway, prev: prev);
    });

    ref.listen<AsyncValue<PagedListState<TbAlarmInfo>>>(
      alarmsListProvider(const TbAlarmFilter()),
      (_, next) {
        final items = next.valueOrNull?.items;
        if (items == null) return;
        _latestServerAlarms = items;
        if (state.isLoading || !state.hasValue) return;
        final prev = state.valueOrNull;
        if (prev == null) return;
        _syncLiveState(gateway: gateway, prev: prev);
      },
    );

    ref.listen<AsyncValue<SensorMapSnapshot>>(sensorMapControllerProvider, (
      _,
      next,
    ) {
      final snapshot = next.valueOrNull;
      if (snapshot == null) return;
      _latestSensorSnapshot = snapshot;
      if (state.isLoading || !state.hasValue) return;
      final prev = state.valueOrNull;
      if (prev == null) return;
      _syncLiveState(gateway: gateway, prev: prev);
    });

    List<TbAlarmInfo> allAlarms = const <TbAlarmInfo>[];
    try {
      final alarmsPage = await ref.read(
        alarmsListProvider(const TbAlarmFilter()).future,
      );
      allAlarms = alarmsPage.items;
    } catch (_) {}
    _latestServerAlarms = allAlarms;
    _latestSensorSnapshot = ref.read(sensorMapControllerProvider).valueOrNull;

    final osGranted = await gateway.areNotificationsEnabled();
    TbUserNotificationSettings settings;
    try {
      settings = await notifRepo.getNotificationSettings();
    } catch (_) {
      settings = const TbUserNotificationSettings();
    }

    final tbEnabled = _extractAlarmDeliveryEnabled(settings);
    final activeUnack = _recomputeAndSyncAlarms(
      gateway: gateway,
      shouldDispatch: osGranted && tbEnabled,
    );

    return AlarmNotificationAuthorityState(
      osPermissionGranted: osGranted,
      tbAlarmDeliveryEnabled: tbEnabled,
      activeUnacknowledgedAlarms: activeUnack,
    );
  }

  void _syncLiveState({
    required AlarmNotificationGateway gateway,
    required AlarmNotificationAuthorityState prev,
  }) {
    final activeUnack = _recomputeAndSyncAlarms(
      gateway: gateway,
      shouldDispatch: prev.osPermissionGranted && prev.tbAlarmDeliveryEnabled,
    );
    state = AsyncData(prev.copyWith(activeUnacknowledgedAlarms: activeUnack));
  }

  List<TbAlarmInfo> _mergeOverlay(List<TbAlarmInfo> items) {
    final overlay = ref.read(alarmMutationOverlayProvider);
    if (overlay.isEmpty || items.isEmpty) return items;
    return [
      for (final a in items)
        if (overlay[a.id] case final mutated?)
          a.copyWith(
            acknowledged: a.acknowledged || mutated.acknowledged,
            cleared: a.cleared || mutated.cleared,
          )
        else
          a,
    ];
  }

  List<TbAlarmInfo> _deriveWaterThresholdAlarms(
    List<TbAlarmInfo> mergedServerAlarms,
  ) {
    final snapshot = _latestSensorSnapshot;
    if (snapshot == null) return const <TbAlarmInfo>[];

    final activeCriticalDeviceIds = <String>{};
    final activeCriticalDeviceNames = <String>{};
    for (final alarm in mergedServerAlarms) {
      if (!alarm.isActive) continue;
      if (alarm.severity != AlarmSeverity.critical &&
          alarm.severity != AlarmSeverity.major) {
        continue;
      }
      final origId = alarm.originator?.id;
      if (origId != null && origId.isNotEmpty) {
        activeCriticalDeviceIds.add(origId);
      }
      if (alarm.originatorName.isNotEmpty) {
        activeCriticalDeviceNames.add(alarm.originatorName);
      }
    }

    final currentOverThresholdIds = <String>{};
    final seenWithWaterReading = <String>{};
    final derived = <TbAlarmInfo>[];

    for (final node in snapshot.nodes) {
      final water = node.snapshot.waterLevel;
      if (water == null) continue;
      final alarmId = waterThresholdAlarmIdFor(node.device.id);
      seenWithWaterReading.add(alarmId);
      final overThreshold =
          water.levelValue >= water.dangerThreshold &&
          water.tone == SensorReadingTone.critical;
      if (!overThreshold) continue;

      currentOverThresholdIds.add(alarmId);

      // Avoid duplicating an active critical/major ThingsBoard server alarm for the same device.
      if (activeCriticalDeviceIds.contains(node.device.id) ||
          activeCriticalDeviceNames.contains(node.device.name)) {
        continue;
      }

      // Skip if the operator already silenced this threshold crossing while water remains above threshold.
      if (_acknowledgedWaterThresholdIds.contains(alarmId)) {
        continue;
      }

      final ts =
          snapshot.lastLiveUpdateMs ?? DateTime.now().millisecondsSinceEpoch;
      final thresholdText =
          water.dangerThreshold == water.dangerThreshold.roundToDouble()
          ? '${water.dangerThreshold.round()} ${water.unit}'
          : '${water.dangerThreshold.toStringAsFixed(1)} ${water.unit}';
      derived.add(
        TbAlarmInfo(
          id: alarmId,
          type: 'Water Level Over Threshold',
          originator: EntityId(
            entityType: EntityType.device,
            id: node.device.id,
          ),
          originatorName: node.device.name,
          originatorDisplayName: node.device.label.isNotEmpty
              ? node.device.label
              : null,
          severity: AlarmSeverity.critical,
          status: 'ACTIVE_UNACK',
          acknowledged: false,
          cleared: false,
          createdTime: ts,
          startTs: ts,
          details: <String, dynamic>{
            'source': 'water_threshold',
            'waterLevel': water.levelValue,
            'dangerThreshold': water.dangerThreshold,
            'unit': water.unit,
            'waterLevelText': water.formattedLevel,
            'thresholdText': thresholdText,
          },
        ),
      );
    }

    // Re-arm a silenced device only once its water reading is present and back
    // below threshold (never wipe persisted silences on empty/partial snapshots).
    final beforeCount = _acknowledgedWaterThresholdIds.length;
    _acknowledgedWaterThresholdIds.removeWhere(
      (id) =>
          seenWithWaterReading.contains(id) &&
          !currentOverThresholdIds.contains(id),
    );
    if (_acknowledgedWaterThresholdIds.length != beforeCount) {
      unawaited(_persistSilencedWaterAlarms());
    }

    return derived;
  }

  Future<void> _persistSilencedWaterAlarms() async {
    if (_disposed) return;
    try {
      await ref
          .read(tbAppPreferencesProvider)
          .setSilencedWaterAlarmIds(_acknowledgedWaterThresholdIds);
    } catch (_) {
      // Best-effort persistence; in-memory set remains authoritative for this run.
    }
  }

  List<TbAlarmInfo> _recomputeAndSyncAlarms({
    required AlarmNotificationGateway gateway,
    required bool shouldDispatch,
  }) {
    final mergedServer = _mergeOverlay(_latestServerAlarms);
    final waterThresholdAlarms = _deriveWaterThresholdAlarms(mergedServer);
    final activeUnack = _prioritizeActiveUnacknowledged(<TbAlarmInfo>[
      ...mergedServer,
      ...waterThresholdAlarms,
    ]);

    final activeIds = activeUnack.map((a) => a.id).toSet();
    final staleIds = _dispatchedAlarmIds
        .where((id) => !activeIds.contains(id))
        .toList(growable: false);
    for (final staleId in staleIds) {
      _dispatchedAlarmIds.remove(staleId);
      unawaited(gateway.cancelAlarmNotification(staleId));
    }

    if (shouldDispatch) {
      unawaited(_dispatchNewAlarms(gateway, activeUnack));
    }
    return activeUnack;
  }

  Future<void> _dispatchNewAlarms(
    AlarmNotificationGateway gateway,
    List<TbAlarmInfo> activeUnack,
  ) async {
    for (final alarm in activeUnack) {
      if (_dispatchedAlarmIds.add(alarm.id)) {
        await gateway.showAlarmNotification(alarm);
      }
    }
  }

  /// Requests OS notification permission AND enables ThingsBoard `ALARM` delivery.
  Future<bool> grantAlarmAuthority() async {
    final prev = state.valueOrNull;
    if (prev != null && !state.isLoading && state.hasValue) {
      state = AsyncData(prev.copyWith(isUpdating: true));
    }

    final gateway = ref.read(alarmNotificationGatewayProvider);
    final notifRepo = ref.read(notificationRepositoryProvider);

    final osGranted = await gateway.requestNotificationAuthority();
    var tbEnabled = prev?.tbAlarmDeliveryEnabled ?? true;

    try {
      final existing = await notifRepo.getNotificationSettings();
      final nextPrefs = <String, dynamic>{...existing.prefs};
      final existingAlarm = nextPrefs['ALARM'];
      nextPrefs['ALARM'] = <String, dynamic>{
        if (existingAlarm is Map) ...existingAlarm,
        'MOBILE_APP': true,
        'WEB': true,
      };
      final saved = await notifRepo.saveNotificationSettings(
        TbUserNotificationSettings(prefs: nextPrefs),
      );
      tbEnabled = _extractAlarmDeliveryEnabled(saved);
      ref.invalidate(notificationSettingsProvider);
    } catch (_) {
      tbEnabled = true;
    }

    final latestServer = ref
        .read(alarmsListProvider(const TbAlarmFilter()))
        .valueOrNull
        ?.items;
    if (latestServer != null) {
      _latestServerAlarms = latestServer;
    }
    final latestMap = ref.read(sensorMapControllerProvider).valueOrNull;
    if (latestMap != null) {
      _latestSensorSnapshot = latestMap;
    }

    final activeUnack = _recomputeAndSyncAlarms(
      gateway: gateway,
      shouldDispatch: false,
    );

    if (osGranted && tbEnabled) {
      await _dispatchNewAlarms(gateway, activeUnack);
    }

    final updated = AlarmNotificationAuthorityState(
      osPermissionGranted: osGranted,
      tbAlarmDeliveryEnabled: tbEnabled,
      activeUnacknowledgedAlarms: activeUnack,
    );
    if (!state.isLoading && state.hasValue) {
      state = AsyncData(updated);
    }
    return updated.isFullyAuthorized;
  }

  /// Toggles ThingsBoard `/api/notification/settings/user` `ALARM` delivery.
  Future<void> setThingsBoardAlarmDelivery(bool enabled) async {
    final prev = state.valueOrNull;
    if (prev == null || state.isLoading || !state.hasValue) return;

    state = AsyncData(prev.copyWith(isUpdating: true));
    final notifRepo = ref.read(notificationRepositoryProvider);

    try {
      final existing = await notifRepo.getNotificationSettings();
      final nextPrefs = <String, dynamic>{...existing.prefs};
      final existingAlarm = nextPrefs['ALARM'];
      nextPrefs['ALARM'] = <String, dynamic>{
        if (existingAlarm is Map) ...existingAlarm,
        'MOBILE_APP': enabled,
        'WEB': enabled,
      };
      final saved = await notifRepo.saveNotificationSettings(
        TbUserNotificationSettings(prefs: nextPrefs),
      );
      final confirmed = _extractAlarmDeliveryEnabled(saved);
      ref.invalidate(notificationSettingsProvider);

      final gateway = ref.read(alarmNotificationGatewayProvider);
      if (prev.osPermissionGranted && confirmed) {
        await _dispatchNewAlarms(gateway, prev.activeUnacknowledgedAlarms);
      } else if (!confirmed) {
        _dispatchedAlarmIds.clear();
        await gateway.cancelAllAlarmNotifications();
      }

      if (!state.isLoading && state.hasValue) {
        state = AsyncData(
          prev.copyWith(tbAlarmDeliveryEnabled: confirmed, isUpdating: false),
        );
      }
    } catch (_) {
      if (!state.isLoading && state.hasValue) {
        state = AsyncData(prev.copyWith(isUpdating: false));
      }
      rethrow;
    }
  }

  /// Acknowledges/stops an active alarm (server or local water-threshold) and
  /// cancels the OS device alarm alert immediately.
  Future<void> acknowledgeAlarm(String alarmId) async {
    final prev = state.valueOrNull;
    final gateway = ref.read(alarmNotificationGatewayProvider);

    _dispatchedAlarmIds.remove(alarmId);
    unawaited(gateway.cancelAlarmNotification(alarmId));

    if (isWaterThresholdAlarmId(alarmId)) {
      _acknowledgedWaterThresholdIds.add(alarmId);
      unawaited(_persistSilencedWaterAlarms());
      if (prev != null && !state.isLoading && state.hasValue) {
        state = AsyncData(
          prev.copyWith(
            activeUnacknowledgedAlarms: prev.activeUnacknowledgedAlarms
                .where((a) => a.id != alarmId)
                .toList(growable: false),
          ),
        );
      }
      return;
    }

    final overlayNotifier = ref.read(alarmMutationOverlayProvider.notifier);
    final repo = ref.read(alarmRepositoryProvider);

    final target =
        prev?.activeUnacknowledgedAlarms
            .where((a) => a.id == alarmId)
            .firstOrNull ??
        ref.read(alarmMutationOverlayProvider)[alarmId];

    if (prev != null && !state.isLoading && state.hasValue) {
      state = AsyncData(
        prev.copyWith(
          activeUnacknowledgedAlarms: prev.activeUnacknowledgedAlarms
              .where((a) => a.id != alarmId)
              .toList(growable: false),
        ),
      );
    }

    if (target != null) {
      final origDeviceId = target.originator?.id;
      if (origDeviceId != null && origDeviceId.isNotEmpty) {
        _acknowledgedWaterThresholdIds.add(
          waterThresholdAlarmIdFor(origDeviceId),
        );
        unawaited(_persistSilencedWaterAlarms());
      }
      final optimistic = target.copyWith(acknowledged: true);
      overlayNotifier.put(optimistic);
      if (ref.exists(sensorMapControllerProvider)) {
        ref
            .read(sensorMapControllerProvider.notifier)
            .applyAlarmMutation(optimistic);
      }
    }

    try {
      final rawConfirmed = await repo.ackAlarm(alarmId);
      final confirmed = target != null && rawConfirmed.type.isEmpty
          ? target.copyWith(
              acknowledged: true,
              cleared: rawConfirmed.cleared || target.cleared,
              status: rawConfirmed.status,
              ackTs: rawConfirmed.ackTs > 0 ? rawConfirmed.ackTs : target.ackTs,
            )
          : rawConfirmed;
      overlayNotifier.put(confirmed);
      if (_disposed) return;
      if (ref.exists(sensorMapControllerProvider)) {
        ref
            .read(sensorMapControllerProvider.notifier)
            .applyAlarmMutation(confirmed);
      }
      ref.invalidate(alarmDetailsProvider(alarmId));
    } catch (_) {
      overlayNotifier.remove(alarmId);
      if (_disposed) rethrow;
      ref.invalidateSelf();
      ref.invalidate(alarmsListProvider);
      rethrow;
    }
  }
}

final alarmNotificationControllerProvider =
    AsyncNotifierProvider.autoDispose<
      AlarmNotificationController,
      AlarmNotificationAuthorityState
    >(AlarmNotificationController.new);
