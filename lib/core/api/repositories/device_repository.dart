import 'package:dio/dio.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_app_preferences.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';

/// Device profiles (with active/inactive counts), devices, credentials, firmware, and claiming boundary.
abstract interface class DeviceRepository {
  /// [withCounts] false skips the per-profile device scan; callers then take
  /// counts from [countDevicesByProfileName] or the live snapshot.
  Future<PageData<TbDeviceProfileSummary>> getDeviceProfiles(
    PageQuery query, {
    CancelToken? cancelToken,
    bool withCounts = true,
  });

  /// Active and inactive device counts per profile name.
  Future<Map<String, ({int active, int inactive})>> countDevicesByProfileName({
    CancelToken? cancelToken,
  });

  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  });

  Future<TbDeviceInfo> getDeviceInfo(String deviceId);
  Future<TbDeviceCredentials> getDeviceCredentials(String deviceId);
  Future<TbClaimResult> claimDevice(String deviceName, {String? secretKey});
  Future<TbDeviceInfo?> findDeviceByAccessToken(String accessToken);
  Future<TbDeviceInfo> importDeviceByAccessToken({
    required String accessToken,
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
  });
  Future<void> deleteDevice(String deviceId);
  Future<TbDeviceInfo> updateDeviceFirmware(
    String deviceId, {
    String? firmwareId,
  });

  Future<TbDeviceInfo> updateDeviceDetails(
    String deviceId, {
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
    String? firmwareId,
    bool updateFirmware = false,
  });
}

final class RestDeviceRepository implements DeviceRepository {
  RestDeviceRepository({
    required TbApiClient client,
    ({Authority? authority, String? customerId}) Function()? userScopeProvider,
    TbAppPreferences? preferences,
  }) : _client = client,
       _userScopeProvider = userScopeProvider,
       _preferences = preferences;

  final TbApiClient _client;
  final ({Authority? authority, String? customerId}) Function()?
  _userScopeProvider;
  final TbAppPreferences? _preferences;

  bool _peDeviceInfosAllUnsupported = false;
  bool _legacyDeviceTypeFilter = false;

  /// The stored 404 for this host, read once per repository instance. Shared
  /// as a future so concurrent callers wait for the same read.
  late final Future<bool> _storedDeviceInfosAllMissing =
      _preferences?.getDeviceInfosAllMissing(_client.baseUrl) ??
      Future.value(false);

  Future<bool> _deviceInfosAllMissing() async {
    if (_peDeviceInfosAllUnsupported) return true;
    final stored = await _storedDeviceInfosAllMissing;
    _peDeviceInfosAllUnsupported = stored;
    return stored;
  }

  Future<void> _rememberDeviceInfosAllMissing() async {
    _peDeviceInfosAllUnsupported = true;
    await _preferences?.setDeviceInfosAllMissing(_client.baseUrl);
  }

  static Map<String, dynamic> _deviceTypeEntityFilter(
    String typeName,
    String nameFilter, {
    required bool legacy,
  }) => legacy
      ? <String, dynamic>{
          'type': 'deviceType',
          'deviceType': typeName,
          'deviceNameFilter': nameFilter,
        }
      : <String, dynamic>{
          'type': 'deviceType',
          'deviceTypes': <String>[typeName],
          'deviceNameFilter': nameFilter,
        };

  static bool _isBadRequestFilterError(TbFailure e) =>
      e.type == TbFailureType.validation || e.statusCode == 400;

  @override
  Future<PageData<TbDeviceProfileSummary>> getDeviceProfiles(
    PageQuery query, {
    CancelToken? cancelToken,
    bool withCounts = true,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/deviceProfileInfos',
      queryParameters: query.toQueryParameters(),
      cancelToken: cancelToken,
    );
    final rawPage = PageData<TbDeviceProfileSummary>.fromJson(
      response.data ?? const <String, dynamic>{},
      TbDeviceProfileSummary.fromJson,
    );

    final counts = withCounts
        ? await _countDevicesByProfileName(cancelToken)
        : const <String, ({int active, int inactive})>{};
    final enriched = rawPage.data.map((profile) {
      final c = counts[profile.name];
      return profile.copyWith(
        activeCount: c?.active ?? 0,
        inactiveCount: c?.inactive ?? 0,
      );
    }).toList();

    return PageData<TbDeviceProfileSummary>(
      data: enriched,
      totalPages: rawPage.totalPages,
      totalElements: rawPage.totalElements,
      hasNext: rawPage.hasNext,
    );
  }

  /// One paged `entitiesQuery/find` over all devices, grouped by profile name.
  /// (`entitiesQuery/count` with a `deviceType` filter silently returns 0 on
  /// some servers.) A 404 yields no counts (all zeros).
  @override
  Future<Map<String, ({int active, int inactive})>> countDevicesByProfileName({
    CancelToken? cancelToken,
  }) => _countDevicesByProfileName(cancelToken);

  static const int maxProfileCountPages = 20;

