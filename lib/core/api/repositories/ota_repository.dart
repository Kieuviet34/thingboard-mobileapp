import 'package:dio/dio.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/models/ota_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';

/// Repository boundary for ThingsBoard OTA packages (`/api/otaPackages`, `/api/otaPackage`).
abstract interface class OtaRepository {
  Future<PageData<TbOtaPackageInfo>> getOtaPackages(
    PageQuery query, {
    CancelToken? cancelToken,
  });

  Future<List<TbOtaPackageInfo>> getCompatibleOtaPackages({
    required String deviceProfileId,
    required OtaPackageType type,
    String? textSearch,
    CancelToken? cancelToken,
  });

  Future<TbOtaPackageInfo> getOtaPackageInfo(
    String otaPackageId, {
    CancelToken? cancelToken,
  });

  Future<void> deleteOtaPackage(String otaPackageId);
}

final class RestOtaRepository implements OtaRepository {
  RestOtaRepository({required TbApiClient client}) : _client = client;

  final TbApiClient _client;

  @override
  Future<PageData<TbOtaPackageInfo>> getOtaPackages(
    PageQuery query, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/otaPackages',
      queryParameters: query.toQueryParameters(),
      cancelToken: cancelToken,
    );
    return PageData<TbOtaPackageInfo>.fromJson(
      response.data ?? const <String, dynamic>{},
      TbOtaPackageInfo.fromJson,
    );
  }

  @override
  Future<List<TbOtaPackageInfo>> getCompatibleOtaPackages({
    required String deviceProfileId,
    required OtaPackageType type,
    String? textSearch,
    CancelToken? cancelToken,
  }) async {
    final trimmedProfile = deviceProfileId.trim();
    if (trimmedProfile.isEmpty) return const <TbOtaPackageInfo>[];

    final query = PageQuery(
      page: 0,
      pageSize: 100,
      sortProperty: 'createdTime',
      sortOrder: SortOrder.desc,
      textSearch: textSearch,
    );
    final response = await _client.get<Map<String, dynamic>>(
      '/api/otaPackages/$trimmedProfile/${type.wire}',
      queryParameters: query.toQueryParameters(),
      cancelToken: cancelToken,
    );
    final page = PageData<TbOtaPackageInfo>.fromJson(
      response.data ?? const <String, dynamic>{},
      TbOtaPackageInfo.fromJson,
    );
    return page.data.where((pkg) => pkg.isUploaded).toList(growable: false);
  }

  @override
  Future<TbOtaPackageInfo> getOtaPackageInfo(
    String otaPackageId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/otaPackage/info/${otaPackageId.trim()}',
      cancelToken: cancelToken,
    );
    return TbOtaPackageInfo.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  @override
  Future<void> deleteOtaPackage(String otaPackageId) async {
    await _client.delete<void>('/api/otaPackage/${otaPackageId.trim()}');
  }
}

final class DemoOtaRepository implements OtaRepository {
  DemoOtaRepository(
    List<TbOtaPackageInfo> initialPackages, {
    Set<String> Function()? assignedPackageIdsProvider,
  }) : _packages = List<TbOtaPackageInfo>.of(initialPackages),
       _assignedPackageIdsProvider = assignedPackageIdsProvider;

  final List<TbOtaPackageInfo> _packages;
  final Set<String> Function()? _assignedPackageIdsProvider;

  @override
  Future<PageData<TbOtaPackageInfo>> getOtaPackages(
    PageQuery query, {
    CancelToken? cancelToken,
  }) async {
    final search = query.textSearch?.trim().toLowerCase() ?? '';
    final filtered =
        _packages
            .where((pkg) {
              if (search.isEmpty) return true;
              return pkg.title.toLowerCase().contains(search) ||
                  pkg.version.toLowerCase().contains(search) ||
                  pkg.displayTag.toLowerCase().contains(search) ||
                  (pkg.fileName?.toLowerCase().contains(search) ?? false);
            })
            .toList(growable: false)
          ..sort((a, b) => b.createdTime.compareTo(a.createdTime));

    final start = query.page * query.pageSize;
    if (start >= filtered.length) {
      return PageData<TbOtaPackageInfo>(
        data: const [],
        totalPages: filtered.isEmpty
            ? 0
            : (filtered.length / query.pageSize).ceil(),
        totalElements: filtered.length,
        hasNext: false,
      );
    }
    final end = (start + query.pageSize).clamp(0, filtered.length);
    return PageData<TbOtaPackageInfo>(
      data: filtered.sublist(start, end),
      totalPages: (filtered.length / query.pageSize).ceil(),
      totalElements: filtered.length,
      hasNext: end < filtered.length,
    );
  }

  @override
  Future<List<TbOtaPackageInfo>> getCompatibleOtaPackages({
    required String deviceProfileId,
    required OtaPackageType type,
    String? textSearch,
    CancelToken? cancelToken,
  }) async {
    final search = textSearch?.trim().toLowerCase() ?? '';
    final list = _packages.where((pkg) {
      if (pkg.deviceProfileId != deviceProfileId) return false;
      if (pkg.type != type) return false;
      if (!pkg.isUploaded) return false;
      if (search.isEmpty) return true;
      return pkg.title.toLowerCase().contains(search) ||
          pkg.version.toLowerCase().contains(search) ||
          pkg.displayTag.toLowerCase().contains(search) ||
          (pkg.fileName?.toLowerCase().contains(search) ?? false);
    }).toList()..sort((a, b) => b.createdTime.compareTo(a.createdTime));
    return list;
  }

  @override
  Future<TbOtaPackageInfo> getOtaPackageInfo(
    String otaPackageId, {
    CancelToken? cancelToken,
  }) async {
    return _packages.firstWhere(
      (pkg) => pkg.id == otaPackageId,
      orElse: () => throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'OTA package not found',
      ),
    );
  }

  @override
  Future<void> deleteOtaPackage(String otaPackageId) async {
    final assigned = _assignedPackageIdsProvider?.call() ?? const <String>{};
    if (assigned.contains(otaPackageId)) {
      throw const TbFailure(
        type: TbFailureType.validation,
        statusCode: 400,
        message: 'The OTA package referenced by the device cannot be deleted!',
      );
    }
    final removed = _packages.length;
    _packages.removeWhere((pkg) => pkg.id == otaPackageId);
    if (_packages.length == removed) {
      throw const TbFailure(
        type: TbFailureType.notFound,
        statusCode: 404,
        message: 'OTA package not found',
      );
    }
  }
}
