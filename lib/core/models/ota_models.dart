import 'package:flutter/foundation.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';

/// Canonical ThingsBoard OTA package category (`FIRMWARE` or `SOFTWARE`).
enum OtaPackageType {
  firmware('FIRMWARE', 'Firmware'),
  software('SOFTWARE', 'Software');

  const OtaPackageType(this.wire, this.label);

  final String wire;
  final String label;

  static OtaPackageType fromWire(String? raw) {
    final normalized = (raw ?? '').trim().toUpperCase();
    return switch (normalized) {
      'SOFTWARE' => OtaPackageType.software,
      _ => OtaPackageType.firmware,
    };
  }
}

/// Query filter for `OtaPackagesNotifier`.
@immutable
class TbOtaPackageQuery {
  const TbOtaPackageQuery({this.type, this.textSearch});

  final OtaPackageType? type;
  final String? textSearch;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TbOtaPackageQuery &&
          runtimeType == other.runtimeType &&
          type == other.type &&
          textSearch == other.textSearch;

  @override
  int get hashCode => Object.hash(type, textSearch);
}

/// OTA package metadata model from `/api/otaPackages`,
/// `/api/otaPackages/{deviceProfileId}/{type}`, and `/api/otaPackage/info/{id}`.
@immutable
class TbOtaPackageInfo {
  const TbOtaPackageInfo({
    required this.id,
    required this.type,
    required this.title,
    required this.version,
    this.tag = '',
    this.tenantId,
    this.deviceProfileId,
    this.createdTime = 0,
    this.url,
    this.hasData = false,
    this.fileName,
    this.contentType,
    this.checksumAlgorithm,
    this.checksum,
    this.dataSize,
    this.additionalInfo = const {},
  });

  factory TbOtaPackageInfo.fromJson(Map<String, dynamic> json) {
    final idObj = EntityId.maybeFromJson(json['id']);
    final tenantObj = EntityId.maybeFromJson(json['tenantId']);
    final profileObj = EntityId.maybeFromJson(json['deviceProfileId']);
    final title = (json['title'] as String? ?? '').trim();
    final version = (json['version'] as String? ?? '').trim();
    final rawTag = (json['tag'] as String?)?.trim() ?? '';

    return TbOtaPackageInfo(
      id: idObj?.id ?? (json['id'] as String? ?? ''),
      type: OtaPackageType.fromWire(json['type'] as String?),
      title: title,
      version: version,
      tag: rawTag,
      tenantId: tenantObj?.id,
      deviceProfileId: profileObj?.id,
      createdTime: (json['createdTime'] as num?)?.toInt() ?? 0,
      url: json['url'] as String?,
      hasData: switch (json['hasData']) {
        bool b => b,
        String s => s.toLowerCase() == 'true',
        _ => false,
      },
      fileName: json['fileName'] as String?,
      contentType: json['contentType'] as String?,
      checksumAlgorithm: json['checksumAlgorithm'] as String?,
      checksum: json['checksum'] as String?,
      dataSize: (json['dataSize'] as num?)?.toInt(),
      additionalInfo:
          json['additionalInfo'] as Map<String, dynamic>? ?? const {},
    );
  }

  final String id;
  final OtaPackageType type;
  final String title;
  final String version;
  final String tag;
  final String? tenantId;
  final String? deviceProfileId;
  final int createdTime;
  final String? url;
  final bool hasData;
  final String? fileName;
  final String? contentType;
  final String? checksumAlgorithm;
  final String? checksum;
  final int? dataSize;
  final Map<String, dynamic> additionalInfo;

  /// Whether a binary payload or external URL has been uploaded for this package.
  bool get isUploaded => hasData || (url != null && url!.trim().isNotEmpty);

  /// Concise tag (`Test 1.9`) falling back to `title version`.
  String get displayTag {
    if (tag.isNotEmpty) return tag;
    return '$title $version'.trim();
  }

  String get description =>
      (additionalInfo['description'] as String?)?.trim() ?? '';

  /// Human-readable file size with tabular-friendly precision.
  String get formattedSize {
    final bytes = dataSize;
    if (bytes != null && bytes >= 0) {
      if (bytes < 1024) return '$bytes B';
      final kb = bytes / 1024.0;
      if (kb < 1024) {
        return '${kb.toStringAsFixed(kb >= 100 ? 1 : 2)} KB';
      }
      final mb = kb / 1024.0;
      return '${mb.toStringAsFixed(mb >= 100 ? 1 : 2)} MB';
    }
    if (url != null && url!.trim().isNotEmpty) {
      return 'External URL';
    }
    return 'No binary';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TbOtaPackageInfo &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          type == other.type &&
          title == other.title &&
          version == other.version &&
          tag == other.tag &&
          deviceProfileId == other.deviceProfileId &&
          createdTime == other.createdTime &&
          url == other.url &&
          hasData == other.hasData &&
          fileName == other.fileName &&
          checksumAlgorithm == other.checksumAlgorithm &&
          checksum == other.checksum &&
          dataSize == other.dataSize;

  @override
  int get hashCode => Object.hash(
    id,
    type,
    title,
    version,
    tag,
    deviceProfileId,
    createdTime,
    url,
    hasData,
    fileName,
    checksumAlgorithm,
    checksum,
    dataSize,
  );
}
