import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';

/// REST telemetry & attributes boundary (with strict data types & 404-only history fallback).
abstract interface class TelemetryRepository {
  Future<List<TbAttributeEntry>> getAttributes(
    EntityId entityId,
    TbAttributeScope scope,
  );

  Future<void> saveAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    Map<String, dynamic> attributes,
  );

  Future<void> deleteAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    List<String> keys,
  );

  Future<Map<String, TbTsPoint>> getLatestTimeseries(
    EntityId entityId, {
    List<String>? keys,
  });

  Future<Map<String, List<TbTsPoint>>> getTimeseriesHistory(
    TbTsHistoryQuery query, {
    CancelToken? cancelToken,
  });
}

final class RestTelemetryRepository implements TelemetryRepository {
  RestTelemetryRepository({
    required TbApiClient client,
    this.maxCachedKeyEntities = 100,
  }) : _client = client;

  final TbApiClient _client;
  final int maxCachedKeyEntities;

  /// Remembers that `/values/timeseries/history` answered HTTP 404 on this
  /// server so subsequent retries and range switches skip the dead probe.
  bool _historyEndpointUnsupported = false;

  /// Short-lived LRU cache of discovered timeseries keys per entity so history
  /// fetches reuse keys already returned by `getLatestTimeseries` or a prior
  /// discovery instead of spending an extra `/keys/timeseries` RTT.
  static const Duration _keysCacheTtl = Duration(minutes: 2);
  final Map<String, ({List<String> keys, DateTime cachedAt})> _cachedKeysById =
      {};
  final Map<String, Future<List<String>>> _inFlightKeyDiscovery = {};
  final Map<String, Future<List<String>>> _inFlightLatestKeys = {};

  @visibleForTesting
  int get cachedKeysCount => _cachedKeysById.length;

  @visibleForTesting
  bool hasCachedKeysFor(EntityId id) =>
      _cachedKeysById.containsKey(_entityCacheKey(id));

  String _entityCacheKey(EntityId id) => '${id.entityType.wireValue}:${id.id}';

