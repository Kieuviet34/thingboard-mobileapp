import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/notification_models.dart';
import 'package:thingsboard_democloud_app/core/notifications/alarm_notification_service.dart';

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

/// Manages OS notification authority, ThingsBoard `ALARM` delivery settings,
/// deduplicated OS alarm alerts, and one-tap alarm acknowledgement.
class AlarmNotificationController
    extends AutoDisposeAsyncNotifier<AlarmNotificationAuthorityState> {
  final Set<String> _dispatchedAlarmIds = <String>{};

  @override
  Future<AlarmNotificationAuthorityState> build() async {
    final gateway = ref.watch(alarmNotificationGatewayProvider);
    final notifRepo = ref.watch(notificationRepositoryProvider);
    List<TbAlarmInfo> allAlarms = const <TbAlarmInfo>[];
    try {
      final alarmsPage = await ref.watch(
        alarmsListProvider(const TbAlarmFilter()).future,
      );
      allAlarms = alarmsPage.items;
    } catch (_) {}

    final osGranted = await gateway.areNotificationsEnabled();
    TbUserNotificationSettings settings;
    try {
      settings = await notifRepo.getNotificationSettings();
    } catch (_) {
      settings = const TbUserNotificationSettings();
    }

    final tbEnabled = _extractAlarmDeliveryEnabled(settings);
    final activeUnack = _prioritizeActiveUnacknowledged(allAlarms);

    if (osGranted && tbEnabled) {
      unawaited(_dispatchNewAlarms(gateway, activeUnack));
    }

    return AlarmNotificationAuthorityState(
      osPermissionGranted: osGranted,
      tbAlarmDeliveryEnabled: tbEnabled,
      activeUnacknowledgedAlarms: activeUnack,
    );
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
    if (prev != null) {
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

    final latestAlarms =
        ref
            .read(alarmsListProvider(const TbAlarmFilter()))
            .valueOrNull
            ?.items ??
        prev?.activeUnacknowledgedAlarms ??
        const <TbAlarmInfo>[];
    final activeUnack = _prioritizeActiveUnacknowledged(latestAlarms);

    if (osGranted && tbEnabled) {
      await _dispatchNewAlarms(gateway, activeUnack);
    }

    final updated = AlarmNotificationAuthorityState(
      osPermissionGranted: osGranted,
      tbAlarmDeliveryEnabled: tbEnabled,
      activeUnacknowledgedAlarms: activeUnack,
    );
    state = AsyncData(updated);
    return updated.isFullyAuthorized;
  }

  /// Toggles ThingsBoard `/api/notification/settings/user` `ALARM` delivery.
  Future<void> setThingsBoardAlarmDelivery(bool enabled) async {
    final prev = state.valueOrNull;
    if (prev == null) return;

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

      if (prev.osPermissionGranted && confirmed) {
        final gateway = ref.read(alarmNotificationGatewayProvider);
        await _dispatchNewAlarms(gateway, prev.activeUnacknowledgedAlarms);
      }

      state = AsyncData(
        prev.copyWith(tbAlarmDeliveryEnabled: confirmed, isUpdating: false),
      );
    } catch (_) {
      state = AsyncData(prev.copyWith(isUpdating: false));
      rethrow;
    }
  }

  /// Acknowledges an active alarm and updates the banner & alarm list optimistically.
  Future<void> acknowledgeAlarm(String alarmId) async {
    final prev = state.valueOrNull;
    if (prev != null) {
      state = AsyncData(
        prev.copyWith(
          activeUnacknowledgedAlarms: prev.activeUnacknowledgedAlarms
              .where((a) => a.id != alarmId)
              .toList(growable: false),
        ),
      );
    }
    await ref
        .read(alarmsListProvider(const TbAlarmFilter()).notifier)
        .acknowledge(alarmId);
  }
}

final alarmNotificationControllerProvider =
    AsyncNotifierProvider.autoDispose<
      AlarmNotificationController,
      AlarmNotificationAuthorityState
    >(AlarmNotificationController.new);
