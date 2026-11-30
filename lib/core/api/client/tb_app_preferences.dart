import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thingsboard_democloud_app/constants/app_constants.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';

/// Non-secret host & UI preferences boundary (server URL, session mode, theme mode).
abstract interface class TbAppPreferences {
  Future<String> getServerBaseUrl();
  Future<void> setServerBaseUrl(String url);

  Future<SessionMode> getSessionMode();
  Future<void> setSessionMode(SessionMode mode);

  Future<ThemeMode> getThemeMode();
  Future<void> setThemeMode(ThemeMode mode);

  /// User-chosen names for telemetry and attribute keys (this device only).
  Future<Map<String, String>> getKeyLabels();
  Future<void> setKeyLabels(Map<String, String> labels);

  /// Remembers that `/api/deviceInfos/all` answered 404 on [host], so the next
  /// launch skips that wasted round trip.
  Future<bool> getDeviceInfosAllMissing(String host);
  Future<void> setDeviceInfosAllMissing(String host);
}

abstract final class TbPrefKeys {
  static const serverBaseUrl = 'tb_server_base_url';
  static const sessionMode = 'tb_session_mode';
  static const themeMode = 'tb_theme_mode';
  static const keyLabels = 'tb_key_labels';
  static const deviceInfosAllMissing = 'tb_device_infos_all_missing';
}

/// Production [TbAppPreferences] backed by `shared_preferences`.
final class SharedPreferencesImpl implements TbAppPreferences {
  SharedPreferencesImpl({SharedPreferencesAsync? prefs})
    : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  @override
  Future<String> getServerBaseUrl() async {
    final stored = await _prefs.getString(TbPrefKeys.serverBaseUrl);
    if (stored == null || stored.trim().isEmpty) {
      return ThingsboardAppConstants.thingsBoardApiEndpoint;
    }
    return stored;
  }

  @override
  Future<void> setServerBaseUrl(String url) =>
      _prefs.setString(TbPrefKeys.serverBaseUrl, url);

  @override
  Future<SessionMode> getSessionMode() async =>
      SessionMode.fromStorage(await _prefs.getString(TbPrefKeys.sessionMode));

  @override
  Future<void> setSessionMode(SessionMode mode) =>
      _prefs.setString(TbPrefKeys.sessionMode, mode.storageValue);

  @override
  Future<ThemeMode> getThemeMode() async {
    final value = await _prefs.getString(TbPrefKeys.themeMode);
    return switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  @override
  Future<void> setThemeMode(ThemeMode mode) =>
      _prefs.setString(TbPrefKeys.themeMode, mode.name);

  @override
  Future<bool> getDeviceInfosAllMissing(String host) async =>
      await _prefs.getBool('${TbPrefKeys.deviceInfosAllMissing}:$host') ??
      false;

  @override
  Future<void> setDeviceInfosAllMissing(String host) =>
      _prefs.setBool('${TbPrefKeys.deviceInfosAllMissing}:$host', true);

  @override
  Future<Map<String, String>> getKeyLabels() async =>
      parseKeyLabels(await _prefs.getString(TbPrefKeys.keyLabels));

  @override
  Future<void> setKeyLabels(Map<String, String> labels) =>
      _prefs.setString(TbPrefKeys.keyLabels, jsonEncode(labels));
}

/// Parses the stored key-label JSON. Missing, corrupt or non-string data reads
/// as no names, so a bad value never blocks the app from loading.
Map<String, String> parseKeyLabels(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return const {};
  }
  if (decoded is! Map) return const {};
  return {
    for (final e in decoded.entries)
      if (e.value is String) e.key.toString(): e.value as String,
  };
}
