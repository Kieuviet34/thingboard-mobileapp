import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';

/// Platform-channel boundary for OS device alarm permissions, delivery & stop.
abstract interface class AlarmNotificationGateway {
  /// Initializes the underlying notification plugin if not yet initialized.
  Future<void> ensureInitialized();

  /// Checks whether OS notification permission is currently granted.
  Future<bool> areNotificationsEnabled();

  /// Prompts the user for OS notification authority (Android 13+ & iOS/macOS).
  Future<bool> requestNotificationAuthority();

  /// Starts a high-priority OS device alarm alert (alarm audio stream & ringtone).
  Future<void> showAlarmNotification(TbAlarmInfo alarm);

  /// Stops / cancels an active OS device alarm alert for [alarmId].
  Future<void> cancelAlarmNotification(String alarmId);

  /// Stops / cancels all active OS device alarm alerts.
  Future<void> cancelAllAlarmNotifications();
}

/// Production [AlarmNotificationGateway] backed by `flutter_local_notifications`
/// configured as a native Android/iOS device alarm.
final class FlutterLocalAlarmNotificationGateway
    implements AlarmNotificationGateway {
  FlutterLocalAlarmNotificationGateway({
    FlutterLocalNotificationsPlugin? plugin,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  /// Dedicated Android v2 channel so existing installs receive `USAGE_ALARM`
  /// and system default alarm ringtone attributes (Android caches channel config).
  static const String alarmChannelId = 'tb_device_alarms_v2';
  static const String alarmChannelName = 'ThingsBoard Device Alarms';
  static const String alarmChannelDescription =
      'Real-time water threshold & critical IoT device alarm ringtones';

  /// Android system default alarm ringtone URI (`Settings.System.DEFAULT_ALARM_ALERT_URI`).
  static const String systemAlarmSoundUri =
      'content://settings/system/alarm_alert';

  /// Android `Notification.FLAG_INSISTENT` (4) loops ringtone & vibration until stopped.
  static const int androidFlagInsistent = 4;

  static const String stopAlarmActionId = 'stop_alarm';

  static final Int64List _alarmVibrationPattern = Int64List.fromList(<int>[
    0,
    800,
    400,
    800,
    400,
    800,
  ]);
  static final Int32List _insistentFlags = Int32List.fromList(<int>[
    androidFlagInsistent,
  ]);

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  /// Deterministic 31-bit FNV-1a notification ID derived from [alarmId]
  /// (stable across app restarts, unlike `String.hashCode`).
  static int notificationIdFor(String alarmId) {
    var hash = 0x811c9dc5;
    for (final unit in alarmId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash & 0x7fffffff;
  }

  /// Builds native device-alarm notification details for Android & Apple OSes.
  @visibleForTesting
  static NotificationDetails buildDeviceAlarmDetails() {
    final androidDetails = AndroidNotificationDetails(
      alarmChannelId,
      alarmChannelName,
      channelDescription: alarmChannelDescription,
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      playSound: true,
      sound: const UriAndroidNotificationSound(systemAlarmSoundUri),
      enableVibration: true,
      vibrationPattern: _alarmVibrationPattern,
      additionalFlags: _insistentFlags,
      fullScreenIntent: true,
      ongoing: true,
      autoCancel: false,
      channelBypassDnd: true,
      visibility: NotificationVisibility.public,
      ticker: 'ThingsBoard Device Alarm',
      actions: const <AndroidNotificationAction>[
        AndroidNotificationAction(
          stopAlarmActionId,
          'Stop Alarm',
          cancelNotification: true,
        ),
      ],
    );
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentList: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );
    return NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
    );
  }

  /// Formats the human-readable notification body, highlighting water level vs
  /// threshold when present in [alarm.details].
  @visibleForTesting
  static String formatAlarmBody(TbAlarmInfo alarm) {
    final waterText = alarm.details['waterLevelText']?.toString().trim();
    final thresholdText = alarm.details['thresholdText']?.toString().trim();
    final sensor = alarm.displayOriginator.isNotEmpty
        ? alarm.displayOriginator
        : 'Sensor';
    if (waterText != null &&
        waterText.isNotEmpty &&
        thresholdText != null &&
        thresholdText.isNotEmpty) {
      return '$sensor: $waterText (threshold $thresholdText)';
    }
    return alarm.displayOriginator.isNotEmpty
        ? '${alarm.displayOriginator} requires attention'
        : 'Active sensor alarm detected';
  }

  @override
  Future<void> ensureInitialized() async {
    if (_initialized || kIsWeb) return;
    try {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const linuxSettings = LinuxInitializationSettings(
        defaultActionName: 'Open alarm',
      );
      const settings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
        macOS: darwinSettings,
        linux: linuxSettings,
      );
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          if (response.actionId == stopAlarmActionId && response.id != null) {
            _plugin.cancel(id: response.id!);
          }
        },
      );
      _initialized = true;
    } catch (_) {
      // Gracefully tolerate headless test / unsupported desktop environments.
    }
  }

  @override
  Future<bool> areNotificationsEnabled() async {
    await ensureInitialized();
    try {
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidImpl != null) {
        return await androidImpl.areNotificationsEnabled() ?? false;
      }

      final iosImpl = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (iosImpl != null) {
        final perms = await iosImpl.checkPermissions();
        return perms?.isEnabled ?? false;
      }
      return _initialized;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestNotificationAuthority() async {
    await ensureInitialized();
    try {
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidImpl != null) {
        final granted = await androidImpl.requestNotificationsPermission();
        return granted ?? await areNotificationsEnabled();
      }

      final iosImpl = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (iosImpl != null) {
        final granted = await iosImpl.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }

      final macImpl = _plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >();
      if (macImpl != null) {
        final granted = await macImpl.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }

      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> showAlarmNotification(TbAlarmInfo alarm) async {
    await ensureInitialized();
    if (!_initialized) return;

    try {
      final details = buildDeviceAlarmDetails();
      final notificationId = notificationIdFor(alarm.id);
      final title = '${alarm.severity.label.toUpperCase()}: ${alarm.type}';
      final body = formatAlarmBody(alarm);

      await _plugin.show(
        id: notificationId,
        title: title,
        body: body,
        notificationDetails: details,
        payload: alarm.id,
      );
    } catch (_) {
      // Never crash telemetry/alarm streams if OS notification dispatch fails.
    }
  }

  @override
  Future<void> cancelAlarmNotification(String alarmId) async {
    if (kIsWeb) return;
    await ensureInitialized();
    if (!_initialized) return;
    try {
      await _plugin.cancel(id: notificationIdFor(alarmId));
    } catch (_) {
      // Gracefully ignore platform cancellation failures.
    }
  }

  @override
  Future<void> cancelAllAlarmNotifications() async {
    if (kIsWeb) return;
    await ensureInitialized();
    if (!_initialized) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {
      // Gracefully ignore platform cancellation failures.
    }
  }
}

/// Deterministic in-memory gateway for unit/widget tests (zero platform channels).
class MemoryAlarmNotificationGateway implements AlarmNotificationGateway {
  MemoryAlarmNotificationGateway({this.osPermissionGranted = false});

  bool osPermissionGranted;
  int requestCount = 0;
  final List<TbAlarmInfo> dispatchedAlarms = <TbAlarmInfo>[];
  final List<String> cancelledAlarmIds = <String>[];
  final Set<String> activeNotificationIds = <String>{};

  @override
  Future<void> ensureInitialized() async {}

  @override
  Future<bool> areNotificationsEnabled() async => osPermissionGranted;

  @override
  Future<bool> requestNotificationAuthority() async {
    requestCount++;
    osPermissionGranted = true;
    return osPermissionGranted;
  }

  @override
  Future<void> showAlarmNotification(TbAlarmInfo alarm) async {
    if (!osPermissionGranted) return;
    dispatchedAlarms.add(alarm);
    activeNotificationIds.add(alarm.id);
  }

  @override
  Future<void> cancelAlarmNotification(String alarmId) async {
    cancelledAlarmIds.add(alarmId);
    activeNotificationIds.remove(alarmId);
  }

  @override
  Future<void> cancelAllAlarmNotifications() async {
    cancelledAlarmIds.addAll(activeNotificationIds);
    activeNotificationIds.clear();
  }
}

final alarmNotificationGatewayProvider = Provider<AlarmNotificationGateway>((
  ref,
) {
  return FlutterLocalAlarmNotificationGateway();
});
