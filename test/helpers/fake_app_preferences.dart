import 'package:flutter/material.dart';
import 'package:thingsboard_democloud_app/constants/app_constants.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_app_preferences.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';

/// In-memory [TbAppPreferences] fake for unit and widget tests.
class FakeAppPreferences implements TbAppPreferences {
  FakeAppPreferences({
    this.serverBaseUrl = ThingsboardAppConstants.defaultApiEndpoint,
    this.sessionMode = SessionMode.live,
    this.themeMode = ThemeMode.system,
  });

  String serverBaseUrl;
  SessionMode sessionMode;
  ThemeMode themeMode;
  final Set<String> deviceInfosAllMissingHosts = {};
  Map<String, String> keyLabels = {};
  bool failKeyLabelWrites = false;

  @override
  Future<String> getServerBaseUrl() async => serverBaseUrl;

  @override
  Future<void> setServerBaseUrl(String url) async {
    serverBaseUrl = url;
  }

  @override
  Future<SessionMode> getSessionMode() async => sessionMode;

  @override
  Future<void> setSessionMode(SessionMode mode) async {
    sessionMode = mode;
  }

  @override
  Future<ThemeMode> getThemeMode() async => themeMode;

  @override
  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
  }

  @override
  Future<Map<String, String>> getKeyLabels() async => Map.of(keyLabels);

  @override
  Future<void> setKeyLabels(Map<String, String> labels) async {
    if (failKeyLabelWrites) throw StateError('disk full');
    keyLabels = Map.of(labels);
  }

  @override
  Future<bool> getDeviceInfosAllMissing(String host) async =>
      deviceInfosAllMissingHosts.contains(host);

  @override
  Future<void> setDeviceInfosAllMissing(String host) async {
    deviceInfosAllMissingHosts.add(host);
  }
}
