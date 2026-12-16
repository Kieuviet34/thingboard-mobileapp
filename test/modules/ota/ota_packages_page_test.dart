import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/ota_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/alarm_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/ota_repository.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';
import 'package:thingsboard_democloud_app/modules/main/navigation_page.dart';
import 'package:thingsboard_democloud_app/modules/ota/ota_packages_page.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';

class _ControlledOtaRepo implements OtaRepository {
  _ControlledOtaRepo({List<TbOtaPackageInfo>? initial})
    : items = List<TbOtaPackageInfo>.of(
        initial ??
            const [
              TbOtaPackageInfo(
                id: 'b3e13980-ec8a-11f1-991a-2ba0e9cc8ebb',
                type: OtaPackageType.firmware,
                title: 'Test',
                version: '1.9',
                tag: 'Test 1.9',
                deviceProfileId: 'dp-1',
                createdTime: 1796021589272,
                hasData: true,
                fileName: 'zephyr.signed.bin',
                contentType: 'application/octet-stream',
                checksumAlgorithm: 'SHA256',
                checksum:
                    'c6ae3435e3c8a8bc8629037254f51b3ee2ff8a2317abbfdc043c54ba20579ef6',
                dataSize: 106736,
              ),
              TbOtaPackageInfo(
                id: 'sw-agent-1',
                type: OtaPackageType.software,
                title: 'Edge Agent',
                version: '2.4.0',
                tag: 'Edge Agent 2.4.0',
                deviceProfileId: 'dp-2',
                createdTime: 1794993821002,
                hasData: true,
                fileName: 'edge-agent.tar.gz',
                checksumAlgorithm: 'SHA256',
                checksum: 'abcd1234ef567890abcd1234ef567890',
                dataSize: 412672,
              ),
            ],
      );

  final List<TbOtaPackageInfo> items;
  Completer<PageData<TbOtaPackageInfo>>? completer;
  TbFailure? failureToThrow;
  TbFailure? deleteFailure;

  @override
  Future<PageData<TbOtaPackageInfo>> getOtaPackages(
    PageQuery query, {
    CancelToken? cancelToken,
  }) async {
    if (completer != null) return completer!.future;
    if (failureToThrow != null) throw failureToThrow!;
    final q = query.textSearch?.trim().toLowerCase() ?? '';
    final filtered = items
        .where((pkg) {
          if (q.isEmpty) return true;
          return pkg.title.toLowerCase().contains(q) ||
              pkg.version.toLowerCase().contains(q) ||
              pkg.displayTag.toLowerCase().contains(q) ||
              (pkg.fileName?.toLowerCase().contains(q) ?? false);
        })
        .toList(growable: false);
    return PageData(
      data: filtered,
      totalPages: 1,
      totalElements: filtered.length,
      hasNext: false,
    );
  }

  @override
  Future<List<TbOtaPackageInfo>> getCompatibleOtaPackages({
    required String deviceProfileId,
    required OtaPackageType type,
    String? textSearch,
    CancelToken? cancelToken,
  }) async => items
      .where(
        (p) =>
            p.deviceProfileId == deviceProfileId &&
            p.type == type &&
            p.isUploaded,
      )
      .toList();

  @override
  Future<TbOtaPackageInfo> getOtaPackageInfo(
    String otaPackageId, {
    CancelToken? cancelToken,
  }) async => items.firstWhere((p) => p.id == otaPackageId);

  @override
  Future<void> deleteOtaPackage(String otaPackageId) async {
    if (deleteFailure != null) throw deleteFailure!;
    items.removeWhere((p) => p.id == otaPackageId);
  }
}

class _StubProfilesDeviceRepo implements DeviceRepository {
  @override
  Future<PageData<TbDeviceProfileSummary>> getDeviceProfiles(
    PageQuery query, {
    CancelToken? cancelToken,
    bool withCounts = true,
  }) async {
    return const PageData(
      data: [
        TbDeviceProfileSummary(id: 'dp-1', name: 'Thermostat'),
        TbDeviceProfileSummary(id: 'dp-2', name: 'Energy Meter'),
      ],
      totalPages: 1,
      totalElements: 2,
      hasNext: false,
    );
  }

