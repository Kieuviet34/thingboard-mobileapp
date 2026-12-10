import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';

/// Supported application languages (`Tiếng Việt` default, `English`).
enum AppLanguage {
  en('en', 'en_US', 'English'),
  vi('vi', 'vi_VN', 'Tiếng Việt');

  const AppLanguage(this.code, this.tbWireLang, this.displayLabel);

  final String code;
  final String tbWireLang;
  final String displayLabel;

  Locale get locale => Locale(code);

  static AppLanguage fromStorage(String? raw) {
    if (raw == null || raw.isEmpty) return AppLanguage.vi;
    final lower = raw.trim().toLowerCase();
    if (lower.startsWith('en')) return AppLanguage.en;
    return AppLanguage.vi;
  }
}

/// Reactive app language notifier (synced with [TbAppPreferences]).
/// Defaults to Vietnamese (`AppLanguage.vi`) on launch.
class AppLanguageNotifier extends Notifier<AppLanguage> {
  @override
  AppLanguage build() => AppLanguage.vi;

  void setLanguage(AppLanguage language) {
    state = language;
  }
}

final appLanguageProvider = NotifierProvider<AppLanguageNotifier, AppLanguage>(
  AppLanguageNotifier.new,
);

/// Minimal-text IoT localizations (`Tiếng Việt` & `English`).
///
/// Falls back cleanly to [TbStrings.en] when a standalone test pumps a widget
/// without [TbStrings.delegate] registered in `MaterialApp`.
@immutable
class TbStrings {
  const TbStrings._(this.language);

  final AppLanguage language;

  static const TbStrings en = TbStrings._(AppLanguage.en);
  static const TbStrings vi = TbStrings._(AppLanguage.vi);

  static const LocalizationsDelegate<TbStrings> delegate =
      _TbStringsLocalizationsDelegate();

  static const List<Locale> supportedLocales = <Locale>[
    Locale('vi'),
    Locale('en'),
  ];

  static TbStrings of(BuildContext context) {
    return Localizations.of<TbStrings>(context, TbStrings) ?? en;
  }

  bool get isVi => language == AppLanguage.vi;

  /// Selects [vi] when Vietnamese is active, otherwise [en].
  String tr(String vi, String en) => isVi ? vi : en;

  // Navigation
  String get navHome => isVi ? 'Trang chủ' : 'Home';
  String get navAlarms => isVi ? 'Cảnh báo' : 'Alarms';
  String get navDevices => isVi ? 'Thiết bị' : 'Devices';
  String get navOta => 'OTA';
  String get navMore => isVi ? 'Thêm' : 'More';

  // Common badges & actions
  String get liveBadge => isVi ? 'TRỰC TIẾP' : 'LIVE';
  String get offlineBadge => isVi ? 'NGOẠI TUYẾN' : 'OFFLINE';
  String get demoBadge => 'DEMO';
  String get onlineLabel => isVi ? 'Trực tuyến' : 'Online';
  String get offlineLabel => isVi ? 'Ngoại tuyến' : 'Offline';
  String get allLabel => isVi ? 'Tất cả' : 'All';
  String get all => allLabel;
  String get nameLabel => isVi ? 'Tên' : 'Name';
  String get refresh => isVi ? 'Làm mới' : 'Refresh';
  String get retry => isVi ? 'Thử lại' : 'Retry';
  String get cancel => isVi ? 'Hủy' : 'Cancel';
  String get confirm => isVi ? 'Xác nhận' : 'Confirm';
  String get save => isVi ? 'Lưu' : 'Save';
  String get edit => isVi ? 'Sửa' : 'Edit';
  String get delete => isVi ? 'Xóa' : 'Delete';
  String get close => isVi ? 'Đóng' : 'Close';
  String get copy => isVi ? 'Sao chép' : 'Copy';
  String get reset => isVi ? 'Đặt lại' : 'Reset';
  String get clearFilters => isVi ? 'Xóa bộ lọc' : 'Clear filters';
  String get closeSearch => isVi ? 'Đóng tìm kiếm' : 'Close search';
  String get accessRestricted => isVi ? 'Hạn chế quyền' : 'Access Restricted';
  String get failedToLoad => isVi ? 'Không tải được' : 'Failed to load';

