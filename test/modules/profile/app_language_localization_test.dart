import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/user_profile_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/notification_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/user_profile_repository.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/notification_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/user_models.dart';
import 'package:thingsboard_democloud_app/modules/profile/profile_settings_page.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';
import '../../helpers/mock_dio_adapter.dart';
import '../../helpers/test_container.dart';

class _FakeUserRepo implements UserProfileRepository {
  TbUserProfile profile = const TbUserProfile(
    id: 'u-vi-1',
    email: 'operator@thingsboard.org',
    authority: Authority.tenantAdmin,
    firstName: 'Minh',
    lastName: 'Nguyen',
  );
  int updateCalls = 0;

  @override
  Future<TbUserProfile> getUserProfile() async => profile;

  @override
  Future<TbUserProfile> updateUserProfile(TbUserProfile updated) async {
    updateCalls++;
    profile = updated;
    return profile;
  }

  @override
  Future<Map<String, dynamic>> getGeneralSettings() async => const {};

  @override
  Future<void> updateGeneralSettings(Map<String, dynamic> settings) async {}

  @override
  Future<LoginResponse> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    return const LoginResponse(token: 'jwt', refreshToken: 'refresh');
  }
}

class _FakeNotifRepo implements NotificationRepository {
  @override
  Future<PageData<TbNotification>> getNotifications(
    PageQuery query, {
    bool unreadOnly = false,
    dynamic cancelToken,
  }) async =>
      const PageData(data: [], totalPages: 1, totalElements: 0, hasNext: false);

  @override
  Future<int> getUnreadCount() async => 0;

  @override
  Future<void> markAsRead(String notificationId) async {}

  @override
  Future<void> markAllAsRead() async {}

  @override
  Future<void> deleteNotification(String notificationId) async {}

  @override
  Future<TbUserNotificationSettings> getNotificationSettings() async =>
      const TbUserNotificationSettings(prefs: {});

  @override
  Future<TbUserNotificationSettings> saveNotificationSettings(
    TbUserNotificationSettings updated,
  ) async => updated;

  @override
  Future<void> registerMobileSession(String fcmToken) async {}

  @override
  Future<void> removeMobileSession(String fcmToken) async {}
}

class _StubAuth extends AuthController {
  @override
  Future<AuthState> build() async => const AuthUnauthenticated();
}

