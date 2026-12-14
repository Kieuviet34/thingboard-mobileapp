import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/map_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/paged_list_notifier.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/dashboard_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/dashboard_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/map_config_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';

final dashboardRepositoryProvider = Provider<DashboardRepository>((ref) {
  final sessionScope = ref.watch(
    serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
  );
  if (sessionScope.$1 == SessionMode.demo) {
    return DemoDashboardRepository(ref.read(dashboardsProvider));
  }
  return RestDashboardRepository(client: ref.watch(tbApiClientProvider));
});

/// Resolves the active tile layer specification (defaulting to OpenStreetMap
/// `https://tile.openstreetmap.org/{z}/{x}/{y}.png`) for dashboard map views.
final dashboardMapTileLayerProvider = Provider.autoDispose
    .family<MapTileLayerSpec, bool>((ref, isDark) {
      final mapConfig = ref.watch(mapConfigProvider);
      return mapConfig.resolveTileLayer(isDark: isDark);
    });

/// Single mapped entity pin rendered on a dashboard OpenStreetMap view.
@immutable
class DashboardMapPin {
  const DashboardMapPin({
    required this.entityId,
    required this.label,
    required this.geoPoint,
    this.primaryMetric,
    this.isActive = true,
    this.tone = SensorReadingTone.normal,
  });

  final EntityId entityId;
  final String label;
  final SensorGeoPoint geoPoint;
  final String? primaryMetric;
  final bool isActive;
  final SensorReadingTone tone;

  DashboardMapPin copyWith({
    SensorGeoPoint? geoPoint,
    String? primaryMetric,
    bool? isActive,
    SensorReadingTone? tone,
  }) {
    return DashboardMapPin(
      entityId: entityId,
      label: label,
      geoPoint: geoPoint ?? this.geoPoint,
      primaryMetric: primaryMetric ?? this.primaryMetric,
      isActive: isActive ?? this.isActive,
      tone: tone ?? this.tone,
    );
  }
}

/// Paginated dashboards list controller with `_requestSeq` + `CancelToken` race guard.
class DashboardsNotifier extends PagedListNotifier<TbDashboardInfo, String?> {
  @override
  String get queryName => 'dashboard';

  @override
  Future<PageData<TbDashboardInfo>> fetchPage(
    int page,
    String? arg,
    CancelToken cancelToken,
  ) async {
    final authState = ref.read(authProvider).valueOrNull;
    final session = authState is AuthAuthenticated ? authState.session : null;
    final repo = ref.read(dashboardRepositoryProvider);
    final result = await repo.getDashboards(
      PageQuery(page: page, pageSize: 20, textSearch: arg),
      authority: session?.authority,
      customerId: session?.customerId,
      cancelToken: cancelToken,
    );

    // Starred flags come from a separate, optional capability; ignore errors.
    Set<String> starredIds = const <String>{};
    try {
      final userDashboards = await repo.getLastVisitedDashboards();
      starredIds = userDashboards.starred.map((e) => e.id).toSet();
    } catch (_) {
      // Optional PE 4.4 capability; ignore errors.
    }
    if (starredIds.isEmpty) return result;

    return PageData<TbDashboardInfo>(
      data: [
        for (final d in result.data)
          starredIds.contains(d.id) && !d.isStarred
              ? d.copyWith(isStarred: true)
              : d,
      ],
      totalPages: result.totalPages,
      totalElements: result.totalElements,
      hasNext: result.hasNext,
    );
  }

  Future<void> toggleStar(String dashboardId) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final idx = current.items.indexWhere((d) => d.id == dashboardId);
    if (idx == -1) return;

    final target = current.items[idx];
    final nextStarred = !target.isStarred;
    final updatedItems = List<TbDashboardInfo>.from(current.items);
    updatedItems[idx] = target.copyWith(isStarred: nextStarred);
    state = AsyncData(current.copyWith(items: updatedItems));

    try {
      await ref
          .read(dashboardRepositoryProvider)
          .reportDashboardAction(dashboardId, nextStarred ? 'STAR' : 'UNSTAR');
      ref.invalidate(userDashboardsInfoProvider);
    } catch (_) {
      // Rollback on failure.
      state = AsyncData(current);
      rethrow;
    }
  }
}

final dashboardsListProvider = AsyncNotifierProvider.autoDispose
    .family<DashboardsNotifier, PagedListState<TbDashboardInfo>, String?>(
      DashboardsNotifier.new,
    );

final homeDashboardProvider = FutureProvider.autoDispose<TbHomeDashboardInfo?>((
  ref,
) {
  return ref.watch(dashboardRepositoryProvider).getHomeDashboardInfo();
});

final userDashboardsInfoProvider =
    FutureProvider.autoDispose<UserDashboardsInfo>((ref) {
      return ref.watch(dashboardRepositoryProvider).getLastVisitedDashboards();
    });

final dashboardDetailsProvider = FutureProvider.autoDispose
    .family<TbDashboard, String>((ref, id) async {
      final repo = ref.watch(dashboardRepositoryProvider);
      final dashboard = await repo.getDashboardById(id);
      return dashboard;
    });