  Future<Map<String, ({int active, int inactive})>> _countDevicesByProfileName(
    CancelToken? cancelToken,
  ) async {
    final counts = <String, ({int active, int inactive})>{};
    try {
      // shortcut: caps device scan at 20 pages (2,000 devices), switch to a server-side aggregation endpoint when tenants exceed 2,000 devices.
      for (var page = 0; page < maxProfileCountPages; page++) {
        if (cancelToken?.isCancelled ?? false) break;
        final response = await _client.post<Map<String, dynamic>>(
          '/api/entitiesQuery/find',
          data: <String, dynamic>{
            'entityFilter': const <String, dynamic>{
              'type': 'entityType',
              'entityType': 'DEVICE',
            },
            'entityFields': const <Map<String, dynamic>>[
              {'type': 'ENTITY_FIELD', 'key': 'name'},
              {'type': 'ENTITY_FIELD', 'key': 'type'},
            ],
            'latestValues': const <Map<String, dynamic>>[
              {'type': 'SERVER_ATTRIBUTE', 'key': 'active'},
            ],
            'pageLink': <String, dynamic>{
              'pageSize': 100,
              'page': page,
              'sortOrder': const <String, dynamic>{
                'key': {'type': 'ENTITY_FIELD', 'key': 'name'},
                'direction': 'ASC',
              },
            },
          },
          cancelToken: cancelToken,
        );
        final raw = response.data ?? const <String, dynamic>{};
        final rows = raw['data'] as List<dynamic>? ?? const <dynamic>[];
        if (rows.isEmpty) break;
        for (final row in rows.whereType<Map<String, dynamic>>()) {
          final latest = row['latest'] as Map<String, dynamic>? ?? const {};
          final fields =
              latest['ENTITY_FIELD'] as Map<String, dynamic>? ?? const {};
          final attrs =
              latest['SERVER_ATTRIBUTE'] as Map<String, dynamic>? ?? const {};
          final type =
              (fields['type'] as Map<String, dynamic>?)?['value']?.toString() ??
              '';
          final active = _parseBoolWire(
            (attrs['active'] as Map<String, dynamic>?)?['value'],
          );
          final c = counts[type] ?? (active: 0, inactive: 0);
          counts[type] = active
              ? (active: c.active + 1, inactive: c.inactive)
              : (active: c.active, inactive: c.inactive + 1);
        }
        if (raw['hasNext'] != true) break;
      }
    } on TbFailure catch (e) {
      if (e.type != TbFailureType.notFound) rethrow;
    }
    return counts;
  }

  static Map<String, dynamic> _activeKeyFilter(
    bool active,
  ) => <String, dynamic>{
    'key': const <String, dynamic>{'type': 'SERVER_ATTRIBUTE', 'key': 'active'},
    'valueType': 'BOOLEAN',
    'predicate': <String, dynamic>{
      'type': 'BOOLEAN',
      'operation': 'EQUAL',
      'value': <String, dynamic>{'defaultValue': active},
    },
  };

  static bool _parseBoolWire(Object? raw) => switch (raw) {
    bool b => b,
    String s => s.trim().toLowerCase() == 'true',
    _ => false,
  };

  static bool? _tryParseBoolWire(Object? raw) {
    if (raw is bool) return raw;
    if (raw is String) {
      final normalized = raw.trim().toLowerCase();
      if (normalized == 'true') return true;
      if (normalized == 'false') return false;
    }
    return null;
  }

  static bool _deviceMatchesSearch(TbDeviceInfo d, String query) =>
      matchesSearchTokens(query, <String?>[
        d.name,
        d.label,
        d.type,
        d.deviceProfileName,
        d.ownerName,
        ...d.telemetry.keys,
        ...d.telemetry.values,
      ]);