  @override
  Future<Map<String, ({int active, int inactive})>> countDevicesByProfileName({
    CancelToken? cancelToken,
  }) async => const {};

  @override
  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  }) async =>
      const PageData(data: [], totalPages: 0, totalElements: 0, hasNext: false);

  @override
  Future<TbDeviceInfo> getDeviceInfo(String deviceId) async =>
      throw UnimplementedError();

  @override
  Future<TbDeviceCredentials> getDeviceCredentials(String deviceId) async =>
      throw UnimplementedError();

  @override
  Future<TbClaimResult> claimDevice(
    String deviceName, {
    String? secretKey,
  }) async => throw UnimplementedError();

  @override
  Future<TbDeviceInfo?> findDeviceByAccessToken(String accessToken) async =>
      throw UnimplementedError();

  @override
  Future<TbDeviceInfo> importDeviceByAccessToken({
    required String accessToken,
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
  }) async => throw UnimplementedError();

  @override
  Future<void> deleteDevice(String deviceId) async =>
      throw UnimplementedError();

  @override
  Future<TbDeviceInfo> updateDeviceFirmware(
    String deviceId, {
    String? firmwareId,
  }) async => throw UnimplementedError();

  @override
  Future<TbDeviceInfo> updateDeviceDetails(
    String deviceId, {
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
    String? firmwareId,
    bool updateFirmware = false,
  }) async => throw UnimplementedError();
}

