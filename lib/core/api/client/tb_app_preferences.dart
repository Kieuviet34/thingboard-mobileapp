import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thingsboard_democloud_app/constants/app_constants.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';

/// Non-secret host & UI preferences boundary (server URL, session mode, theme mode, language, map provider).
abstract interface class TbAppPreferences {
  Future<String> getServerBaseUrl();
  Future<void> setServerBaseUrl(String url);

  Future<SessionMode> getSessionMode();
  Future<void> setSessionMode(SessionMode mode);

  Future<ThemeMode> getThemeMode();
  Future<void> setThemeMode(ThemeMode mode);

  /// Persisted UI language code (`en` or `vi`).
  Future<String?> getAppLanguage();
  Future<void> setAppLanguage(String languageCode);

  /// User-chosen names for telemetry and attribute keys (this device only).
  Future<Map<String, String>> getKeyLabels();
  Future<void> setKeyLabels(Map<String, String> labels);

  /// Remembers that `/api/deviceInfos/all` answered 404 on [host], so the next
  /// launch skips that wasted round trip.
  Future<bool> getDeviceInfosAllMissing(String host);
  Future<void> setDeviceInfosAllMissing(String host);

  /// Selected non-secret map tile provider identifier (`carto`, `osm`, `mapbox`, `maptiler`, `google`, `custom`).
  Future<String?> getMapTileProvider();
  Future<void> setMapTileProvider(String providerId);

  /// Optional custom light-theme raster tile URL template (`{z}/{x}/{y}`).
  Future<String?> getMapCustomTileUrl();
  Future<void> setMapCustomTileUrl(String url);

  /// Optional custom dark-theme raster tile URL template (`{z}/{x}/{y}`).
  Future<String?> getMapCustomDarkTileUrl();
  Future<void> setMapCustomDarkTileUrl(String url);

  /// Optional admin device-debug mode toggle enabling `/dashboard` API routes.
  Future<bool?> getAdminDebugMode();
  Future<void> setAdminDebugMode(bool enabled);

  /// Water-threshold local alarm IDs acknowledged by the user, persisted across restarts.
  Future<Set<String>> getSilencedWaterAlarmIds();
  Future<void> setSilencedWaterAlarmIds(Set<String> ids);
}

abstract final class TbPrefKeys {
  static const serverBaseUrl = 'tb_server_base_url';
  static const sessionMode = 'tb_session_mode';
  static const themeMode = 'tb_theme_mode';
  static const appLanguage = 'tb_app_language';
  static const keyLabels = 'tb_key_labels';
  static const deviceInfosAllMissingAt = 'tb_device_infos_all_missing_at';
  static const mapTileProvider = 'tb_map_tile_provider';
  static const mapCustomTileUrl = 'tb_map_custom_tile_url';
  static const mapCustomDarkTileUrl = 'tb_map_custom_dark_tile_url';
  static const adminDebugMode = 'tb_admin_debug_mode';
  static const silencedWaterAlarmIds = 'tb_silenced_water_alarm_ids';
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
  Future<String?> getAppLanguage() => _prefs.getString(TbPrefKeys.appLanguage);

  @override
  Future<void> setAppLanguage(String languageCode) =>
      _prefs.setString(TbPrefKeys.appLanguage, languageCode);

  @override
  Future<bool> getDeviceInfosAllMissing(String host) async {
    final markedAt = await _prefs.getInt(
      '${TbPrefKeys.deviceInfosAllMissingAt}:$host',
    );
    return isFreshMissingMark(markedAt, DateTime.now().millisecondsSinceEpoch);
  }

  @override
  Future<void> setDeviceInfosAllMissing(String host) => _prefs.setInt(
    '${TbPrefKeys.deviceInfosAllMissingAt}:$host',
    DateTime.now().millisecondsSinceEpoch,
  );

  @override
  Future<Map<String, String>> getKeyLabels() async =>
      parseKeyLabels(await _prefs.getString(TbPrefKeys.keyLabels));

  @override
  Future<void> setKeyLabels(Map<String, String> labels) =>
      _prefs.setString(TbPrefKeys.keyLabels, jsonEncode(labels));

  @override
  Future<String?> getMapTileProvider() =>
      _prefs.getString(TbPrefKeys.mapTileProvider);

  @override
  Future<void> setMapTileProvider(String providerId) =>
      _prefs.setString(TbPrefKeys.mapTileProvider, providerId);

  @override
  Future<String?> getMapCustomTileUrl() =>
      _prefs.getString(TbPrefKeys.mapCustomTileUrl);

  @override
  Future<void> setMapCustomTileUrl(String url) =>
      _prefs.setString(TbPrefKeys.mapCustomTileUrl, url);

  @override
  Future<String?> getMapCustomDarkTileUrl() =>
      _prefs.getString(TbPrefKeys.mapCustomDarkTileUrl);

  @override
  Future<void> setMapCustomDarkTileUrl(String url) =>
      _prefs.setString(TbPrefKeys.mapCustomDarkTileUrl, url);

  @override
  Future<bool?> getAdminDebugMode() =>
      _prefs.getBool(TbPrefKeys.adminDebugMode);

  @override
  Future<void> setAdminDebugMode(bool enabled) =>
      _prefs.setBool(TbPrefKeys.adminDebugMode, enabled);

  @override
  Future<Set<String>> getSilencedWaterAlarmIds() async {
    final stored = await _prefs.getStringList(TbPrefKeys.silencedWaterAlarmIds);
    return stored == null ? <String>{} : stored.toSet();
  }

  @override
  Future<void> setSilencedWaterAlarmIds(Set<String> ids) =>
      _prefs.setStringList(
        TbPrefKeys.silencedWaterAlarmIds,
        ids.toList(growable: false),
      );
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

/// Whether a 404 mark written at [markedAtMs] still counts at [nowMs]. Marks
/// expire after [ttl] so a server that later adds the endpoint is asked again.
bool isFreshMissingMark(
  int? markedAtMs,
  int nowMs, {
  Duration ttl = const Duration(days: 7),
}) =>
    markedAtMs != null &&
    markedAtMs <= nowMs &&
    nowMs - markedAtMs < ttl.inMilliseconds;