  List<String>? _readCachedKeys(EntityId entityId) {
    final cacheKey = _entityCacheKey(entityId);
    final entry = _cachedKeysById.remove(cacheKey);
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > _keysCacheTtl) {
      return null;
    }
    _cachedKeysById[cacheKey] = entry;
    return entry.keys;
  }

  void _rememberKeys(EntityId entityId, Iterable<String> keys) {
    final cleaned = keys
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (cleaned.isEmpty) return;
    final cacheKey = _entityCacheKey(entityId);
    _cachedKeysById.remove(cacheKey);
    _cachedKeysById[cacheKey] = (
      keys: List<String>.unmodifiable(cleaned),
      cachedAt: DateTime.now(),
    );
    while (_cachedKeysById.length > maxCachedKeyEntities) {
      _cachedKeysById.remove(_cachedKeysById.keys.first);
    }
  }

  @override
  Future<List<TbAttributeEntry>> getAttributes(
    EntityId entityId,
    TbAttributeScope scope, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<List<dynamic>>(
      '/api/plugins/telemetry/${entityId.entityType.wireValue}/${entityId.id}/values/attributes/${scope.wireValue}',
      cancelToken: cancelToken,
    );
    final list = response.data ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map((e) => TbAttributeEntry.fromJson(e, scope: scope))
        .toList(growable: false);
  }

  @override
  Future<void> saveAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    Map<String, dynamic> attributes,
  ) async {
    // The API only accepts SERVER_SCOPE|SHARED_SCOPE; client attributes are
    // owned by the device. Fail fast like the Demo repository does.
    if (!scope.isWritableViaRest) {
      throw const TbFailure(
        type: TbFailureType.validation,
        message: 'Client scope attributes are read-only',
      );
    }
    await _client.post<void>(
      '/api/plugins/telemetry/${entityId.entityType.wireValue}/${entityId.id}/attributes/${scope.wireValue}',
      data: attributes,
    );
  }

  @override
  Future<void> deleteAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    List<String> keys,
  ) async {
    await _client.delete<void>(
      '/api/plugins/telemetry/${entityId.entityType.wireValue}/${entityId.id}/${scope.wireValue}',
      queryParameters: <String, dynamic>{'keys': keys.join(',')},
    );
  }

  @override
  Future<Map<String, TbTsPoint>> getLatestTimeseries(
    EntityId entityId, {
    List<String>? keys,
    CancelToken? cancelToken,
  }) async {
    final isUnfiltered = keys == null || keys.isEmpty;
    final cacheKey = _entityCacheKey(entityId);
    final keysCompleter = isUnfiltered ? Completer<List<String>>() : null;
    if (keysCompleter != null) {
      _inFlightLatestKeys[cacheKey] = keysCompleter.future;
    }

    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/api/plugins/telemetry/${entityId.entityType.wireValue}/${entityId.id}/values/timeseries',
        queryParameters: <String, dynamic>{
          if (!isUnfiltered) 'keys': keys.join(','),
          'useStrictDataTypes': true,
        },
        cancelToken: cancelToken,
      );
      final parsed = _parseSeriesMap(
        response.data ?? const <String, dynamic>{},
      );
      final latest = <String, TbTsPoint>{
        for (final entry in parsed.entries)
          if (entry.value.isNotEmpty) entry.key: entry.value.first,
      };
      // An unfiltered latest-values response returns every timeseries key with
      // data for this entity; cache them so history calls skip /keys/timeseries.
      if (isUnfiltered && latest.isNotEmpty) {
        _rememberKeys(entityId, latest.keys);
      }
      if (keysCompleter != null && !keysCompleter.isCompleted) {
        keysCompleter.complete(latest.keys.toList(growable: false));
      }
      return latest;
    } catch (_) {
      if (keysCompleter != null && !keysCompleter.isCompleted) {
        keysCompleter.complete(const <String>[]);
      }
      rethrow;
    } finally {
      if (keysCompleter != null &&
          identical(_inFlightLatestKeys[cacheKey], keysCompleter.future)) {
        _inFlightLatestKeys.remove(cacheKey);
      }
    }
  }

  Future<List<String>> _discoverTimeseriesKeys(
    EntityId entityId, {
    CancelToken? cancelToken,
  }) async {
    final cached = _readCachedKeys(entityId);
    if (cached != null) return cached;

    final cacheKey = _entityCacheKey(entityId);
    final pendingLatest = _inFlightLatestKeys[cacheKey];
    if (pendingLatest != null) {
      final latestKeys = await pendingLatest;
      if (latestKeys.isNotEmpty) return latestKeys;
    }

    final existing = _inFlightKeyDiscovery[cacheKey];
    if (existing != null) return existing;

    final future = () async {
      try {
        final response = await _client.get<dynamic>(
          '/api/plugins/telemetry/${entityId.entityType.wireValue}/${entityId.id}/keys/timeseries',
          cancelToken: cancelToken,
        );
        // A non-list body (sparse/odd payload) means "no keys", not a crash.
        final data = response.data;
        if (data is! List) return const <String>[];
        final keys = data
            .whereType<String>()
            .map((k) => k.trim())
            .where((k) => k.isNotEmpty)
            .toList(growable: false);
        _rememberKeys(entityId, keys);
        return keys;
      } on TbFailure catch (e) {
        if (e.type == TbFailureType.notFound) return const <String>[];
        rethrow;
      } finally {
        _inFlightKeyDiscovery.remove(cacheKey);
      }
    }();
    _inFlightKeyDiscovery[cacheKey] = future;
    return future;
  }

  @override
  Future<Map<String, List<TbTsPoint>>> getTimeseriesHistory(
    TbTsHistoryQuery query, {
    CancelToken? cancelToken,
  }) async {
    final resolvedKeys = query.keys.isNotEmpty
        ? query.keys
        : await _discoverTimeseriesKeys(
            query.entityId,
            cancelToken: cancelToken,
          );
    if (resolvedKeys.isEmpty) {
      return const <String, List<TbTsPoint>>{};
    }

    final baseParams = <String, dynamic>{
      'keys': resolvedKeys.join(','),
      'startTs': query.startTs,
      'endTs': query.endTs,
      if (query.intervalMs > 0) 'interval': query.intervalMs,
      'limit': query.limit,
      'agg': query.agg.wireValue,
      'orderBy': 'ASC',
      'useStrictDataTypes': true,
    };

    final entityPath =
        '/api/plugins/telemetry/${query.entityId.entityType.wireValue}/${query.entityId.id}/values/timeseries';

    if (_historyEndpointUnsupported) {
      final response = await _client.get<Map<String, dynamic>>(
        entityPath,
        queryParameters: baseParams,
        cancelToken: cancelToken,
      );
      return _parseSeriesMap(response.data ?? const <String, dynamic>{});
    }

    try {
      final response = await _client.get<Map<String, dynamic>>(
        '$entityPath/history',
        queryParameters: baseParams,
        cancelToken: cancelToken,
      );
      return _parseSeriesMap(response.data ?? const <String, dynamic>{});
    } on TbFailure catch (e) {
      // HTTP 404 ONLY fallback for pre-4.4 servers; never retry on 400/403.
      if (e.type != TbFailureType.notFound) rethrow;
      _historyEndpointUnsupported = true;
      final fallback = await _client.get<Map<String, dynamic>>(
        entityPath,
        queryParameters: baseParams,
        cancelToken: cancelToken,
      );
      return _parseSeriesMap(fallback.data ?? const <String, dynamic>{});
    }
  }

  Map<String, List<TbTsPoint>> _parseSeriesMap(Map<String, dynamic> raw) {
    final out = <String, List<TbTsPoint>>{};
    for (final entry in raw.entries) {
      final value = entry.value;
      final list = value is List<dynamic> ? value : const <dynamic>[];
      out[entry.key] = list
          .whereType<Map<String, dynamic>>()
          .map(TbTsPoint.fromJson)
          .toList(growable: false);
    }
    return out;
  }
}