  @override
  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  }) async {
    final search = (filter.textSearch ?? query.textSearch ?? '').trim();

    if (!await _deviceInfosAllMissing()) {
      final peParams = <String, dynamic>{
        ...query.toQueryParameters(),
        'includeCustomers': true,
        if (filter.deviceProfileId != null &&
            filter.deviceProfileId!.isNotEmpty)
          'deviceProfileId': filter.deviceProfileId,
        if (filter.active != null) 'active': filter.active,
        if (filter.textSearch != null && filter.textSearch!.trim().isNotEmpty)
          'textSearch': filter.textSearch!.trim(),
      };
      try {
        final response = await _client.get<Map<String, dynamic>>(
          '/api/deviceInfos/all',
          queryParameters: peParams,
          cancelToken: cancelToken,
        );
        var page = await _parseAndEnrichDevicePage(
          response.data ?? const <String, dynamic>{},
          cancelToken: cancelToken,
        );
        if (page.data.isEmpty && filter.active != null && query.page == 0) {
          final fallbackActive = await _findDevicesActiveFallback(
            query: query,
            filter: filter,
            cancelToken: cancelToken,
          );
          if (fallbackActive.data.isNotEmpty) {
            return fallbackActive;
          }
        }
        if (page.data.isEmpty && search.isNotEmpty && query.page == 0) {
          final scanParams = <String, dynamic>{
            ...PageQuery(
              pageSize: 100,
              sortProperty: query.sortProperty,
              sortOrder: query.sortOrder,
            ).toQueryParameters(),
            'includeCustomers': true,
            if (filter.deviceProfileId != null &&
                filter.deviceProfileId!.isNotEmpty)
              'deviceProfileId': filter.deviceProfileId,
            if (filter.active != null) 'active': filter.active,
          };
          final scanResponse = await _client.get<Map<String, dynamic>>(
            '/api/deviceInfos/all',
            queryParameters: scanParams,
            cancelToken: cancelToken,
          );
          final scanPage = PageData<TbDeviceInfo>.fromJson(
            scanResponse.data ?? const <String, dynamic>{},
            TbDeviceInfo.fromJson,
          );
          final localMatches = scanPage.data
              .where((d) => _deviceMatchesSearch(d, search))
              .toList(growable: false);
          page = PageData<TbDeviceInfo>(
            data: localMatches.take(query.pageSize).toList(growable: false),
            totalPages: localMatches.isEmpty
                ? 0
                : (localMatches.length / query.pageSize).ceil(),
            totalElements: localMatches.length,
            hasNext: localMatches.length > query.pageSize,
          );
        }
        if (filter.deviceType != null &&
            filter.deviceType!.isNotEmpty &&
            (filter.deviceProfileId == null ||
                filter.deviceProfileId!.isEmpty)) {
          final matching = page.data
              .where((d) => d.type == filter.deviceType)
              .toList(growable: false);
          return PageData<TbDeviceInfo>(
            data: matching,
            totalPages: page.totalPages,
            totalElements: matching.length,
            hasNext: page.hasNext,
          );
        }
        return page;
      } on TbFailure catch (e) {
        if (e.type != TbFailureType.notFound) rethrow;
        await _rememberDeviceInfosAllMissing();
      }
    }

    // On pre-4.x servers where `/api/deviceInfos/all` is absent and `active`
    // is filtered explicitly, query `/api/entitiesQuery/find` so server-side
    // `SERVER_ATTRIBUTE.active` filtering and `active` state work accurately.
    if (filter.active != null) {
      return _findDevicesByEntityQuery(
        query: query,
        filter: filter,
        cancelToken: cancelToken,
      );
    }

    final scope = _userScopeProvider?.call();
    final customerId = scope?.customerId;
    final useCustomerPath =
        scope?.authority == Authority.customerUser &&
        customerId != null &&
        customerId.isNotEmpty &&
        customerId != TbDeviceInfo.nullUuid;

    final fallbackPath = useCustomerPath
        ? '/api/customer/$customerId/deviceInfos'
        : '/api/tenant/deviceInfos';

    final hasProfileId =
        filter.deviceProfileId != null && filter.deviceProfileId!.isNotEmpty;
    final hasDeviceType =
        filter.deviceType != null && filter.deviceType!.isNotEmpty;

    final fallbackParams = <String, dynamic>{
      ...query.toQueryParameters(),
      if (search.isNotEmpty) 'textSearch': search,
      if (hasProfileId)
        'deviceProfileId': filter.deviceProfileId
      else if (hasDeviceType)
        'type': filter.deviceType
      else
        'deviceProfileId': '',
    };

    final fallback = await _client.get<Map<String, dynamic>>(
      fallbackPath,
      queryParameters: fallbackParams,
      cancelToken: cancelToken,
    );
    final parsed = await _parseAndEnrichDevicePage(
      fallback.data ?? const <String, dynamic>{},
      cancelToken: cancelToken,
    );
    if (parsed.data.isEmpty && search.isNotEmpty && query.page == 0) {
      final scanFallbackParams = <String, dynamic>{
        ...PageQuery(
          pageSize: 100,
          sortProperty: query.sortProperty,
          sortOrder: query.sortOrder,
        ).toQueryParameters(),
        if (hasProfileId)
          'deviceProfileId': filter.deviceProfileId
        else if (hasDeviceType)
          'type': filter.deviceType
        else
          'deviceProfileId': '',
      };
      final scanFallback = await _client.get<Map<String, dynamic>>(
        fallbackPath,
        queryParameters: scanFallbackParams,
        cancelToken: cancelToken,
      );
      final scanPage = await _parseAndEnrichDevicePage(
        scanFallback.data ?? const <String, dynamic>{},
        cancelToken: cancelToken,
      );
      final localMatches = scanPage.data
          .where((d) => _deviceMatchesSearch(d, search))
          .toList(growable: false);
      return PageData<TbDeviceInfo>(
        data: localMatches.take(query.pageSize).toList(growable: false),
        totalPages: localMatches.isEmpty
            ? 0
            : (localMatches.length / query.pageSize).ceil(),
        totalElements: localMatches.length,
        hasNext: localMatches.length > query.pageSize,
      );
    }
    return parsed;
  }

  /// Direct `GET /api/tenant/deviceInfos` (falls back to `GET /api/tenant/devices` on PE 4.4 404).
  Future<PageData<TbDeviceInfo>> getTenantDeviceInfos(
    PageQuery query, {
    String? deviceProfileId,
    String? type,
    CancelToken? cancelToken,
  }) async {
    final hasProfile = deviceProfileId != null && deviceProfileId.isNotEmpty;
    final hasType = type != null && type.isNotEmpty;
    final params = <String, dynamic>{
      ...query.toQueryParameters(),
      if (hasProfile)
        'deviceProfileId': deviceProfileId
      else if (hasType)
        'type': type
      else
        'deviceProfileId': '',
    };
    final Response<Map<String, dynamic>> response;
    try {
      response = await _client.get<Map<String, dynamic>>(
        '/api/tenant/deviceInfos',
        queryParameters: params,
        cancelToken: cancelToken,
      );
    } on TbFailure catch (e) {
      if (e.type != TbFailureType.notFound) rethrow;
      return getTenantDevices(query, type: type, cancelToken: cancelToken);
    }
    return _parseAndEnrichDevicePage(
      response.data ?? const <String, dynamic>{},
      cancelToken: cancelToken,
    );
  }

  /// Direct `GET /api/tenant/devices`.
  Future<PageData<TbDeviceInfo>> getTenantDevices(
    PageQuery query, {
    String? type,
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/tenant/devices',
      queryParameters: <String, dynamic>{
        ...query.toQueryParameters(),
        if (type != null && type.isNotEmpty) 'type': type,
      },
      cancelToken: cancelToken,
    );
    return _parseAndEnrichDevicePage(
      response.data ?? const <String, dynamic>{},
      cancelToken: cancelToken,
    );
  }

  /// Direct `GET /api/tenant/device?deviceName=...` (PE 4.4) with fallback to
  /// `GET /api/tenant/devices?deviceName=...` (TB 3.3).
  Future<TbDeviceInfo> getTenantDeviceByName(String deviceName) async {
    final params = <String, dynamic>{'deviceName': deviceName};
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/api/tenant/device',
        queryParameters: params,
      );
      return TbDeviceInfo.fromJson(response.data ?? const <String, dynamic>{});
    } on TbFailure catch (e) {
      if (e.type != TbFailureType.notFound) rethrow;
      final fallback = await _client.get<Map<String, dynamic>>(
        '/api/tenant/devices',
        queryParameters: params,
      );
      return TbDeviceInfo.fromJson(fallback.data ?? const <String, dynamic>{});
    }
  }

  /// Direct `POST /api/tenant/{tenantId}/device/{deviceId}` (assign device to tenant).
  Future<TbDeviceInfo> assignDeviceToTenant(
    String tenantId,
    String deviceId,
  ) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/tenant/${tenantId.trim()}/device/${deviceId.trim()}',
    );
    return TbDeviceInfo.fromJson(response.data ?? const <String, dynamic>{});
  }

  Future<PageData<TbDeviceInfo>> _parseAndEnrichDevicePage(
    Map<String, dynamic> rawMap, {
    CancelToken? cancelToken,
  }) async {
    final rawItems = rawMap['data'] as List<dynamic>? ?? const <dynamic>[];
    final parsedPage = PageData<TbDeviceInfo>.fromJson(
      rawMap,
      TbDeviceInfo.fromJson,
    );

    final missingActiveField =
        parsedPage.data.isNotEmpty &&
        rawItems.whereType<Map<String, dynamic>>().any(
          (m) => !m.containsKey('active'),
        );
    if (!missingActiveField) {
      return parsedPage;
    }

    final enrichedItems = await _enrichMissingActiveFlags(
      parsedPage.data,
      cancelToken: cancelToken,
    );
    return PageData<TbDeviceInfo>(
      data: enrichedItems,
      totalPages: parsedPage.totalPages,
      totalElements: parsedPage.totalElements,
      hasNext: parsedPage.hasNext,
    );
  }

  Future<PageData<TbDeviceInfo>> _findDevicesByEntityQuery({
    required PageQuery query,
    required TbDeviceQuery filter,
    CancelToken? cancelToken,
  }) async {
    final search = (filter.textSearch ?? query.textSearch ?? '').trim();
    final hasType = filter.deviceType != null && filter.deviceType!.isNotEmpty;

    Future<Response<Map<String, dynamic>>> postFind({required bool legacy}) {
      final entityFilter = hasType
          ? _deviceTypeEntityFilter(filter.deviceType!, search, legacy: legacy)
          : <String, dynamic>{'type': 'entityType', 'entityType': 'DEVICE'};
      return _client.post<Map<String, dynamic>>(
        '/api/entitiesQuery/find',
        data: <String, dynamic>{
          'entityFilter': entityFilter,
          if (filter.active != null)
            'keyFilters': <Map<String, dynamic>>[
              _activeKeyFilter(filter.active!),
            ],
          'entityFields': const <Map<String, dynamic>>[
            {'type': 'ENTITY_FIELD', 'key': 'name'},
            {'type': 'ENTITY_FIELD', 'key': 'type'},
            {'type': 'ENTITY_FIELD', 'key': 'label'},
            {'type': 'ENTITY_FIELD', 'key': 'createdTime'},
          ],
          'latestValues': const <Map<String, dynamic>>[
            {'type': 'SERVER_ATTRIBUTE', 'key': 'active'},
          ],
          'pageLink': <String, dynamic>{
            'pageSize': query.pageSize.clamp(1, 100),
            'page': query.page,
            if (search.isNotEmpty) 'textSearch': search,
          },
        },
        cancelToken: cancelToken,
      );
    }

    Response<Map<String, dynamic>> response;
    try {
      response = await postFind(legacy: _legacyDeviceTypeFilter);
    } on TbFailure catch (e) {
      if (hasType && !_legacyDeviceTypeFilter && _isBadRequestFilterError(e)) {
        _legacyDeviceTypeFilter = true;
        response = await postFind(legacy: true);
      } else {
        rethrow;
      }
    }

    final raw = response.data ?? const <String, dynamic>{};
    final rows = raw['data'] as List<dynamic>? ?? const <dynamic>[];
    final items = <TbDeviceInfo>[];
    for (final row in rows.whereType<Map<String, dynamic>>()) {
      final entityId = EntityId.maybeFromJson(row['entityId']);
      if (entityId == null) continue;
      final latest = row['latest'] as Map<String, dynamic>? ?? const {};
      final fields =
          latest['ENTITY_FIELD'] as Map<String, dynamic>? ?? const {};
      final serverAttrs =
          latest['SERVER_ATTRIBUTE'] as Map<String, dynamic>? ?? const {};
      String fieldStr(String key) =>
          (fields[key] as Map<String, dynamic>?)?['value']?.toString() ?? '';
      final parsedActive = _tryParseBoolWire(
        (serverAttrs['active'] as Map<String, dynamic>?)?['value'],
      );
      final createdRaw = fieldStr('createdTime');

      items.add(
        TbDeviceInfo(
          id: entityId.id,
          name: fieldStr('name'),
          type: fieldStr('type'),
          label: fieldStr('label'),
          deviceProfileId: filter.deviceProfileId,
          active: parsedActive ?? filter.active ?? false,
          createdTime: int.tryParse(createdRaw) ?? 0,
        ),
      );
    }

    if (items.isEmpty && filter.active != null && query.page == 0) {
      return _findDevicesActiveFallback(
        query: query,
        filter: filter,
        cancelToken: cancelToken,
      );
    }

    return PageData<TbDeviceInfo>(
      data: items,
      totalPages: (raw['totalPages'] as num?)?.toInt() ?? 0,
      totalElements: (raw['totalElements'] as num?)?.toInt() ?? items.length,
      hasNext: raw['hasNext'] as bool? ?? false,
    );
  }

  /// Fallback when server-side `active` filtering (`/api/deviceInfos/all?active=`
  /// or `entitiesQuery/find` `keyFilters`) returns empty on servers where
  /// `active` is only exposed in `SERVER_ATTRIBUTE` latest values.
  Future<PageData<TbDeviceInfo>> _findDevicesActiveFallback({
    required PageQuery query,
    required TbDeviceQuery filter,
    CancelToken? cancelToken,
  }) async {
    final search = (filter.textSearch ?? query.textSearch ?? '').trim();
    final targetActive = filter.active;
    final matched = <TbDeviceInfo>[];
    try {
      for (var page = 0; page < maxProfileCountPages; page++) {
        if (cancelToken?.isCancelled ?? false) break;
        final response = await _client.post<Map<String, dynamic>>(
          '/api/entitiesQuery/find',
          data: <String, dynamic>{
            'entityFilter': const <String, dynamic>{
              'type': 'entityType',
              'entityType': 'DEVICE',
            },
            'entityFields': const <Map<String, dynamic>>[
              {'type': 'ENTITY_FIELD', 'key': 'name'},
              {'type': 'ENTITY_FIELD', 'key': 'type'},
              {'type': 'ENTITY_FIELD', 'key': 'label'},
              {'type': 'ENTITY_FIELD', 'key': 'createdTime'},
            ],
            'latestValues': const <Map<String, dynamic>>[
              {'type': 'SERVER_ATTRIBUTE', 'key': 'active'},
            ],
            'pageLink': <String, dynamic>{
              'pageSize': 100,
              'page': page,
              'sortOrder': const <String, dynamic>{
                'key': {'type': 'ENTITY_FIELD', 'key': 'name'},
                'direction': 'ASC',
              },
            },
          },
          cancelToken: cancelToken,
        );
        final raw = response.data ?? const <String, dynamic>{};
        final rows = raw['data'] as List<dynamic>? ?? const <dynamic>[];
        if (rows.isEmpty) break;
        for (final row in rows.whereType<Map<String, dynamic>>()) {
          final entityId = EntityId.maybeFromJson(row['entityId']);
          if (entityId == null) continue;
          final latest = row['latest'] as Map<String, dynamic>? ?? const {};
          final fields =
              latest['ENTITY_FIELD'] as Map<String, dynamic>? ?? const {};
          final serverAttrs =
              latest['SERVER_ATTRIBUTE'] as Map<String, dynamic>? ?? const {};
          String fieldStr(String key) =>
              (fields[key] as Map<String, dynamic>?)?['value']?.toString() ??
              '';
          final isActive = _parseBoolWire(
            (serverAttrs['active'] as Map<String, dynamic>?)?['value'],
          );
          if (targetActive != null && isActive != targetActive) continue;
          final type = fieldStr('type');
          if (filter.deviceType != null &&
              filter.deviceType!.isNotEmpty &&
              type != filter.deviceType) {
            continue;
          }
          final device = TbDeviceInfo(
            id: entityId.id,
            name: fieldStr('name'),
            type: type,
            label: fieldStr('label'),
            deviceProfileId: filter.deviceProfileId,
            active: isActive,
            createdTime: int.tryParse(fieldStr('createdTime')) ?? 0,
          );
          if (search.isNotEmpty && !_deviceMatchesSearch(device, search)) {
            continue;
          }
          matched.add(device);
        }
        if (raw['hasNext'] != true) break;
      }
    } on TbFailure catch (e) {
      if (e.type != TbFailureType.notFound) rethrow;
    }

    return PageData<TbDeviceInfo>(
      data: matched,
      totalPages: matched.isEmpty ? 0 : 1,
      totalElements: matched.length,
      hasNext: false,
    );
  }

  Future<List<TbDeviceInfo>> _enrichMissingActiveFlags(
    List<TbDeviceInfo> items, {
    CancelToken? cancelToken,
  }) async {
    try {
      final ids = items
          .map((d) => d.id)
          .where((id) => id.isNotEmpty)
          .take(100)
          .toList();
      if (ids.isEmpty) return items;

      final response = await _client.post<Map<String, dynamic>>(
        '/api/entitiesQuery/find',
        data: <String, dynamic>{
          'entityFilter': <String, dynamic>{
            'type': 'entityList',
            'entityType': 'DEVICE',
            'entityList': ids,
          },
          'latestValues': const <Map<String, dynamic>>[
            {'type': 'SERVER_ATTRIBUTE', 'key': 'active'},
          ],
          'pageLink': <String, dynamic>{
            'pageSize': ids.length.clamp(1, 100),
            'page': 0,
          },
        },
        cancelToken: cancelToken,
      );

      final rows =
          (response.data?['data'] as List<dynamic>?) ?? const <dynamic>[];
      final activeById = <String, bool>{};
      for (final row in rows.whereType<Map<String, dynamic>>()) {
        final id = EntityId.maybeFromJson(row['entityId'])?.id;
        if (id == null) continue;
        final latest = row['latest'] as Map<String, dynamic>?;
        final serverAttr = latest?['SERVER_ATTRIBUTE'] as Map<String, dynamic>?;
        final parsedActive = _tryParseBoolWire(
          (serverAttr?['active'] as Map<String, dynamic>?)?['value'],
        );
        if (parsedActive != null) {
          activeById[id] = parsedActive;
        }
      }
      if (activeById.isEmpty) return items;
      return [
        for (final item in items)
          activeById.containsKey(item.id)
              ? item.copyWith(active: activeById[item.id])
              : item,
      ];
    } catch (_) {
      return items;
    }
  }

  @override
  Future<TbDeviceInfo> getDeviceInfo(String deviceId) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/device/info/$deviceId',
    );
    final data = response.data ?? const <String, dynamic>{};
    final info = TbDeviceInfo.fromJson(data);
    if (data.containsKey('active')) {
      return info;
    }

    try {
      final attrResp = await _client.get<List<dynamic>>(
        '/api/plugins/telemetry/DEVICE/$deviceId/values/attributes/SERVER_SCOPE',
        queryParameters: const <String, dynamic>{'keys': 'active'},
      );
      for (final raw in attrResp.data ?? const <dynamic>[]) {
        if (raw is Map<String, dynamic> && raw['key'] == 'active') {
          return info.copyWith(active: _parseBoolWire(raw['value']));
        }
      }
    } catch (_) {
      // Best-effort attribute lookup on pre-3.4 servers.
    }
    return info;
  }

  @override
  Future<TbDeviceCredentials> getDeviceCredentials(String deviceId) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/device/$deviceId/credentials',
    );
    return TbDeviceCredentials.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  @override
  Future<TbClaimResult> claimDevice(
    String deviceName, {
    String? secretKey,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      // Device names are user-typed: encode so `/`, `?`, `#` cannot change the route.
      '/api/customer/device/${Uri.encodeComponent(deviceName)}/claim',
      data: <String, dynamic>{
        if (secretKey != null && secretKey.isNotEmpty) 'secretKey': secretKey,
      },
    );
    return TbClaimResult.fromJson(response.data ?? const <String, dynamic>{});
  }

  @override
  Future<TbDeviceInfo?> findDeviceByAccessToken(String accessToken) async {
    final target = accessToken.trim().toLowerCase();
    if (target.isEmpty) return null;

    // Scan tenant devices in bounded batches so an already-imported hardware
    // token is found without creating a duplicate or overwriting its name.
    const maxPages = 5;
    const batchSize = 6;
    try {
      for (var pageIndex = 0; pageIndex < maxPages; pageIndex++) {
        final page = await getDevices(
          PageQuery(page: pageIndex, pageSize: 100),
          const TbDeviceQuery(),
        );
        final devices = page.data;
        if (devices.isEmpty) break;

        for (var i = 0; i < devices.length; i += batchSize) {
          final end = (i + batchSize > devices.length)
              ? devices.length
              : i + batchSize;
          final batch = devices.sublist(i, end);
          final results = await Future.wait<TbDeviceInfo?>(
            batch.map((device) async {
              try {
                final creds = await getDeviceCredentials(device.id);
                if (creds.credentialsId.trim().toLowerCase() == target) {
                  return device;
                }
              } catch (_) {
                // Ignore per-device 403/404 credential lookups.
              }
              return null;
            }),
          );
          for (final match in results) {
            if (match != null) return match;
          }
        }

        if (!page.hasNext) break;
      }
    } catch (_) {
      // Best-effort lookup; fall through when device listing is restricted.
    }
    return null;
  }

  @override
  Future<TbDeviceInfo> importDeviceByAccessToken({
    required String accessToken,
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
  }) async {
    final trimmedToken = accessToken.trim();
    final trimmedName = name.trim();
    if (trimmedToken.isEmpty || trimmedName.isEmpty) {
      throw const TbFailure(
        type: TbFailureType.validation,
        message: 'Device name and access token are required',
      );
    }

    var resolvedProfileId = deviceProfileId?.trim();
    var resolvedProfileName = deviceProfileName?.trim();
    if (resolvedProfileId == null || resolvedProfileId.isEmpty) {
      try {
        final profiles = await getDeviceProfiles(
          const PageQuery(page: 0, pageSize: 50),
          withCounts: false,
        );
        for (final profile in profiles.data) {
          final lower = profile.name.trim().toLowerCase();
          if (lower == 'smartflood' || lower.contains('smartflood')) {
            resolvedProfileId = profile.id;
            resolvedProfileName = profile.name;
            break;
          }
        }
      } catch (_) {
        // Best-effort profile resolution; ThingsBoard assigns the default profile if omitted.
      }
    }

    final trimmedLabel = label?.trim();
    final response = await _client.post<Map<String, dynamic>>(
      '/api/device',
      queryParameters: <String, dynamic>{'accessToken': trimmedToken},
      data: <String, dynamic>{
        'name': trimmedName,
        if (trimmedLabel != null && trimmedLabel.isNotEmpty)
          'label': trimmedLabel,
        if (resolvedProfileName != null && resolvedProfileName.isNotEmpty)
          'type': resolvedProfileName,
        if (resolvedProfileId != null && resolvedProfileId.isNotEmpty)
          'deviceProfileId': <String, dynamic>{
            'entityType': 'DEVICE_PROFILE',
            'id': resolvedProfileId,
          },
      },
    );
    final created = TbDeviceInfo.fromJson(
      response.data ?? const <String, dynamic>{},
    );
    if (created.id.isEmpty) {
      throw const TbFailure(
        type: TbFailureType.unknown,
        message: 'Server returned imported device without ID',
      );
    }
    return created;
  }

  @override
  Future<void> deleteDevice(String deviceId) async {
    final trimmedId = deviceId.trim();
    if (trimmedId.isEmpty) {
      throw const TbFailure(
        type: TbFailureType.validation,
        message: 'Device ID is required',
      );
    }
    await _client.delete<void>('/api/device/${Uri.encodeComponent(trimmedId)}');
  }

  @override
  Future<TbDeviceInfo> updateDeviceFirmware(
    String deviceId, {
    String? firmwareId,
  }) async {
    final trimmedId = deviceId.trim();
    final rawResp = await _client.get<Map<String, dynamic>>(
      '/api/device/$trimmedId',
    );
    final payload = Map<String, dynamic>.from(
      rawResp.data ?? const <String, dynamic>{},
    );
    final trimmedFw = firmwareId?.trim();
    payload['firmwareId'] = (trimmedFw != null && trimmedFw.isNotEmpty)
        ? <String, dynamic>{'entityType': 'OTA_PACKAGE', 'id': trimmedFw}
        : null;

    await _client.post<Map<String, dynamic>>('/api/device', data: payload);
    return getDeviceInfo(trimmedId);
  }

  @override
  Future<TbDeviceInfo> updateDeviceDetails(
    String deviceId, {
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
    String? firmwareId,
    bool updateFirmware = false,
  }) async {
    final trimmedId = deviceId.trim();
    final rawResp = await _client.get<Map<String, dynamic>>(
      '/api/device/$trimmedId',
    );
    final payload = Map<String, dynamic>.from(
      rawResp.data ?? const <String, dynamic>{},
    );
    payload['name'] = name.trim();
    if (label != null) {
      payload['label'] = label.trim();
    }
    final trimmedProfileId = deviceProfileId?.trim();
    if (trimmedProfileId != null && trimmedProfileId.isNotEmpty) {
      payload['deviceProfileId'] = <String, dynamic>{
        'entityType': 'DEVICE_PROFILE',
        'id': trimmedProfileId,
      };
    }
    final trimmedProfileName = deviceProfileName?.trim();
    if (trimmedProfileName != null && trimmedProfileName.isNotEmpty) {
      payload['type'] = trimmedProfileName;
    }
    if (updateFirmware) {
      final trimmedFw = firmwareId?.trim();
      payload['firmwareId'] = (trimmedFw != null && trimmedFw.isNotEmpty)
          ? <String, dynamic>{'entityType': 'OTA_PACKAGE', 'id': trimmedFw}
          : null;
    }

    await _client.post<Map<String, dynamic>>('/api/device', data: payload);
    return getDeviceInfo(trimmedId);
  }
}