  // Home & Dashboards
  String get allDashboards =>
      isVi ? 'Tất cả bảng điều khiển' : 'All dashboards';
  String get dashboardsTitle => isVi ? 'Bảng điều khiển' : 'Dashboards';
  String get searchDashboards =>
      isVi ? 'Tìm bảng điều khiển' : 'Search dashboards';
  String get homeDashboard => isVi ? 'Bảng điều khiển chính' : 'Home dashboard';
  String get seeAll => isVi ? 'Xem hết' : 'See all';
  String get starredAndRecent =>
      isVi ? 'Gắn sao & gần đây' : 'Starred & recent';
  String get noDashboards =>
      isVi ? 'Không có bảng điều khiển' : 'No dashboards';
  String get noStarredDashboards =>
      isVi ? 'Chưa gắn sao bảng điều khiển' : 'No starred dashboards';
  String get noDashboardPermission => isVi
      ? 'Bạn không có quyền xem bảng điều khiển.'
      : 'You do not have permission to view dashboards.';
  String get starredLabel => isVi ? 'Gắn sao' : 'Starred';
  String get mapLabel => isVi ? 'Bản đồ' : 'Map';
  String get liveMap => isVi ? 'Bản đồ trực tiếp' : 'Live Map';
  String get activeAlarmsKpi => isVi ? 'Cảnh báo' : 'Alarms';
  String get totalLabel => isVi ? 'Tổng' : 'Total';
  String get streamLabel => isVi ? 'Luồng' : 'Stream';

  // Alarms & Critical Banner
  String get alarmsTitle => isVi ? 'Cảnh báo' : 'Alarms';
  String get searchAlarms => isVi ? 'Tìm cảnh báo' : 'Search alarms';
  String get ackShort => isVi ? 'Xác nhận' : 'Ack';
  String get acknowledge => isVi ? 'Xác nhận' : 'Acknowledge';
  String get clearShort => isVi ? 'Xóa' : 'Clear';
  String get alarmAcknowledged =>
      isVi ? 'Đã xác nhận cảnh báo' : 'Alarm acknowledged';
  String get alarmCleared => isVi ? 'Đã xóa cảnh báo' : 'Alarm cleared';
  String get couldNotAckAlarm =>
      isVi ? 'Không thể xác nhận cảnh báo' : 'Could not acknowledge alarm';
  String get noAlarms => isVi ? 'Không có cảnh báo' : 'No alarms';
  String get allSystemsNominal =>
      isVi ? 'Hệ thống ổn định' : 'All systems nominal';
  String get adjustFiltersToSeeAlarms =>
      isVi ? 'Đổi bộ lọc để xem cảnh báo' : 'Adjust filters to see alarms';
  String get failedToLoadAlarms =>
      isVi ? 'Không tải được cảnh báo' : 'Failed to load alarms';
  String get noAlarmPermission => isVi
      ? 'Bạn không có quyền xem cảnh báo.'
      : 'You do not have permission to view alarms.';
  String get retryLoadingMore => isVi ? 'Thử tải thêm' : 'Retry loading more';

  String alarmAlertHeadline(String originator, String type) =>
      isVi ? 'CẢNH BÁO: $originator ($type)' : 'ALERT: $originator ($type)';

  String statusChipLabel(AlarmSearchStatus status) => switch (status) {
    AlarmSearchStatus.any => isVi ? 'Tất cả' : 'All',
    AlarmSearchStatus.active => isVi ? 'Đang bật' : 'Active',
    AlarmSearchStatus.cleared => isVi ? 'Đã xóa' : 'Cleared',
    AlarmSearchStatus.ack => isVi ? 'Đã xác nhận' : 'Acknowledged',
    AlarmSearchStatus.unack => isVi ? 'Chưa xác nhận' : 'Unacknowledged',
  };

  String severityChipLabel(AlarmSeverity severity) => switch (severity) {
    AlarmSeverity.critical => isVi ? 'Nghiêm trọng' : 'Critical',
    AlarmSeverity.major => isVi ? 'Cao' : 'Major',
    AlarmSeverity.minor => isVi ? 'Nhỏ' : 'Minor',
    AlarmSeverity.warning => isVi ? 'Cảnh báo' : 'Warning',
    AlarmSeverity.indeterminate => isVi ? 'Chưa rõ' : 'Indeterminate',
  };

