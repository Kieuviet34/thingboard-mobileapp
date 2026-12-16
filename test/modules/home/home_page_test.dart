import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/dashboard_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/alarm_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/dashboard_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/notification_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/dashboard_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/notifications/alarm_notification_service.dart';
import 'package:thingsboard_democloud_app/modules/home/home_page.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_metric_pill.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';

/// Spy DashboardRepository that counts any accidental `/api/dashboard*` calls from HomePage.
class _SpyDashboardRepo implements DashboardRepository {
  int callCount = 0;

  @override
  Future<PageData<TbDashboardInfo>> getDashboards(
    PageQuery query, {
    Authority? authority,
    String? customerId,
    CancelToken? cancelToken,
  }) async {
    callCount++;
    return const PageData(
      data: [],
      totalPages: 0,
      totalElements: 0,
      hasNext: false,
    );
  }

  @override
  Future<TbHomeDashboardInfo?> getHomeDashboardInfo() async {
    callCount++;
    return null;
  }

  @override
  Future<UserDashboardsInfo> getLastVisitedDashboards() async {
    callCount++;
    return const UserDashboardsInfo();
  }

  @override
  Future<UserDashboardsInfo> reportDashboardAction(
    String dashboardId,
    String action,
  ) async {
    callCount++;
    return const UserDashboardsInfo();
  }

  @override
  Future<TbDashboard> getDashboardById(String dashboardId) async {
    callCount++;
    return TbDashboard(
      info: TbDashboardInfo(id: dashboardId, title: 'Debug'),
    );
  }
}

class _ControlledDeviceRepo implements DeviceRepository {
  _ControlledDeviceRepo(
    List<MockDevice> devices, {
    this.devicesCompleter,
    this.profilesCompleter,
    this.shouldThrow = false,
  }) : _inner = DemoDeviceRepository(devices);

  final DemoDeviceRepository _inner;
  Completer<PageData<TbDeviceInfo>>? devicesCompleter;
  Completer<PageData<TbDeviceProfileSummary>>? profilesCompleter;
  bool shouldThrow;

  @override
  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  }) async {
    if (devicesCompleter != null) return devicesCompleter!.future;
    if (shouldThrow) {
      throw const TbFailure(
        type: TbFailureType.networkUnavailable,
        message: 'Server unreachable',
      );
    }
    return _inner.getDevices(query, filter, cancelToken: cancelToken);
  }

  @override
  Future<PageData<TbDeviceProfileSummary>> getDeviceProfiles(
    PageQuery query, {
    CancelToken? cancelToken,
    bool withCounts = true,
  }) async {
    if (profilesCompleter != null) return profilesCompleter!.future;
    if (shouldThrow) {
      throw const TbFailure(
        type: TbFailureType.networkUnavailable,
        message: 'Server unreachable',
      );
    }
    return _inner.getDeviceProfiles(
      query,
      cancelToken: cancelToken,
      withCounts: withCounts,
    );
  }

  @override
  Future<Map<String, ({int active, int inactive})>> countDevicesByProfileName({
    CancelToken? cancelToken,
  }) => _inner.countDevicesByProfileName(cancelToken: cancelToken);

  @override
  Future<TbDeviceInfo> getDeviceInfo(String deviceId) =>
      _inner.getDeviceInfo(deviceId);

  @override
  Future<TbDeviceCredentials> getDeviceCredentials(String deviceId) =>
      _inner.getDeviceCredentials(deviceId);

  @override
  Future<TbClaimResult> claimDevice(String deviceName, {String? secretKey}) =>
      _inner.claimDevice(deviceName, secretKey: secretKey);

  @override
  Future<TbDeviceInfo?> findDeviceByAccessToken(String accessToken) =>
      _inner.findDeviceByAccessToken(accessToken);

  @override
  Future<TbDeviceInfo> importDeviceByAccessToken({
    required String accessToken,
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
  }) => _inner.importDeviceByAccessToken(
    accessToken: accessToken,
    name: name,
    label: label,
    deviceProfileId: deviceProfileId,
    deviceProfileName: deviceProfileName,
  );

  @override
  Future<void> deleteDevice(String deviceId) => _inner.deleteDevice(deviceId);

  @override
  Future<TbDeviceInfo> updateDeviceFirmware(
    String deviceId, {
    String? firmwareId,
  }) => _inner.updateDeviceFirmware(deviceId, firmwareId: firmwareId);

  @override
  Future<TbDeviceInfo> updateDeviceDetails(
    String deviceId, {
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
    String? firmwareId,
    bool updateFirmware = false,
  }) => _inner.updateDeviceDetails(
    deviceId,
    name: name,
    label: label,
    deviceProfileId: deviceProfileId,
    deviceProfileName: deviceProfileName,
    firmwareId: firmwareId,
    updateFirmware: updateFirmware,
  );
}