typedef _TelemetryTarget = ({EntityId id, String? name});

/// Resolves the concrete telemetry [EntityId] for a dashboard, supporting
/// widget-referenced aliases, 404 skipping for deleted devices, active-telemetry
/// probing across multi-device dashboards, and dynamic `deviceType` aliases.
/// [name] is only set when a device list was already loaded (no extra request).
final _dashboardTelemetryTargetProvider = FutureProvider.autoDispose
    .family<_TelemetryTarget, String>((ref, dashboardId) async {
      final dashboard = await ref.watch(
        dashboardDetailsProvider(dashboardId).future,
      );
      final mode = ref.watch(serverConfigProvider.select((s) => s.mode));
      final candidates = dashboard.resolveCandidateTelemetryEntities();

      if (mode != SessionMode.live) {
        return (
          id:
              candidates.firstOrNull ??
              EntityId(entityType: EntityType.dashboard, id: dashboard.info.id),
          name: null,
        );
      }

      EntityId? firstExistingCandidate;
      if (candidates.isNotEmpty) {
        final telemetryRepo = ref.watch(telemetryRepositoryProvider);
        for (final candidate in candidates) {
          try {
            final latest = await telemetryRepo.getLatestTimeseries(candidate);
            firstExistingCandidate ??= candidate;
            if (latest.isNotEmpty) {
              return (id: candidate, name: null);
            }
          } on TbFailure catch (e) {
            if (e.type == TbFailureType.notFound) {
              continue;
            }
            firstExistingCandidate ??= candidate;
          } catch (_) {
            firstExistingCandidate ??= candidate;
          }
        }
      }

      final aliasFilter = dashboard.extractDynamicDeviceAliasFilter();
      if (aliasFilter != null) {
        try {
          final page = await ref
              .watch(deviceRepositoryProvider)
              .getDevices(
                const PageQuery(page: 0, pageSize: 10),
                TbDeviceQuery(
                  deviceType: aliasFilter.deviceType,
                  textSearch: aliasFilter.nameSearch,
                ),
              );
          if (page.data.isNotEmpty) {
            final chosen =
                page.data.where((d) => d.active).firstOrNull ?? page.data.first;
            return (
              id: EntityId(entityType: EntityType.device, id: chosen.id),
              name: chosen.name,
            );
          }
        } catch (_) {
          // Fall through if dynamic device lookup fails.
        }
      }

      if (firstExistingCandidate != null) {
        return (id: firstExistingCandidate, name: null);
      }

      if (candidates.any((c) => c.entityType == EntityType.device)) {
        try {
          final page = await ref
              .watch(deviceRepositoryProvider)
              .getDevices(
                const PageQuery(page: 0, pageSize: 10),
                const TbDeviceQuery(),
              );
          if (page.data.isNotEmpty) {
            final chosen =
                page.data.where((d) => d.active).firstOrNull ?? page.data.first;
            return (
              id: EntityId(entityType: EntityType.device, id: chosen.id),
              name: chosen.name,
            );
          }
        } catch (_) {
          // Fall through to dashboard entity ID.
        }
      }

      return (
        id: EntityId(entityType: EntityType.dashboard, id: dashboard.info.id),
        name: null,
      );
    });

final dashboardTelemetryEntityProvider = FutureProvider.autoDispose
    .family<EntityId, String>((ref, dashboardId) async {
      return (await ref.watch(
        _dashboardTelemetryTargetProvider(dashboardId).future,
      )).id;
    });

/// Display name of the resolved telemetry target, or null when unknown.
final dashboardTargetNameProvider = Provider.autoDispose
    .family<String?, String>((ref, dashboardId) {
      return ref
          .watch(_dashboardTelemetryTargetProvider(dashboardId))
          .valueOrNull
          ?.name;
    });