void main() {
  late FakeSecureStorage storage;
  late FakeAppPreferences prefs;
  late _ControlledOtaRepo otaRepo;

  setUp(() {
    storage = FakeSecureStorage();
    prefs = FakeAppPreferences();
    otaRepo = _ControlledOtaRepo();
  });

  Widget buildHarness({
    Key? scopeKey,
    Size size = const Size(390, 844),
    EdgeInsets viewPadding = EdgeInsets.zero,
    bool wrapInNavigationShell = false,
  }) {
    const page = OtaPackagesPage();
    return ProviderScope(
      key: scopeKey,
      overrides: [
        tbStorageProvider.overrideWithValue(storage),
        tbAppPreferencesProvider.overrideWithValue(prefs),
        wsChannelFactoryProvider.overrideWithValue(
          (_) => FakeWebSocketChannel(),
        ),
        otaRepositoryProvider.overrideWithValue(otaRepo),
        deviceRepositoryProvider.overrideWithValue(_StubProfilesDeviceRepo()),
        if (wrapInNavigationShell) ...[
          alarmRepositoryProvider.overrideWithValue(
            DemoAlarmRepository(const []),
          ),
          unreadNotificationsCountProvider.overrideWith(
            (ref) => Stream.value(0),
          ),
        ],
      ],
      child: MaterialApp(
        theme: tbLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: size,
            padding: viewPadding,
            viewPadding: viewPadding,
          ),
          child: child!,
        ),
        home: wrapInNavigationShell ? const NavigationPage(child: page) : page,
      ),
    );
  }

  group('OtaPackagesPage', () {
    testWidgets(
      'renders shimmer while loading, then displays OTA packages with version, size, filename, and profile name',
      (WidgetTester tester) async {
        final loadCompleter = Completer<PageData<TbOtaPackageInfo>>();
        otaRepo.completer = loadCompleter;

        await tester.pumpWidget(buildHarness());
        await tester.pump();
        expect(find.byType(TbShimmerList), findsOneWidget);

        otaRepo.completer = null;
        loadCompleter.complete(
          await otaRepo.getOtaPackages(const PageQuery(page: 0, pageSize: 20)),
        );
        await tester.pumpAndSettle();

        expect(find.text('OTA Packages'), findsOneWidget);
        expect(find.text('Test'), findsOneWidget);
        expect(find.text('v1.9'), findsOneWidget);
        expect(find.textContaining('zephyr.signed.bin'), findsOneWidget);
        expect(find.textContaining('104.2 KB'), findsOneWidget);
        expect(find.textContaining('Thermostat'), findsOneWidget);
        expect(find.text('Edge Agent'), findsOneWidget);
      },
    );

    testWidgets(
      'filters by Firmware / Software chips and searches OTA packages',
      (WidgetTester tester) async {
        await tester.pumpWidget(buildHarness());
        await tester.pumpAndSettle();

        // Filter by Software
        await tester.tap(find.widgetWithText(FilterChip, 'Software'));
        await tester.pumpAndSettle();
        expect(find.text('Edge Agent'), findsOneWidget);
        expect(find.text('Test'), findsNothing);

        // Filter back to All
        await tester.tap(find.widgetWithText(FilterChip, 'All'));
        await tester.pumpAndSettle();
        expect(find.text('Test'), findsOneWidget);
        expect(find.text('Edge Agent'), findsOneWidget);

        // Search
        await tester.tap(find.byTooltip('Search OTA packages'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'zephyr');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        expect(find.text('Test'), findsOneWidget);
        expect(find.text('Edge Agent'), findsNothing);
      },
    );

    testWidgets(
      'opens detail sheet on compact screen, displays SHA256 checksum, and handles package deletion & validation errors',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildHarness());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Test'));
        await tester.pumpAndSettle();

        expect(find.text('Test 1.9'), findsWidgets);
        expect(
          find.textContaining(
            'c6ae3435e3c8a8bc8629037254f51b3ee2ff8a2317abbfdc043c54ba20579ef6',
          ),
          findsOneWidget,
        );

        // 1) Simulate server error when package is referenced by a device
        otaRepo.deleteFailure = const TbFailure(
          type: TbFailureType.validation,
          statusCode: 400,
          message:
              'The OTA package referenced by the device cannot be deleted!',
        );
        await tester.ensureVisible(find.text('Delete package'));
        await tester.tap(find.text('Delete package'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(find.textContaining('referenced by the device'), findsOneWidget);
        expect(otaRepo.items, hasLength(2));

        // 2) Delete succeeds when unassigned
        otaRepo.deleteFailure = null;
        await tester.tap(find.text('Test'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Delete package'));
        await tester.tap(find.text('Delete package'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(find.text('Test'), findsNothing);
        expect(find.text('Edge Agent'), findsOneWidget);
      },
    );

    testWidgets(
      'renders 2-pane master-detail on >= 840dp and clears bottom NavigationBar on mobile shell',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // 1) 2-pane tablet/desktop
        await tester.pumpWidget(
          buildHarness(
            scopeKey: const ValueKey('tablet'),
            size: const Size(1024, 768),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'c6ae3435e3c8a8bc8629037254f51b3ee2ff8a2317abbfdc043c54ba20579ef6',
          ),
          findsOneWidget,
        );

        // 2) Mobile NavigationPage shell bottom scroll clearance
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpWidget(
          buildHarness(
            scopeKey: const ValueKey('mobile'),
            size: const Size(390, 844),
            viewPadding: const EdgeInsets.only(top: 44, bottom: 34),
            wrapInNavigationShell: true,
          ),
        );
        await tester.pumpAndSettle();

        final listView = tester.widget<ListView>(find.byType(ListView));
        final resolvedPadding = listView.padding! as EdgeInsets;
        expect(
          resolvedPadding.bottom,
          greaterThanOrEqualTo(
            DesignTokens.spacing64 +
                DesignTokens.spacing12 +
                34 +
                DesignTokens.spacing16,
          ),
        );
      },
    );

    testWidgets('shows Retry on network failure and Access Restricted on 403', (
      WidgetTester tester,
    ) async {
      otaRepo.failureToThrow = const TbFailure(
        type: TbFailureType.networkUnavailable,
        message: 'Connection lost',
      );
      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      expect(find.text('Failed to load OTA packages'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      otaRepo.failureToThrow = const TbFailure(
        type: TbFailureType.permissionDenied,
        statusCode: 403,
        message: 'Permission denied',
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Access Restricted'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });
  });
}