final class DemoDeviceRepository implements DeviceRepository {
  DemoDeviceRepository(List<MockDevice> devices)
    : _devices = [
        for (final d in devices)
          TbDeviceInfo(
            id: d.id,
            name: d.name,
            type: d.type,
            label: d.label,
            deviceProfileId: _profileIdForType(d.type),
            deviceProfileName: d.type,
            active: d.active,
            ownerName: d.customerName,
            firmwareId: d.firmwareId,
            createdTime: d.createdTime.millisecondsSinceEpoch,
            telemetry: d.telemetry,
          ),
      ];

  final List<TbDeviceInfo> _devices;

  static String _profileIdForType(String type) => switch (type) {
    'Thermostat' => 'dp-1',
    'Energy Meter' => 'dp-2',
    'GPS Tracker' => 'dp-3',
    'SmartFlood' || 'Water Sensor' => 'dp-4',
    _ => 'dp-1',
  };

  Set<String> assignedPackageIds() => {
    for (final d in _devices) ...[
      if (d.firmwareId != null && d.firmwareId!.isNotEmpty) d.firmwareId!,
      if (d.softwareId != null && d.softwareId!.isNotEmpty) d.softwareId!,
    ],
  };

  @override
  Future<Map<String, ({int active, int inactive})>> countDevicesByProfileName({
    CancelToken? cancelToken,
  }) async {
    final counts = <String, ({int active, int inactive})>{};
    for (final d in _devices) {
      final c = counts[d.type] ?? (active: 0, inactive: 0);
      counts[d.type] = d.active
          ? (active: c.active + 1, inactive: c.inactive)
          : (active: c.active, inactive: c.inactive + 1);
    }
    return counts;
  }