/// Resolves all mapped entity pins for dashboards declaring map/GPS widgets,
/// supporting static candidate entities and dynamic `deviceType`/`entityName` aliases.
final dashboardMapPinsProvider = FutureProvider.autoDispose
    .family<List<DashboardMapPin>, String>((ref, dashboardId) async {
      final cancelToken = CancelToken();
      ref.onDispose(() => cancelToken.cancel('Dashboard map pins disposed'));

      final dashboard = await ref.watch(
        dashboardDetailsProvider(dashboardId).future,
      );
      if (!dashboard.hasMapWidget || cancelToken.isCancelled) {
        return const <DashboardMapPin>[];
      }

      final mode = ref.watch(serverConfigProvider.select((s) => s.mode));
      final telemetryRepo = ref.watch(telemetryRepositoryProvider);

      final targets = <({EntityId id, String label, bool isActive})>[];
      final seenIds = <String>{};

      for (final candidate in dashboard.resolveCandidateTelemetryEntities()) {
        if (seenIds.add(candidate.id)) {
          targets.add((
            id: candidate,
            label: dashboard.info.title,
            isActive: true,
          ));
        }
      }

      final aliasFilter = dashboard.extractDynamicDeviceAliasFilter();
      if (mode == SessionMode.live &&
          aliasFilter != null &&
          !cancelToken.isCancelled) {
        try {
          final page = await ref
              .watch(deviceRepositoryProvider)
              .getDevices(
                const PageQuery(page: 0, pageSize: 20),
                TbDeviceQuery(
                  deviceType: aliasFilter.deviceType,
                  textSearch: aliasFilter.nameSearch,
                ),
                cancelToken: cancelToken,
              );
          for (final device in page.data) {
            if (seenIds.add(device.id)) {
              targets.add((
                id: EntityId(entityType: EntityType.device, id: device.id),
                label: device.name,
                isActive: device.active,
              ));
            }
          }
        } catch (_) {
          // Ignore optional device-list lookup failure.
        }
      }

      if (targets.isEmpty || cancelToken.isCancelled) {
        return const <DashboardMapPin>[];
      }

      const latKeys = <String>{'latitude', 'lat', 'ypos', 'y_pos'};
      const lonKeys = <String>{'longitude', 'lon', 'lng', 'xpos', 'x_pos'};

      Future<DashboardMapPin?> fetchPin(
        ({EntityId id, String label, bool isActive}) target,
      ) async {
        if (cancelToken.isCancelled) return null;
        try {
          Future<Map<String, TbTsPoint>> fetchLatest() =>
              telemetryRepo is RestTelemetryRepository
              ? telemetryRepo.getLatestTimeseries(
                  target.id,
                  cancelToken: cancelToken,
                )
              : telemetryRepo.getLatestTimeseries(target.id);

          Future<List<TbAttributeEntry>> fetchAttrs(
            TbAttributeScope scope, {
            bool optional = false,
          }) async {
            try {
              return telemetryRepo is RestTelemetryRepository
                  ? await telemetryRepo.getAttributes(
                      target.id,
                      scope,
                      cancelToken: cancelToken,
                    )
                  : await telemetryRepo.getAttributes(target.id, scope);
            } catch (_) {
              if (optional) return const <TbAttributeEntry>[];
              rethrow;
            }
          }

          final results = await Future.wait<Object>([
            fetchLatest(),
            fetchAttrs(TbAttributeScope.serverScope),
            fetchAttrs(TbAttributeScope.sharedScope),
            fetchAttrs(TbAttributeScope.clientScope, optional: true),
          ]);
          if (cancelToken.isCancelled) return null;

          final latest = results[0] as Map<String, TbTsPoint>;
          final serverAttrs = results[1] as List<TbAttributeEntry>;
          final sharedAttrs = results[2] as List<TbAttributeEntry>;
          final clientAttrs = results[3] as List<TbAttributeEntry>;

          var maxAttrCoordTs = 0;
          final mergedAttributes = <String, Object?>{};
          for (final entry in [
            ...clientAttrs,
            ...sharedAttrs,
            ...serverAttrs,
          ]) {
            mergedAttributes[entry.key] = entry.value;
            final lower = entry.key.toLowerCase();
            if ((latKeys.contains(lower) || lonKeys.contains(lower)) &&
                entry.lastUpdateTs > maxAttrCoordTs) {
              maxAttrCoordTs = entry.lastUpdateTs;
            }
          }

          var maxTsCoordTs = 0;
          for (final entry in latest.entries) {
            final lower = entry.key.toLowerCase();
            if ((latKeys.contains(lower) || lonKeys.contains(lower)) &&
                entry.value.ts > maxTsCoordTs) {
              maxTsCoordTs = entry.value.ts;
            }
          }

          final geoAttributes = <String, Object?>{...mergedAttributes};
          if (maxTsCoordTs > maxAttrCoordTs) {
            geoAttributes.removeWhere((k, _) {
              final lower = k.toLowerCase();
              return latKeys.contains(lower) || lonKeys.contains(lower);
            });
          }

          final geoPoint = SensorTelemetryInterpreter.extractGeoPoint(
            attributes: geoAttributes,
            latestTelemetry: latest,
          );
          if (geoPoint == null) return null;

          final interpreted = SensorTelemetryInterpreter.interpret(
            latest: latest,
            attributes: mergedAttributes,
          );
          final primaryMetric =
              interpreted.waterLevel?.formattedLevel ??
              interpreted.kpiItems.firstOrNull?.value;

          return DashboardMapPin(
            entityId: target.id,
            label: target.label,
            geoPoint: geoPoint,
            primaryMetric: primaryMetric,
            isActive: target.isActive,
            tone: interpreted.overallTone,
          );
        } on TbFailure catch (e) {
          if (e.type == TbFailureType.notFound || e.isCancelled) {
            return null;
          }
          return null;
        } catch (_) {
          return null;
        }
      }

      const batchSize = 6;
      final pins = <DashboardMapPin>[];
      for (var i = 0; i < targets.length; i += batchSize) {
        if (cancelToken.isCancelled) break;
        final end = (i + batchSize > targets.length)
            ? targets.length
            : i + batchSize;
        final batch = await Future.wait(targets.sublist(i, end).map(fetchPin));
        for (final pin in batch) {
          if (pin != null) pins.add(pin);
        }
      }

      return pins;
    });