void main() {
  group('Vietnamese (Tiếng Việt) Localization & Persistence', () {
    testWidgets(
      'ProfileSettingsPage defaults to Tiếng Việt and SegmentedButton switches between English and Tiếng Việt while persisting preference',
      (tester) async {
        final prefs = FakeAppPreferences();
        final userRepo = _FakeUserRepo();
        final notifRepo = _FakeNotifRepo();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbStorageProvider.overrideWithValue(FakeSecureStorage()),
              tbAppPreferencesProvider.overrideWithValue(prefs),
              tbHttpClientAdapterProvider.overrideWithValue(MockDioAdapter()),
              wsChannelFactoryProvider.overrideWithValue(
                (_) => FakeWebSocketChannel(),
              ),
              userProfileRepositoryProvider.overrideWithValue(userRepo),
              notificationRepositoryProvider.overrideWithValue(notifRepo),
              authProvider.overrideWith(_StubAuth.new),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                final lang = ref.watch(appLanguageProvider);
                return MaterialApp(
                  theme: tbLightTheme(),
                  locale: lang.locale,
                  supportedLocales: TbStrings.supportedLocales,
                  localizationsDelegates: const [
                    TbStrings.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  builder: (ctx, child) => MediaQuery(
                    data: MediaQuery.of(ctx).copyWith(
                      size: const Size(390, 844),
                      disableAnimations: true,
                    ),
                    child: child!,
                  ),
                  home: const ProfileSettingsPage(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Default startup language is Vietnamese (Tiếng Việt)
        expect(find.text('Hồ sơ & Cài đặt'), findsOneWidget);
        expect(find.text('Ngôn ngữ'), findsOneWidget);
        expect(find.text('Giao diện'), findsOneWidget);

        // Switch to English
        final langSegments = find.byKey(const Key('app_language_segments'));
        await tester.scrollUntilVisible(langSegments, 200);
        await tester.tap(find.text('English'));
        await tester.pumpAndSettle();

        expect(find.text('Profile & Settings'), findsOneWidget);
        expect(find.text('Language'), findsOneWidget);
        expect(await prefs.getAppLanguage(), 'en');
        expect(userRepo.updateCalls, 1);
        expect(userRepo.profile.language, 'en_US');

        // Switch back to Tiếng Việt
        await tester.tap(find.text('Tiếng Việt'));
        await tester.pumpAndSettle();

        expect(find.text('Hồ sơ & Cài đặt'), findsOneWidget);
        expect(find.text('Ngôn ngữ'), findsOneWidget);
        expect(await prefs.getAppLanguage(), 'vi');
        expect(userRepo.updateCalls, 2);
        expect(userRepo.profile.language, 'vi_VN');
        expect(
          (userRepo.profile.toUserPayload()['additionalInfo']
              as Map<String, dynamic>)['lang'],
          'vi_VN',
        );
      },
    );

    test(
      'ServerConfigController.initialize defaults to vi when unset and restores persisted en language',
      () async {
        final unsetPrefs = FakeAppPreferences();
        final defaultContainer = createTestContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(FakeSecureStorage()),
            tbAppPreferencesProvider.overrideWithValue(unsetPrefs),
            tbHttpClientAdapterProvider.overrideWithValue(MockDioAdapter()),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
          ],
        );
        await defaultContainer.read(serverConfigProvider.notifier).initialize();
        expect(defaultContainer.read(appLanguageProvider), AppLanguage.vi);

        final enPrefs = FakeAppPreferences();
        await enPrefs.setAppLanguage('en');
        final enContainer = createTestContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(FakeSecureStorage()),
            tbAppPreferencesProvider.overrideWithValue(enPrefs),
            tbHttpClientAdapterProvider.overrideWithValue(MockDioAdapter()),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
          ],
        );
        await enContainer.read(serverConfigProvider.notifier).initialize();
        expect(enContainer.read(appLanguageProvider), AppLanguage.en);
      },
    );

    testWidgets(
      'TbStatusBadge localizes ONLINE, OFFLINE, and LIVE labels in Tiếng Việt by default',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: Consumer(
              builder: (context, ref, _) {
                final lang = ref.watch(appLanguageProvider);
                return MaterialApp(
                  theme: tbLightTheme(),
                  locale: lang.locale,
                  supportedLocales: TbStrings.supportedLocales,
                  localizationsDelegates: const [
                    TbStrings.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  builder: (ctx, child) => MediaQuery(
                    data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: Column(
                      children: [
                        TbStatusBadge.online(true),
                        TbStatusBadge.online(false),
                        const TbStatusBadge(
                          label: 'LIVE',
                          icon: TbIconKind.livePulse,
                          tone: TbStatusTone.online,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('TRỰC TUYẾN'), findsOneWidget);
        expect(find.text('NGOẠI TUYẾN'), findsOneWidget);
        expect(find.text('TRỰC TIẾP'), findsOneWidget);
      },
    );

    test(
      'TbStrings.vi provides Vietnamese labels across core navigation and device config',
      () {
        const vi = TbStrings.vi;
        expect(vi.isVi, isTrue);
        expect(vi.navHome, 'Trang chủ');
        expect(vi.navAlarms, 'Cảnh báo');
        expect(vi.navDevices, 'Thiết bị');
        expect(vi.navMore, 'Thêm');
        expect(vi.configSectionTitle, 'Cấu hình');
        expect(vi.rebootDevice, 'Khởi động lại thiết bị');
        expect(vi.editDeviceInfo, 'Sửa thông tin thiết bị');
        expect(vi.otaPackages, 'Gói OTA');
        expect(vi.tr('Xin chào', 'Hello'), 'Xin chào');
        expect(TbStrings.en.tr('Xin chào', 'Hello'), 'Hello');
      },
    );
  });
}