final class DemoTelemetryRepository implements TelemetryRepository {
  DemoTelemetryRepository(List<MockDevice> devices)
    : _devices = devices,
      _attributes = {
        for (final entry in demoDeviceAttributes.entries)
          entry.key: {
            for (final scopeEntry in entry.value.entries)
              scopeEntry.key: List<TbAttributeEntry>.from(scopeEntry.value),
          },
      };

  final List<MockDevice> _devices;
  final Map<String, Map<TbAttributeScope, List<TbAttributeEntry>>> _attributes;

  @override
  Future<List<TbAttributeEntry>> getAttributes(
    EntityId entityId,
    TbAttributeScope scope,
  ) async {
    return List<TbAttributeEntry>.unmodifiable(
      _attributes[entityId.id]?[scope] ?? const [],
    );
  }

  @override
  Future<void> saveAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    Map<String, dynamic> attributes,
  ) async {
    if (!scope.isWritableViaRest) {
      throw const TbFailure(
        type: TbFailureType.validation,
        message: 'Client scope attributes are read-only',
      );
    }
    final scopeMap = _attributes.putIfAbsent(entityId.id, () => {});
    final list = scopeMap.putIfAbsent(scope, () => []);
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final entry in attributes.entries) {
      list.removeWhere((a) => a.key == entry.key);
      list.add(
        TbAttributeEntry(
          key: entry.key,
          value: entry.value,
          lastUpdateTs: now,
          scope: scope,
        ),
      );
    }
  }

  @override
  Future<void> deleteAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    List<String> keys,
  ) async {
    final list = _attributes[entityId.id]?[scope];
    list?.removeWhere((a) => keys.contains(a.key));
  }

  @override
  Future<Map<String, TbTsPoint>> getLatestTimeseries(
    EntityId entityId, {
    List<String>? keys,
  }) async {
    final dev = _devices.where((d) => d.id == entityId.id).firstOrNull;
    if (dev == null) return const {};
    final now = DateTime.now().millisecondsSinceEpoch;
    final out = <String, TbTsPoint>{};
    for (final entry in dev.telemetry.entries) {
      if (keys != null && keys.isNotEmpty && !keys.contains(entry.key)) {
        continue;
      }
      final numMatch = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(entry.value);
      final numVal = numMatch != null
          ? double.tryParse(numMatch.group(0)!)
          : null;
      out[entry.key] = TbTsPoint(
        ts: now,
        rawValue: entry.value,
        numericValue: numVal,
      );
    }
    return out;
  }

  @override
  Future<Map<String, List<TbTsPoint>>> getTimeseriesHistory(
    TbTsHistoryQuery query, {
    CancelToken? cancelToken,
  }) async {
    List<String> keys = query.keys;
    if (keys.isEmpty) {
      final dev = _devices.where((d) => d.id == query.entityId.id).firstOrNull;
      if (dev != null && dev.telemetry.isNotEmpty) {
        keys = dev.telemetry.entries
            .where((e) => RegExp(r'-?\d+(?:\.\d+)?').hasMatch(e.value))
            .map((e) => e.key)
            .toList(growable: false);
      }
      if (keys.isEmpty) {
        keys = const ['temperature', 'humidity'];
      }
    }
    return buildDemoTelemetryHistory(
      keys: keys,
      startTs: query.startTs,
      endTs: query.endTs,
    );
  }
}