  // Devices, Assets, OTA & SmartFlood Config
  String get devicesTitle => isVi ? 'Thiết bị' : 'Devices';
  String get allDevices => isVi ? 'Tất cả thiết bị' : 'All devices';
  String get searchDevices => isVi ? 'Tìm thiết bị' : 'Search devices';
  String get configSectionTitle => isVi ? 'Cấu hình' : 'Config';
  String get telemetrySectionTitle => isVi ? 'Đo lường' : 'Telemetry';
  String get telemetry => telemetrySectionTitle;
  String get attributesSectionTitle => isVi ? 'Thuộc tính' : 'Attributes';
  String get attributes => attributesSectionTitle;
  String get relations => isVi ? 'Quan hệ' : 'Relations';
  String get otaPackages => isVi ? 'Gói OTA' : 'OTA Packages';
  String get firmwareSectionTitle => 'Firmware';
  String get rpcSectionTitle => 'RPC';
  String get historySectionTitle => isVi ? 'Lịch sử' : 'History';
  String get infoSectionTitle => isVi ? 'Thông tin' : 'Info';
  String get rebootDevice => isVi ? 'Khởi động lại thiết bị' : 'Reboot device';
  String get editDeviceInfo =>
      isVi ? 'Sửa thông tin thiết bị' : 'Edit device info';

  // More & Profile / Settings
  String get entitiesTitle => isVi ? 'Thực thể' : 'Entities';
  String get accountTitle => isVi ? 'Tài khoản' : 'Account';
  String get tenantsTitle => isVi ? 'Thuê bao' : 'Tenants';
  String get tenantTitle => isVi ? 'Không gian thuê bao' : 'Tenant';
  String get tenantsMeta => isVi ? 'Thuê bao & cấu hình' : 'Tenants & profiles';
  String get tenantMeta =>
      isVi ? 'Không gian, khung nhìn & biên' : 'Workspace, views & edges';
  String get customersTitle => isVi ? 'Khách hàng' : 'Customers';
  String get customersMeta =>
      isVi ? 'Tổ chức & liên hệ' : 'Organizations & contacts';
  String get assetsTitle => isVi ? 'Tài sản' : 'Assets';
  String get assetsMeta =>
      isVi ? 'Khu vực, dữ liệu & quan hệ' : 'Sites, telemetry & relations';
  String get auditLogsTitle => isVi ? 'Nhật ký hệ thống' : 'Audit Logs';
  String get auditLogsMeta =>
      isVi ? 'Dòng thời gian hoạt động' : 'Activity timeline';
  String get notificationsTitle => isVi ? 'Thông báo' : 'Notifications';
  String get notificationsMeta =>
      isVi ? 'Hộp thư & cảnh báo' : 'Inbox & alerts';
  String unreadCountMeta(int count) =>
      isVi ? '$count chưa đọc' : '$count unread';

