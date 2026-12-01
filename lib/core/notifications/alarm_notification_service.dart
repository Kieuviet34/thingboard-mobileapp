import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';

/// Platform-channel boundary for OS alarm notification permissions & delivery.
abstract interface class AlarmNotificationGateway {
  /// Initializes the underlying notification plugin if not yet initialized.
  Future<void> ensureInitialized();

  /// Checks whether OS notification permission is currently granted.
  Future<bool> areNotificationsEnabled();

  /// Prompts the user for OS notification authority (Android 13+ & iOS/macOS).
  Future<bool> requestNotificationAuthority();

  /// Displays a high-priority system-tray alarm notification.
  Future<void> showAlarmNotification(TbAlarmInfo alarm);
}

/// Production [AlarmNotificationGateway] backed by `flutter_local_notifications`.
final class FlutterLocalAlarmNotificationGateway
    implements AlarmNotificationGateway {
  FlutterLocalAlarmNotificationGateway({
    FlutterLocalNotificationsPlugin? plugin,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String alarmChannelId = 'tb_critical_alarms';
  static const String alarmChannelName = 'ThingsBoard Critical Alarms';
  static const String alarmChannelDescription =
      'Real-time IoT sensor critical and warning alarm alerts';

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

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
      await _plugin.initialize(settings: settings);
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
      const androidDetails = AndroidNotificationDetails(
        alarmChannelId,
        alarmChannelName,
        channelDescription: alarmChannelDescription,
        importance: Importance.max,
        priority: Priority.high,
        ticker: 'ThingsBoard Alarm',
      );
      const darwinDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      const details = NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
        macOS: darwinDetails,
      );

      final notificationId = alarm.id.hashCode & 0x7fffffff;
      final title = '${alarm.severity.label.toUpperCase()}: ${alarm.type}';
      final body = alarm.originatorName.isNotEmpty
          ? '${alarm.originatorName} requires attention'
          : 'Active sensor alarm detected';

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
}

/// Deterministic in-memory gateway for unit/widget tests (zero platform channels).
class MemoryAlarmNotificationGateway implements AlarmNotificationGateway {
  MemoryAlarmNotificationGateway({this.osPermissionGranted = false});

  bool osPermissionGranted;
  int requestCount = 0;
  final List<TbAlarmInfo> dispatchedAlarms = <TbAlarmInfo>[];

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
  }
}

final alarmNotificationGatewayProvider = Provider<AlarmNotificationGateway>((
  ref,
) {
  return FlutterLocalAlarmNotificationGateway();
});