  @override
  Future<PageData<TbDeviceProfileSummary>> getDeviceProfiles(
    PageQuery query, {
    CancelToken? cancelToken,
    bool withCounts = true,
  }) async {
    const defs = [
      (id: 'dp-1', name: 'Thermostat'),
      (id: 'dp-2', name: 'Energy Meter'),
      (id: 'dp-3', name: 'GPS Tracker'),
      (id: 'dp-4', name: 'SmartFlood'),
    ];
    final search = query.textSearch?.trim() ?? '';
    final list = [
      for (final def in defs)
        if (search.isEmpty || matchesSearchTokens(search, [def.name]))
          TbDeviceProfileSummary(
            id: def.id,
            name: def.name,
            activeCount: _devices
                .where((d) => d.type == def.name && d.active)
                .length,
            inactiveCount: _devices
                .where((d) => d.type == def.name && !d.active)
                .length,
          ),
    ];
    return PageData<TbDeviceProfileSummary>(
      data: list,
      totalPages: 1,
      totalElements: list.length,
      hasNext: false,
    );
  }

  @override
  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  }) async {
    final search = (filter.textSearch ?? query.textSearch ?? '').trim();
    final filtered = _devices
        .where((d) {
          if (filter.deviceProfileId != null &&
              filter.deviceProfileId!.isNotEmpty &&
              d.deviceProfileId != filter.deviceProfileId) {
            return false;
          }
          if (filter.deviceType != null &&
              filter.deviceType!.isNotEmpty &&
              d.type != filter.deviceType) {
            return false;
          }
          if (filter.active != null && d.active != filter.active) return false;
          if (search.isNotEmpty &&
              !matchesSearchTokens(search, <String?>[
                d.name,
                d.label,
                d.type,
                d.deviceProfileName,
                d.ownerName,
                ...d.telemetry.keys,
                ...d.telemetry.values,
              ])) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    final start = query.page * query.pageSize;
    if (start >= filtered.length) {
      return PageData<TbDeviceInfo>(
        data: const [],
        totalPages: (filtered.length / query.pageSize).ceil(),
        totalElements: filtered.length,
        hasNext: false,
      );
    }
    final end = (start + query.pageSize).clamp(0, filtered.length);
    return PageData<TbDeviceInfo>(
      data: filtered.sublist(start, end),
      totalPages: (filtered.length / query.pageSize).ceil(),
      totalElements: filtered.length,
      hasNext: end < filtered.length,
    );
  }

  @override
  Future<TbDeviceInfo> getDeviceInfo(String deviceId) async {
    return _devices.firstWhere(
      (d) => d.id == deviceId,
      orElse: () => throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'Device not found',
      ),
    );
  }

  @override
  Future<TbDeviceCredentials> getDeviceCredentials(String deviceId) async {
    return TbDeviceCredentials(
      id: 'cred-$deviceId',
      deviceId: deviceId,
      credentialsType: 'ACCESS_TOKEN',
      credentialsId: 'demo-token-$deviceId',
    );
  }

  @override
  Future<TbClaimResult> claimDevice(
    String deviceName, {
    String? secretKey,
  }) async {
    return TbClaimResult(response: 'CLAIMED', device: _devices.first);
  }

  final Map<String, String> _importedTokens = <String, String>{};

  @override
  Future<TbDeviceInfo?> findDeviceByAccessToken(String accessToken) async {
    final key = accessToken.trim().toLowerCase();
    final deviceId = _importedTokens[key];
    if (deviceId == null) return null;
    for (final d in _devices) {
      if (d.id == deviceId) return d;
    }
    return null;
  }

  @override
  Future<TbDeviceInfo> importDeviceByAccessToken({
    required String accessToken,
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
  }) async {
    final trimmedName = name.trim();
    final profileName =
        (deviceProfileName != null && deviceProfileName.trim().isNotEmpty)
        ? deviceProfileName.trim()
        : 'SmartFlood';
    final created = TbDeviceInfo(
      id: 'dev-import-${_devices.length + 1}',
      name: trimmedName,
      type: profileName,
      label: label?.trim() ?? '',
      deviceProfileId: deviceProfileId ?? _profileIdForType(profileName),
      deviceProfileName: profileName,
      active: false,
    );
    _devices.insert(0, created);
    _importedTokens[accessToken.trim().toLowerCase()] = created.id;
    return created;
  }

  @override
  Future<void> deleteDevice(String deviceId) async {
    _devices.removeWhere((d) => d.id == deviceId);
    _importedTokens.removeWhere((_, id) => id == deviceId);
  }

  @override
  Future<TbDeviceInfo> updateDeviceFirmware(
    String deviceId, {
    String? firmwareId,
  }) async {
    final idx = _devices.indexWhere((d) => d.id == deviceId);
    if (idx < 0) {
      throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'Device not found',
      );
    }
    final trimmed = firmwareId?.trim();
    final updated = _devices[idx].copyWith(
      firmwareId: trimmed,
      clearFirmwareId: trimmed == null || trimmed.isEmpty,
    );
    _devices[idx] = updated;
    return updated;
  }

  @override
  Future<TbDeviceInfo> updateDeviceDetails(
    String deviceId, {
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
    String? firmwareId,
    bool updateFirmware = false,
  }) async {
    final idx = _devices.indexWhere((d) => d.id == deviceId);
    if (idx < 0) {
      throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'Device not found',
      );
    }
    final current = _devices[idx];
    final nextProfileName =
        (deviceProfileName != null && deviceProfileName.trim().isNotEmpty)
        ? deviceProfileName.trim()
        : current.type;
    final nextProfileId =
        (deviceProfileId != null && deviceProfileId.trim().isNotEmpty)
        ? deviceProfileId.trim()
        : _profileIdForType(nextProfileName);
    final trimmedFw = firmwareId?.trim();
    final updated = current.copyWith(
      name: name.trim(),
      label: label?.trim() ?? current.label,
      type: nextProfileName,
      deviceProfileId: nextProfileId,
      deviceProfileName: nextProfileName,
      firmwareId: updateFirmware ? trimmedFw : current.firmwareId,
      clearFirmwareId:
          updateFirmware && (trimmedFw == null || trimmedFw.isEmpty),
    );
    _devices[idx] = updated;
    return updated;
  }
}