  String get profileAndSettings =>
      isVi ? 'Hồ sơ & Cài đặt' : 'Profile & Settings';
  String get profileSettingsMeta =>
      isVi ? 'Giao diện, ngôn ngữ & máy chủ' : 'Theme, password & server';
  String get failedToLoadProfile =>
      isVi ? 'Không tải được hồ sơ' : 'Failed to load profile';
  String get securityAndAccount =>
      isVi ? 'Bảo mật & Tài khoản' : 'Security & Account';
  String get changePassword => isVi ? 'Đổi mật khẩu' : 'Change Password';
  String get changePasswordSubtitle => isVi
      ? 'Cập nhật mật khẩu theo chính sách'
      : 'Update credentials with password policy';
  String get userAuthority => isVi ? 'Quyền người dùng' : 'User Authority';
  String get themeModeTitle => isVi ? 'Giao diện' : 'Theme Mode';
  String get themeSystem => isVi ? 'Hệ thống' : 'System';
  String get themeLight => isVi ? 'Sáng' : 'Light';
  String get themeDark => isVi ? 'Tối' : 'Dark';
  String get languageTitle => isVi ? 'Ngôn ngữ' : 'Language';
  String get displayTitle => isVi ? 'Hiển thị' : 'Display';
  String get displayNames => isVi ? 'Tên hiển thị' : 'Display names';
  String get displayNamesSubtitle =>
      isVi ? 'Đổi tên khóa đo lường' : 'Rename telemetry keys';
  String get mapProviderAndApi => isVi ? 'Bản đồ & API' : 'Map Provider & API';
  String get serverAndConnectivity =>
      isVi ? 'Máy chủ & Kết nối' : 'Server & Connectivity';
  String get thingsboardServer =>
      isVi ? 'Máy chủ ThingsBoard' : 'ThingsBoard Server';
  String get sessionModeTitle => isVi ? 'Chế độ phiên' : 'Session Mode';
  String get demoModeSubtitle => isVi
      ? 'Chế độ Demo (Dữ liệu mẫu ngoại tuyến)'
      : 'Demo Mode (Offline Mock Data)';
  String get liveModeSubtitle => isVi
      ? 'Chế độ Trực tiếp (Kết nối máy chủ)'
      : 'Live Mode (Connected to Server)';
  String get networkInspectorTitle =>
      isVi ? 'Kiểm tra Mạng & Dữ liệu' : 'Network & Data Inspector';
  String get networkInspectorSubtitle => isVi
      ? 'Xem gói tin REST / WS đi & đến'
      : 'Inspect outgoing & incoming REST / WS payloads';
  String get alarmNotificationChannels =>
      isVi ? 'Kênh thông báo cảnh báo' : 'Alarm Notification Channels';
  String get inAppWebAlerts =>
      isVi ? 'Cảnh báo trong ứng dụng' : 'In-App Web Alerts';
  String get mobilePushNotifications =>
      isVi ? 'Thông báo đẩy di động' : 'Mobile Push Notifications';
  String get emailAlerts => isVi ? 'Cảnh báo qua Email' : 'Email Alerts';
  String get logOut => isVi ? 'Đăng xuất' : 'Log out';
  String get logOutQuestion => isVi ? 'Đăng xuất?' : 'Log out?';
  String get endActiveSession => isVi
      ? 'Kết thúc phiên ThingsBoard hiện tại.'
      : 'End the active ThingsBoard session.';
  String get editProfile => isVi ? 'Sửa hồ sơ' : 'Edit Profile';
  String get editProfileTooltip => isVi ? 'Sửa hồ sơ' : 'Edit profile';
  String get firstName => isVi ? 'Tên' : 'First Name';
  String get lastName => isVi ? 'Họ' : 'Last Name';
  String get phone => isVi ? 'Số điện thoại' : 'Phone';
  String get saveProfile => isVi ? 'Lưu hồ sơ' : 'Save Profile';
  String get switchServerUrl =>
      isVi ? 'Đổi địa chỉ máy chủ' : 'Switch Server URL';
  String get switchServerDesc => isVi
      ? 'Đổi máy chủ sẽ xóa phiên hiện tại và kết nối lại.'
      : 'Switching server clears active tokens and resets connections.';
  String get serverBaseUrlLabel => isVi ? 'Địa chỉ máy chủ' : 'Server Base URL';
  String get switchLabel => isVi ? 'Chuyển' : 'Switch';
  String get enterDemoModeQuestion =>
      isVi ? 'Vào Chế độ Demo?' : 'Enter Demo Mode?';
  String get exitDemoModeQuestion =>
      isVi ? 'Thoát Chế độ Demo?' : 'Exit Demo Mode?';
  String get enterDemoModeDesc => isVi
      ? 'Chế độ Demo dùng dữ liệu mẫu ngoại tuyến. Phiên trực tiếp sẽ được xóa.'
      : 'Demo mode uses offline sample data. Active live tokens will be cleared.';
  String get exitDemoModeDesc => isVi
      ? 'Chuyển sang Chế độ Trực tiếp kết nối tới máy chủ và yêu cầu đăng nhập.'
      : 'Switching to Live mode connects to the server and requires sign-in.';

  // Login
  String get signIn => isVi ? 'Đăng nhập' : 'Sign in';
  String get emailLabel => 'Email';
  String get passwordLabel => isVi ? 'Mật khẩu' : 'Password';
  String get tryDemoMode => isVi ? 'Dùng thử Demo' : 'Try Demo Mode';
}

class _TbStringsLocalizationsDelegate extends LocalizationsDelegate<TbStrings> {
  const _TbStringsLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'vi';

  @override
  Future<TbStrings> load(Locale locale) {
    final strings = locale.languageCode == 'vi' ? TbStrings.vi : TbStrings.en;
    return SynchronousFuture<TbStrings>(strings);
  }

  @override
  bool shouldReload(_TbStringsLocalizationsDelegate old) => false;
}

extension TbLocalizationsContext on BuildContext {
  TbStrings get l10n => TbStrings.of(this);
}