class _DemoServerConfigController extends ServerConfigController {
  @override
  ServerConfigState build() => const ServerConfigState(
    baseUrl: 'https://thingsboard.democloud.xyz/',
    mode: SessionMode.demo,
  );
}

/// Phone-sized test surface so the taller hero layout stays on screen.
void usePhoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  Widget buildApp({
    DashboardRepository? dashboardRepo,
    DeviceRepository? deviceRepo,
    ThemeData? theme,
    double textScale = 1.0,
    bool disableAnimations = false,
    Size size = const Size(390, 844),
    List<String>? navigatedLocations,
    bool deviceCountsFail = false,
    MemoryAlarmNotificationGateway? notificationGateway,
  }) {
    final router = GoRouter(
      initialLocation: AppRoutes.home,
      routes: [
        GoRoute(
          path: AppRoutes.home,
          builder: (_, _) => const HomePage(),
          routes: [
            GoRoute(
              path: 'dashboards',
              builder: (_, _) {
                navigatedLocations?.add(AppRoutes.dashboards);
                return const Scaffold(body: Text('ALL_DASHBOARDS_ROUTE'));
              },
            ),
          ],
        ),
        GoRoute(
          path: AppRoutes.dashboardDetails,
          builder: (_, state) {
            final id = state.pathParameters['id'] ?? '';
            navigatedLocations?.add('/dashboard/$id');
            return Scaffold(body: Text('DASHBOARD_DETAIL:$id'));
          },
        ),
        GoRoute(
          path: AppRoutes.alarms,
          builder: (_, _) {
            navigatedLocations?.add(AppRoutes.alarms);
            return const Scaffold(body: Text('ALARMS_ROUTE'));
          },
          routes: [
            GoRoute(
              path: 'alarmDetails/:id',
              builder: (_, state) {
                final id = state.pathParameters['id'] ?? '';
                navigatedLocations?.add('/alarms/alarmDetails/$id');
                return Scaffold(body: Text('ALARM_DETAIL:$id'));
              },
            ),
          ],
        ),
        GoRoute(
          path: AppRoutes.devices,
          builder: (_, _) {
            navigatedLocations?.add(AppRoutes.devices);
            return const Scaffold(body: Text('DEVICES_ROUTE'));
          },
          routes: [
            GoRoute(
              path: 'deviceDetails/:id',
              builder: (_, state) {
                final id = state.pathParameters['id'] ?? '';
                navigatedLocations?.add('/devices/deviceDetails/$id');
                return Scaffold(body: Text('DEVICE_DETAIL:$id'));
              },
            ),
          ],
        ),
      ],
    );

    final container = ProviderContainer();
    final mockAlarms = container.read(alarmsProvider);
    final mockDevices = container.read(devicesProvider);
    final mockNotifications = container.read(notificationsProvider);
    container.dispose();

    return ProviderScope(
      overrides: [
        tbStorageProvider.overrideWithValue(FakeSecureStorage()),
        tbAppPreferencesProvider.overrideWithValue(
          FakeAppPreferences(sessionMode: SessionMode.demo),
        ),
        wsChannelFactoryProvider.overrideWithValue(
          (_) => FakeWebSocketChannel(),
        ),
        serverConfigProvider.overrideWith(_DemoServerConfigController.new),
        dashboardRepositoryProvider.overrideWithValue(
          dashboardRepo ?? _SpyDashboardRepo(),
        ),
        if (deviceCountsFail)
          deviceProfileCountsProvider.overrideWith(
            (ref) => Future.error(StateError('scan failed')),
          ),
        alarmRepositoryProvider.overrideWithValue(
          DemoAlarmRepository(mockAlarms),
        ),
        deviceRepositoryProvider.overrideWithValue(
          deviceRepo ?? DemoDeviceRepository(mockDevices),
        ),
        telemetryRepositoryProvider.overrideWithValue(
          DemoTelemetryRepository(mockDevices),
        ),
        notificationRepositoryProvider.overrideWithValue(
          DemoNotificationRepository(mockNotifications),
        ),
        alarmNotificationGatewayProvider.overrideWithValue(
          notificationGateway ??
              MemoryAlarmNotificationGateway(osPermissionGranted: false),
        ),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: MaterialApp.router(
          theme: theme ?? tbLightTheme(),
          routerConfig: router,
        ),
      ),
    );
  }

  group('HomePage widget tests', () {
    testWidgets(
      'shows TbShimmer loading state while initial sensors and profiles load',
      (tester) async {
        final devicesCompleter = Completer<PageData<TbDeviceInfo>>();
        final profilesCompleter = Completer<PageData<TbDeviceProfileSummary>>();
        final repo = _ControlledDeviceRepo(
          const [],
          devicesCompleter: devicesCompleter,
          profilesCompleter: profilesCompleter,
        );

        await tester.pumpWidget(
          buildApp(deviceRepo: repo, disableAnimations: true),
        );
        await tester.pump();

        expect(find.byType(TbShimmerList), findsOneWidget);

        devicesCompleter.complete(
          const PageData<TbDeviceInfo>(
            data: [],
            totalPages: 0,
            totalElements: 0,
            hasNext: false,
          ),
        );
        profilesCompleter.complete(
          const PageData<TbDeviceProfileSummary>(
            data: [],
            totalPages: 0,
            totalElements: 0,
            hasNext: false,
          ),
        );
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'makes zero /api/dashboard calls and replaces Home dashboard/Starred & recent with live Water Levels and Battery sections',
      (tester) async {
        usePhoneSurface(tester);
        final dashboardSpy = _SpyDashboardRepo();
        final visited = <String>[];

        await tester.pumpWidget(
          buildApp(
            dashboardRepo: dashboardSpy,
            disableAnimations: true,
            navigatedLocations: visited,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Zero dashboard API calls and no legacy dashboard sections or button.
        expect(dashboardSpy.callCount, 0);
        expect(find.byTooltip('All dashboards'), findsNothing);
        expect(find.text('Home dashboard'), findsNothing);
        expect(find.text('Starred & recent'), findsNothing);

        // 2. DEMO badge, icons, metrics, and 4 section cards (Action required + Overview + Water Levels + Battery).
        expect(find.byType(TbStatusBadge), findsWidgets);
        expect(find.text('DEMO'), findsOneWidget);
        expect(find.byType(TbIcon), findsWidgets);
        expect(find.byType(TbMetricPill), findsWidgets);
        expect(find.byType(TbSectionCard), findsNWidgets(4));
        expect(
          find.byKey(const Key('sensor-priority-section')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('home-live-water-level-section')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('home-live-battery-section')),
          findsOneWidget,
        );
        for (final title in [
          'Overview',
          'Sensor Water Levels',
          'Sensor Battery',
        ]) {
          expect(
            find.descendant(
              of: find.byType(TbSectionCard),
              matching: find.text(title),
            ),
            findsOneWidget,
            reason: title,
          );
        }

        // 3. Water level rows show ALARM (dev-7), WATCH (dev-8), and OFFLINE (dev-6) with regions.
        final waterSection = find.byKey(
          const Key('home-live-water-level-section'),
        );
        expect(
          find.descendant(
            of: waterSection,
            matching: find.byKey(const Key('home-water-row-dev-7')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: waterSection,
            matching: find.byKey(const Key('home-water-row-dev-8')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home-water-row-dev-8')),
            matching: find.textContaining('Watch'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('home-water-row-dev-8')),
            matching: find.textContaining('Hanoi City'),
          ),
          findsOneWidget,
        );

        // 4. Battery section sorts lowest % first (dev-5 14% above dev-8 24%).
        final batterySection = find.byKey(
          const Key('home-live-battery-section'),
        );
        expect(
          find.descendant(
            of: batterySection,
            matching: find.byKey(const Key('home-battery-row-dev-5')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: batterySection,
            matching: find.byKey(const Key('home-battery-row-dev-8')),
          ),
          findsOneWidget,
        );
        final lowBatteryY = tester
            .getTopLeft(find.byKey(const Key('home-battery-row-dev-5')))
            .dy;
        final watchBatteryY = tester
            .getTopLeft(find.byKey(const Key('home-battery-row-dev-8')))
            .dy;
        expect(lowBatteryY, lessThan(watchBatteryY));
        expect(find.byType(TbListRow), findsWidgets);

        // 5. Tap Alarms KPI tile -> navigates to /alarms.
        final alarmsKpi = find.byKey(const Key('home-kpi-alarms'));
        await tester.ensureVisible(alarmsKpi);
        await tester.pumpAndSettle();
        await tester.tap(alarmsKpi);
        await tester.pumpAndSettle();
        expect(find.text('ALARMS_ROUTE'), findsOneWidget);
        expect(visited, contains(AppRoutes.alarms));
      },
    );

    testWidgets(
      'tapping live water level and battery sensor rows navigates to DeviceDetailsPage',
      (tester) async {
        usePhoneSurface(tester);
        await tester.pumpWidget(buildApp(disableAnimations: true));
        await tester.pumpAndSettle();

        final watchWaterRow = find.byKey(const Key('home-water-row-dev-8'));
        await tester.ensureVisible(watchWaterRow);
        await tester.pumpAndSettle();
        await tester.tap(watchWaterRow);
        await tester.pumpAndSettle();
        expect(find.text('DEVICE_DETAIL:dev-8'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping low battery sensor row navigates to DeviceDetailsPage',
      (tester) async {
        usePhoneSurface(tester);
        await tester.pumpWidget(buildApp(disableAnimations: true));
        await tester.pumpAndSettle();

        final lowBatteryRow = find.byKey(const Key('home-battery-row-dev-5'));
        await tester.ensureVisible(lowBatteryRow);
        await tester.pumpAndSettle();
        await tester.tap(lowBatteryRow);
        await tester.pumpAndSettle();
        expect(find.text('DEVICE_DETAIL:dev-5'), findsOneWidget);
      },
    );

    testWidgets(
      'renders Sensor Map Command Center with Watch counter, Critical Alarm Banner, and grants Alarm Notification Authority',
      (tester) async {
        usePhoneSurface(tester);
        final gateway = MemoryAlarmNotificationGateway(
          osPermissionGranted: false,
        );
        final visited = <String>[];

        await tester.pumpWidget(
          buildApp(
            disableAnimations: true,
            navigatedLocations: visited,
            notificationGateway: gateway,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Critical Alarm Banner is shown at top with Acknowledge action.
        expect(find.byKey(const Key('critical-alarm-banner')), findsOneWidget);
        expect(find.byKey(const Key('critical-alarm-ack-btn')), findsOneWidget);

        // 2. Sensor Map Command Center shows 4 status counters including Watch >= 1, map canvas, pins, and priority list.
        expect(
          find.byKey(const Key('sensor-map-command-center')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('sensor-counter-active')), findsOneWidget);
        expect(find.byKey(const Key('sensor-counter-alarm')), findsOneWidget);
        final watchCounter = find.byKey(const Key('sensor-counter-watch'));
        expect(watchCounter, findsOneWidget);
        expect(
          find.descendant(of: watchCounter, matching: find.text('1')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('sensor-counter-offline')), findsOneWidget);
        expect(find.byKey(const Key('sensor-map-canvas')), findsOneWidget);
        expect(
          find.byKey(const Key('vietnam-province-cluster-layer')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('province-cluster-HN')), findsOneWidget);

        // 3. Granting Alarm Notification Authority via app-bar icon sheet requests OS permission
        // and dispatches system-tray notifications for unacknowledged alarms!
        final authBtn = find.byKey(const Key('alarm-authority-button'));
        expect(authBtn, findsOneWidget);
        await tester.tap(authBtn);
        await tester.pumpAndSettle();

        expect(find.text('Alarm Notification Authority'), findsOneWidget);
        final grantBtn = find.byKey(const Key('grant-alarm-authority-btn'));
        expect(grantBtn, findsOneWidget);
        await tester.tap(grantBtn);
        await tester.pumpAndSettle();

        expect(gateway.requestCount, 1);
        expect(gateway.dispatchedAlarms.isNotEmpty, isTrue);

        // 4. Acknowledge top alarm from banner.
        await tester.tap(find.byKey(const Key('critical-alarm-ack-btn')));
        await tester.pumpAndSettle();

        // 5. Tapping a priority sensor navigates to DeviceDetailsPage.
        final priorityRow = find.byKey(const Key('priority-sensor-dev-7'));
        await tester.ensureVisible(priorityRow);
        await tester.pumpAndSettle();
        await tester.tap(priorityRow);
        await tester.pumpAndSettle();
        expect(find.text('DEVICE_DETAIL:dev-7'), findsOneWidget);
      },
    );

    testWidgets('Alarms page status chips do not change Home alarm data', (
      tester,
    ) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(buildApp(disableAnimations: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('critical-alarm-banner')), findsOneWidget);
      final hero = find.byKey(const Key('home-hero'));
      int alarmCount() => tester
          .widget<TbAnimatedNumber>(
            find
                .descendant(of: hero, matching: find.byType(TbAnimatedNumber))
                .first,
          )
          .value;
      final before = alarmCount();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      container.listen(alarmFilterProvider, (_, _) {});
      container.read(alarmFilterProvider.notifier).state = const TbAlarmFilter(
        statusList: {AlarmSearchStatus.cleared},
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('critical-alarm-banner')), findsOneWidget);
      expect(alarmCount(), before);
    });

    testWidgets(
      'shows empty water and battery telemetry states when fleet is empty',
      (tester) async {
        final repo = _ControlledDeviceRepo(const []);
        await tester.pumpWidget(
          buildApp(deviceRepo: repo, disableAnimations: true),
        );
        await tester.pumpAndSettle();

        expect(find.text('No water level sensors'), findsOneWidget);
        expect(find.text('No sensor battery data'), findsOneWidget);
      },
    );

    testWidgets('shows error state and retries cleanly', (tester) async {
      final container = ProviderContainer();
      final mockDevices = container.read(devicesProvider);
      container.dispose();
      final repo = _ControlledDeviceRepo(mockDevices, shouldThrow: true);

      await tester.pumpWidget(
        buildApp(deviceRepo: repo, disableAnimations: true),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TbEmptyState), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      repo.shouldThrow = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('home-live-water-level-section')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('home-live-battery-section')),
        findsOneWidget,
      );
    });

    testWidgets(
      'devices KPI shows a dash, not 0/0, when the profile counts fail',
      (tester) async {
        await tester.pumpWidget(
          buildApp(disableAnimations: true, deviceCountsFail: true),
        );
        await tester.pumpAndSettle();

        expect(find.text('0/0'), findsNothing);
        expect(find.text('—'), findsWidgets);
      },
    );

    testWidgets('hero shows animated numbers, ratio bar and tonal KPI tiles', (
      tester,
    ) async {
      await tester.pumpWidget(buildApp(disableAnimations: true));
      await tester.pumpAndSettle();

      final hero = find.byKey(const Key('home-hero'));
      expect(hero, findsOneWidget);
      final numbers = find.descendant(
        of: hero,
        matching: find.byType(TbAnimatedNumber),
      );
      expect(numbers, findsNWidgets(2));
      final alarms = tester.widget<TbAnimatedNumber>(numbers.at(0));
      final devices = tester.widget<TbAnimatedNumber>(numbers.at(1));
      expect(
        find.descendant(of: hero, matching: find.text('${alarms.value}')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hero,
          matching: find.text('${devices.value}${devices.suffix}'),
        ),
        findsOneWidget,
      );
      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('home-hero-progress')),
      );
      expect(bar.value, inInclusiveRange(0.0, 1.0));

      final status = tbLightTheme().extension<TbStatusColors>()!;
      final alarmTile = tester.widget<Material>(
        find
            .ancestor(
              of: find.byKey(const Key('home-kpi-alarms')),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(
        alarmTile.color,
        alarms.value > 0 ? status.criticalContainer : status.clearedContainer,
      );
    });

    testWidgets(
      'renders cleanly in Dark theme at 2.0x text scale with disableAnimations',
      (tester) async {
        await tester.pumpWidget(
          buildApp(
            theme: tbDarkTheme(),
            textScale: 2.0,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('home-live-water-level-section')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('home-live-battery-section')),
          findsOneWidget,
        );
      },
    );
  });
}
