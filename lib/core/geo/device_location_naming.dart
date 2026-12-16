import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';

/// Result of resolving the phone's current GPS position and administrative area.
@immutable
class DeviceLocationFix {
  const DeviceLocationFix({
    required this.latitude,
    required this.longitude,
    this.province,
    this.provinceName,
    this.wardName,
    this.address,
  });

  final double latitude;
  final double longitude;
  final VietnamAdminUnit? province;
  final String? provinceName;
  final String? wardName;
  final String? address;
}

final RegExp _provincePrefixPattern = RegExp(
  r'^(thanh pho|tp|tinh|province|city)\s+',
);
final RegExp _provinceSuffixPattern = RegExp(
  r'\s+(province|city)$',
  caseSensitive: false,
);
final RegExp _wardPrefixPattern = RegExp(
  r'^(phuong|xa|thi tran|dac khu|ward|commune|town)\s+',
);
final RegExp _wardSuffixPattern = RegExp(
  r'\s+(ward|commune|town)$',
  caseSensitive: false,
);
final RegExp _digitsOnlyPattern = RegExp(r'^\d+$');

/// Converts a Vietnam province or ward/commune name into its uppercase initials.
///
/// Examples:
/// - `TP. Hà Nội` / `Hà Nội` -> `HN`
/// - `Phường Cửa Nam` / `Cửa Nam` -> `CN`
/// - `TP. Hồ Chí Minh` -> `HCM`
/// - `Phường 12` -> `12`
String abbreviateVietnamAdminName(String raw, {required bool isProvince}) {
  var normalized = normalizeVietnameseForSearch(raw);
  if (normalized.isEmpty) return '';

  final prefixPattern = isProvince
      ? _provincePrefixPattern
      : _wardPrefixPattern;
  final suffixPattern = isProvince
      ? _provinceSuffixPattern
      : _wardSuffixPattern;
  normalized = normalized
      .replaceFirst(prefixPattern, '')
      .replaceFirst(suffixPattern, '')
      .trim();
  if (normalized.isEmpty) return '';

  final words = normalized
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList(growable: false);
  if (words.isEmpty) return '';

  final buffer = StringBuffer();
  for (final word in words) {
    if (_digitsOnlyPattern.hasMatch(word)) {
      buffer.write(word);
    } else {
      buffer.write(word[0].toUpperCase());
    }
  }
  return buffer.toString();
}

/// Builds a standardized device name `<PROVINCE>-<WARD>-<COUNTER>` (e.g. `HN-CN-001`).
///
/// Returns `null` if either [provinceName] or [wardName] produces an empty code.
/// When [currentDeviceName] already matches `<PROVINCE>-<WARD>-<N>`, its
/// existing counter is preserved so nudging coordinates does not renumber it.
String? generateLocationDeviceName({
  required String provinceName,
  required String wardName,
  required Iterable<String> existingDeviceNames,
  String? currentDeviceName,
}) {
  final provinceCode = abbreviateVietnamAdminName(
    provinceName,
    isProvince: true,
  );
  final wardCode = abbreviateVietnamAdminName(wardName, isProvince: false);
  if (provinceCode.isEmpty || wardCode.isEmpty) return null;

  final prefix = '$provinceCode-$wardCode-';
  final matcher = RegExp(
    '^${RegExp.escape(prefix)}(\\d+)\$',
    caseSensitive: false,
  );

  final currentTrimmed = currentDeviceName?.trim();
  if (currentTrimmed != null && currentTrimmed.isNotEmpty) {
    final currentMatch = matcher.firstMatch(currentTrimmed);
    if (currentMatch != null) {
      final numPart = int.tryParse(currentMatch.group(1)!);
      if (numPart != null && numPart > 0) {
        return '$prefix${numPart.toString().padLeft(3, '0')}';
      }
    }
  }

  var maxCounter = 0;
  for (final existing in existingDeviceNames) {
    final trimmed = existing.trim();
    if (currentTrimmed != null &&
        trimmed.toLowerCase() == currentTrimmed.toLowerCase()) {
      continue;
    }
    final match = matcher.firstMatch(trimmed);
    if (match != null) {
      final value = int.tryParse(match.group(1)!) ?? 0;
      if (value > maxCounter) maxCounter = value;
    }
  }

  return '$prefix${(maxCounter + 1).toString().padLeft(3, '0')}';
}

/// Abstracts phone GPS + reverse-geocoding so widgets stay testable offline.
abstract interface class DeviceLocationService {
  Future<DeviceLocationFix> fetchCurrentLocation();
}

final class GeolocatorDeviceLocationService implements DeviceLocationService {
  GeolocatorDeviceLocationService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8),
              headers: const {
                'User-Agent': 'XSmartBin-Mobile/1.0 (flood-monitoring)',
              },
            ),
          );

  final Dio _dio;

  @override
  Future<DeviceLocationFix> fetchCurrentLocation() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw StateError('Location services are disabled');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw StateError('Location permission denied');
    }

    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 12),
      ),
    );

    final lat = pos.latitude;
    final lon = pos.longitude;
    var province = nearestVietnamAdminUnit(lat, lon);
    String? provinceName = province?.nameVi;
    String? wardName;
    String? address;

    // Best-effort reverse geocode for ward/commune and street address via OSM Nominatim.
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        'https://nominatim.openstreetmap.org/reverse',
        queryParameters: <String, dynamic>{
          'format': 'jsonv2',
          'lat': lat.toStringAsFixed(6),
          'lon': lon.toStringAsFixed(6),
          'accept-language': 'vi',
          'addressdetails': 1,
        },
      );
      final data = resp.data;
      if (data != null) {
        final display = (data['display_name'] as String?)?.trim();
        if (display != null && display.isNotEmpty) {
          address = display;
        }
        final addr = data['address'];
        if (addr is Map<String, dynamic>) {
          final rawProvince = _firstNonEmpty(addr, const [
            'city',
            'state',
            'province',
            'region',
          ]);
          if (rawProvince != null) {
            final matched = findVietnamAdminUnit(rawProvince);
            if (matched != null) {
              province = matched;
              provinceName = matched.nameVi;
            } else {
              provinceName = rawProvince;
            }
          }
          wardName = _firstNonEmpty(addr, const [
            'quarter',
            'suburb',
            'village',
            'town',
            'neighbourhood',
            'hamlet',
            'city_district',
          ]);
        }
      }
    } catch (_) {
      // Offline or rate-limited: keep GPS coordinates + nearest Vietnam province.
    }

    return DeviceLocationFix(
      latitude: lat,
      longitude: lon,
      province: province,
      provinceName: provinceName,
      wardName: wardName,
      address: address ?? province?.nameVi,
    );
  }

  static String? _firstNonEmpty(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final v = map[key];
      if (v is String && v.trim().isNotEmpty) {
        return v.trim();
      }
    }
    return null;
  }
}

final deviceLocationServiceProvider = Provider<DeviceLocationService>(
  (_) => GeolocatorDeviceLocationService(),
);
