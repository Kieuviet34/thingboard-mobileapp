import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/dashboard_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/dashboard_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_dashboard_map_card.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_simplified_telemetry_view.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';
import 'package:url_launcher/url_launcher.dart';

/// Supported time-window presets for dashboard telemetry trend charts.
enum DashboardTimeWindow {
  h1('1h', Duration(hours: 1)),
  h4('4h', Duration(hours: 4)),
  h24('24h', Duration(hours: 24)),
  d7('7d', Duration(days: 7));

  const DashboardTimeWindow(this.label, this.duration);

  final String label;
  final Duration duration;
}

/// Live ThingsBoard dashboard viewer with simplified telemetry gauges,
/// OpenStreetMap live map card, single readable trend chart, battery usage %,
/// concise firmware state, time-window switching, fullscreen mode, and browser handoff.
class DashboardDetailsPage extends ConsumerStatefulWidget {
  const DashboardDetailsPage({
    super.key,
    required this.dashboardId,
    this.embedded = false,
    this.onOpenExternal,
  });

  final String dashboardId;

  /// When `true` (e.g. right pane of tablet 2-pane layout), omits top-level
  /// back navigation and duplicate `Hero` tag.
  final bool embedded;

  /// Optional external URL launcher override for deterministic testing.
  final Future<bool> Function(Uri uri)? onOpenExternal;

  @override
  ConsumerState<DashboardDetailsPage> createState() =>
      _DashboardDetailsPageState();
}

class _DashboardDetailsPageState extends ConsumerState<DashboardDetailsPage> {
  static final RegExp _numPattern = RegExp(r'-?\d+(?:\.\d+)?');
  static const Set<String> _coordKeys = <String>{
    'latitude',
    'longitude',
    'lat',
    'lon',
    'lng',
    'xpos',
    'ypos',
  };

  bool _isFullscreen = false;
  DashboardTimeWindow _timeWindow = DashboardTimeWindow.h24;
  String? _lastVisitedId;
  List<String> _liveKeys = const <String>[];

  @override
  void initState() {
    super.initState();
    _recordVisit(widget.dashboardId);
  }

  @override
  void didUpdateWidget(covariant DashboardDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dashboardId != widget.dashboardId) {
      _isFullscreen = false;
      _timeWindow = DashboardTimeWindow.h24;
      _liveKeys = const <String>[];
      _recordVisit(widget.dashboardId);
    }
  }

  void _syncStableKeys(Iterable<String> nextKeys) {
    final sorted = nextKeys.toList()..sort();
    if (!listEquals(_liveKeys, sorted)) {
      _liveKeys = List<String>.unmodifiable(sorted);
    }
  }

  void _recordVisit(String id) {
    if (_lastVisitedId == id) return;
    _lastVisitedId = id;
    Future<void>.microtask(() async {
      if (!mounted) return;
      try {
        await ref
            .read(dashboardRepositoryProvider)
            .reportDashboardAction(id, 'VISIT');
        if (mounted) {
          ref.invalidate(userDashboardsInfoProvider);
        }
      } catch (_) {
        // Best-effort analytics hook; never fail detail view.
      }
    });
  }

  Future<void> _selectTimeWindow(
    DashboardTimeWindow next,
    EntityId? entityId,
  ) async {
    if (next == _timeWindow) return;
    setState(() => _timeWindow = next);
    if (entityId == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final startTs = now - next.duration.inMilliseconds;
    await ref
        .read(entityTelemetryHistoryProvider(entityId).notifier)
        .loadRange(
          TbTsHistoryQuery(
            entityId: entityId,
            keys: _liveKeys,
            startTs: startTs,
            endTs: now,
          ),
        );
  }

  Future<void> _openInBrowser() async {
    final baseUrl = ref.read(serverConfigProvider).baseUrl;
    final uri = Uri.parse(baseUrl).resolve('dashboards/${widget.dashboardId}');
    final launched = widget.onOpenExternal != null
        ? await widget.onOpenExternal!(uri)
        : await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!launched && mounted) {
      final l10n = context.l10n;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.tr('Không thể mở trình duyệt', 'Unable to open browser'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final dashboardAsync = ref.watch(
      dashboardDetailsProvider(widget.dashboardId),
    );
    final mode = ref.watch(serverConfigProvider.select((s) => s.mode));
    final isWsOnline = ref.watch(wsStableLiveProvider);
    final isDemo = mode == SessionMode.demo;
    final isLiveActive = isDemo || isWsOnline;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final titleText =
        dashboardAsync.valueOrNull?.info.title ?? l10n.dashboardsTitle;

    final titleBadge = Container(
      padding: DesignTokens.paddingXs,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: DesignTokens.borderRadiusSmall,
      ),
      child: TbIcon(
        TbIconKind.dashboardTile,
        size: DesignTokens.iconSmall,
        color: scheme.onPrimaryContainer,
      ),
    );

    final actionButtons = <Widget>[
      IconButton(
        tooltip: l10n.tr('Mở trong trình duyệt', 'Open in browser'),
        constraints: const BoxConstraints(
          minWidth: DesignTokens.minTouchTarget,
          minHeight: DesignTokens.minTouchTarget,
        ),
        icon: const Icon(Icons.open_in_new_rounded),
        onPressed: _openInBrowser,
      ),
      IconButton(
        tooltip: l10n.tr('Toàn màn hình', 'Fullscreen'),
        constraints: const BoxConstraints(
          minWidth: DesignTokens.minTouchTarget,
          minHeight: DesignTokens.minTouchTarget,
        ),
        icon: const Icon(Icons.fullscreen_rounded),
        onPressed: () => setState(() => _isFullscreen = true),
      ),
    ];

    final scrollPadding = EdgeInsets.fromLTRB(
      DesignTokens.spacing16,
      DesignTokens.spacing16,
      DesignTokens.spacing16,
      DesignTokens.bottomScrollPadding(context),
    );

    return Scaffold(
      appBar: (_isFullscreen || widget.embedded)
          ? null
          : TbAppBar(
              title: Row(
                children: [
                  Hero(
                    tag: 'dashboard-${widget.dashboardId}',
                    child: titleBadge,
                  ),
                  const SizedBox(width: DesignTokens.spacing8),
                  Expanded(
                    child: Text(
                      titleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              actions: actionButtons,
            ),
      floatingActionButton: _isFullscreen
          ? FloatingActionButton.small(
              tooltip: l10n.tr('Thoát toàn màn hình', 'Exit fullscreen'),
              onPressed: () => setState(() => _isFullscreen = false),
              child: const Icon(Icons.fullscreen_exit_rounded),
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: dashboardAsync.when(
          loading: () => SingleChildScrollView(
            padding: scrollPadding,
            child: const TbShimmerList(itemCount: 3),
          ),
          error: (error, _) => TbEmptyState(
            icon: TbIconKind.dashboardTile,
            title: l10n.failedToLoad,
            subtitle: error is TbFailure ? error.message : null,
            actionLabel: l10n.retry,
            isError: true,
            onAction: () =>
                ref.invalidate(dashboardDetailsProvider(widget.dashboardId)),
          ),
          data: (dashboard) {
            final EntityId? entityId = isDemo
                ? (dashboard.resolveStaticTelemetryEntity() ??
                      EntityId(
                        entityType: EntityType.dashboard,
                        id: dashboard.info.id,
                      ))
                : ref
                      .watch(
                        dashboardTelemetryEntityProvider(widget.dashboardId),
                      )
                      .valueOrNull;

            if (entityId == null) {
              return SingleChildScrollView(
                padding: scrollPadding,
                child: const TbShimmerList(itemCount: 3),
              );
            }

            final latestAsync = ref.watch(
              entityLatestTelemetryProvider(entityId),
            );
            final latestTelemetry = latestAsync.valueOrNull;
            final historyAsync = ref.watch(
              entityTelemetryHistoryProvider(entityId),
            );
            final history =
                historyAsync.valueOrNull ?? const <String, List<TbTsPoint>>{};

            final serverAttrs = entityId.entityType == EntityType.device
                ? (ref
                          .watch(
                            entityAttributesProvider((
                              id: entityId,
                              scope: TbAttributeScope.serverScope,
                            )),
                          )
                          .valueOrNull ??
                      const <TbAttributeEntry>[])
                : const <TbAttributeEntry>[];
            final sharedAttrs = entityId.entityType == EntityType.device
                ? (ref
                          .watch(
                            entityAttributesProvider((
                              id: entityId,
                              scope: TbAttributeScope.sharedScope,
                            )),
                          )
                          .valueOrNull ??
                      const <TbAttributeEntry>[])
                : const <TbAttributeEntry>[];
            final clientAttrs = entityId.entityType == EntityType.device
                ? (ref
                          .watch(
                            entityAttributesProvider((
                              id: entityId,
                              scope: TbAttributeScope.clientScope,
                            )),
                          )
                          .valueOrNull ??
                      const <TbAttributeEntry>[])
                : const <TbAttributeEntry>[];

            var maxAttrCoordTs = 0;
            final mergedAttributes = <String, Object?>{};
            for (final a in [...clientAttrs, ...sharedAttrs, ...serverAttrs]) {
              mergedAttributes[a.key] = a.value;
              if (_coordKeys.contains(a.key.toLowerCase()) &&
                  a.lastUpdateTs > maxAttrCoordTs) {
                maxAttrCoordTs = a.lastUpdateTs;
              }
            }

            _syncStableKeys(<String>{
              ...?latestTelemetry?.keys,
              ...history.keys,
            });

            final liveTelemetry = (isDemo || _liveKeys.isNotEmpty)
                ? ref
                      .watch(
                        liveEntityTelemetryProvider((
                          id: entityId,
                          keys: _liveKeys,
                        )),
                      )
                      .valueOrNull
                : null;

            final (mergedLatest, alignedHistory) = _buildMergedTelemetry(
              dashboard: dashboard,
              latestTelemetry: latestTelemetry,
              liveTelemetry: liveTelemetry,
              history: history,
            );

            var maxTsCoordTs = 0;
            for (final entry in mergedLatest.entries) {
              if (_coordKeys.contains(entry.key.toLowerCase()) &&
                  entry.value.ts > maxTsCoordTs) {
                maxTsCoordTs = entry.value.ts;
              }
            }
            if (maxTsCoordTs > maxAttrCoordTs) {
              mergedAttributes.removeWhere(
                (key, _) => _coordKeys.contains(key.toLowerCase()),
              );
            }

            final snapshot = SensorTelemetryInterpreter.interpret(
              latest: mergedLatest,
              history: alignedHistory,
              attributes: mergedAttributes,
              isVi: l10n.isVi,
            );

            final targetName = isDemo
                ? null
                : ref.watch(dashboardTargetNameProvider(widget.dashboardId));

            final mapPinsAsync = dashboard.hasMapWidget
                ? ref.watch(dashboardMapPinsProvider(widget.dashboardId))
                : null;
            final effectiveMapPins = _buildEffectiveMapPins(
              resolvedPins:
                  mapPinsAsync?.valueOrNull ?? const <DashboardMapPin>[],
              primaryEntityId: entityId,
              primaryLabel: targetName ?? dashboard.info.title,
              snapshot: snapshot,
            );

            final metricCount =
                (snapshot.waterLevel != null ? 1 : 0) +
                snapshot.kpiItems.length;
            final hasScalarTelemetry =
                snapshot.waterLevel != null ||
                snapshot.kpiItems.isNotEmpty ||
                snapshot.primaryTrends.isNotEmpty ||
                snapshot.batteryUsageTrend != null ||
                snapshot.firmware != null;
            final hasMapPins = effectiveMapPins.isNotEmpty;
            final hasRenderableTelemetry = hasScalarTelemetry || hasMapPins;
            final showMapAboveTelemetry =
                hasMapPins && (dashboard.hasMapWidget || !hasScalarTelemetry);

            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: scrollPadding,
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      _DashboardSummaryCard(
                        title: dashboard.info.title,
                        locationSubtitle: snapshot.geoPoint?.address,
                        targetName: targetName,
                        isDemo: isDemo,
                        isLiveActive: isLiveActive,
                        overallTone: snapshot.overallTone,
                        metricCount: metricCount,
                        lastUpdateTs: _lastUpdateTs(<TbTsPoint>[
                          ...?latestTelemetry?.values,
                          ...?liveTelemetry?.values,
                        ]),
                        timeWindow: _timeWindow,
                        onSelectWindow: (w) => _selectTimeWindow(w, entityId),
                        actions: widget.embedded && !_isFullscreen
                            ? actionButtons
                            : const <Widget>[],
                      ),
                      const SizedBox(height: DesignTokens.spacing16),
                      if (!hasRenderableTelemetry &&
                          (latestAsync.isLoading ||
                              (mapPinsAsync?.isLoading ?? false)))
                        const TbShimmerList(itemCount: 2)
                      else if (!hasRenderableTelemetry)
                        TbEmptyState(
                          icon: TbIconKind.dashboardTile,
                          title: l10n.tr(
                            'Bảng điều khiển web',
                            'Web dashboard',
                          ),
                          actionLabel: l10n.tr(
                            'Mở trong trình duyệt',
                            'Open in browser',
                          ),
                          onAction: _openInBrowser,
                        )
                      else ...[
                        if (showMapAboveTelemetry) ...[
                          TbDashboardMapCard(pins: effectiveMapPins),
                          if (hasScalarTelemetry)
                            const SizedBox(height: DesignTokens.spacing12),
                        ],
                        if (hasScalarTelemetry)
                          TbSimplifiedTelemetryView(
                            snapshot: snapshot,
                            windowLabel: _timeWindow.label,
                          ),
                        if (hasMapPins && !showMapAboveTelemetry) ...[
                          const SizedBox(height: DesignTokens.spacing12),
                          TbDashboardMapCard(pins: effectiveMapPins),
                        ],
                      ],
                    ]),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<DashboardMapPin> _buildEffectiveMapPins({
    required List<DashboardMapPin> resolvedPins,
    required EntityId primaryEntityId,
    required String primaryLabel,
    required SimplifiedTelemetrySnapshot snapshot,
  }) {
    final primaryGeo = snapshot.geoPoint;
    if (resolvedPins.isEmpty && primaryGeo == null) {
      return const <DashboardMapPin>[];
    }

    final primaryMetric =
        snapshot.waterLevel?.formattedLevel ??
        snapshot.kpiItems.firstOrNull?.value;

    if (resolvedPins.isEmpty) {
      return <DashboardMapPin>[
        DashboardMapPin(
          entityId: primaryEntityId,
          label: primaryLabel,
          geoPoint: primaryGeo!,
          primaryMetric: primaryMetric,
          tone: snapshot.overallTone,
        ),
      ];
    }

    if (primaryGeo == null) {
      return resolvedPins;
    }

    var updatedExisting = false;
    final mergedPins = <DashboardMapPin>[
      for (final pin in resolvedPins)
        if (pin.entityId == primaryEntityId)
          (() {
            updatedExisting = true;
            return pin.copyWith(
              geoPoint: primaryGeo,
              primaryMetric: primaryMetric ?? pin.primaryMetric,
              tone: snapshot.overallTone,
            );
          })()
        else
          pin,
    ];

    if (!updatedExisting) {
      mergedPins.insert(
        0,
        DashboardMapPin(
          entityId: primaryEntityId,
          label: primaryLabel,
          geoPoint: primaryGeo,
          primaryMetric: primaryMetric,
          tone: snapshot.overallTone,
        ),
      );
    }

    return mergedPins;
  }

  static String _normKey(String key) =>
      key.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');

  (Map<String, TbTsPoint>, Map<String, List<TbTsPoint>>) _buildMergedTelemetry({
    required TbDashboard dashboard,
    required Map<String, TbTsPoint>? latestTelemetry,
    required Map<String, TbTsPoint>? liveTelemetry,
    required Map<String, List<TbTsPoint>> history,
  }) {
    final merged = <String, TbTsPoint>{};
    final canonicalByNorm = <String, String>{};

    // 1. Seed with static dashboard summary metrics in declared order.
    for (final entry in dashboard.info.metrics.entries) {
      final match = _numPattern.firstMatch(entry.value);
      final numVal = match != null ? double.tryParse(match.group(0)!) : null;
      merged[entry.key] = TbTsPoint(
        ts: 0,
        rawValue: entry.value,
        numericValue: numVal,
      );
      canonicalByNorm[_normKey(entry.key)] = entry.key;
    }

    String? findExistingCanonical(String incomingKey) {
      final norm = _normKey(incomingKey);
      final exact = canonicalByNorm[norm];
      if (exact != null) return exact;
      for (final existing in canonicalByNorm.entries) {
        if (existing.key.contains(norm) || norm.contains(existing.key)) {
          return existing.value;
        }
      }
      return null;
    }

    void mergeMap(Map<String, TbTsPoint>? source) {
      if (source == null || source.isEmpty) return;
      final sortedEntries = source.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      for (final entry in sortedEntries) {
        final existingKey = findExistingCanonical(entry.key);
        if (existingKey != null) {
          merged[existingKey] = entry.value;
        } else {
          merged[entry.key] = entry.value;
          canonicalByNorm[_normKey(entry.key)] = entry.key;
        }
      }
    }

    // 2. Layer REST latest telemetry, then live WebSocket updates while keeping stable key order.
    mergeMap(latestTelemetry);
    mergeMap(liveTelemetry);

    // 3. Fallback to history endpoints if latest/static maps are empty.
    if (merged.isEmpty && history.isNotEmpty) {
      final sortedHist = history.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      for (final entry in sortedHist) {
        final lastPt = entry.value.lastOrNull;
        if (lastPt != null) {
          merged[entry.key] = lastPt;
          canonicalByNorm[_normKey(entry.key)] = entry.key;
        }
      }
    }

    // 4. Align history keys with canonical merged keys so trend curves resolve cleanly.
    final alignedHistory = <String, List<TbTsPoint>>{...history};
    for (final entry in history.entries) {
      final canonical = findExistingCanonical(entry.key);
      if (canonical != null && !alignedHistory.containsKey(canonical)) {
        alignedHistory[canonical] = entry.value;
      }
    }

    return (merged, alignedHistory);
  }
}

int? _lastUpdateTs(Iterable<TbTsPoint> points) {
  final times = points.map((p) => p.ts).where((t) => t > 0);
  return times.isEmpty ? null : times.reduce((a, b) => a > b ? a : b);
}

class _DashboardSummaryCard extends StatelessWidget {
  const _DashboardSummaryCard({
    required this.title,
    this.locationSubtitle,
    required this.targetName,
    required this.isDemo,
    required this.isLiveActive,
    required this.overallTone,
    required this.metricCount,
    required this.lastUpdateTs,
    required this.timeWindow,
    required this.onSelectWindow,
    required this.actions,
  });

  static final DateFormat _timeFormat = DateFormat('yyyy-MM-dd HH:mm');

  final String title;
  final String? locationSubtitle;
  final String? targetName;
  final bool isDemo;
  final bool isLiveActive;
  final SensorReadingTone overallTone;
  final int metricCount;
  final int? lastUpdateTs;
  final DashboardTimeWindow timeWindow;
  final ValueChanged<DashboardTimeWindow> onSelectWindow;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final countStyle = TbTextStyles.tabular(
      textTheme.headlineSmall ?? TbTextStyles.titleMedium,
    ).copyWith(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w700);

    return DecoratedBox(
      key: const Key('dashboard-summary'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [scheme.primaryContainer, scheme.surfaceContainerLow],
        ),
        borderRadius: DesignTokens.borderRadiusLarge,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: DesignTokens.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  key: const Key('dashboard-summary-tile'),
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: DesignTokens.borderRadiusLarge,
                  ),
                  child: TbIcon(
                    TbIconKind.dashboardTile,
                    size: DesignTokens.iconMedium,
                    color: scheme.onPrimary,
                  ),
                ),
                const SizedBox(width: DesignTokens.spacing12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (locationSubtitle != null &&
                          locationSubtitle!.isNotEmpty)
                        Text(
                          locationSubtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                ...actions,
              ],
            ),
            const SizedBox(height: DesignTokens.spacing12),
            Wrap(
              spacing: DesignTokens.spacing8,
              runSpacing: DesignTokens.spacing8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                LivePulseDot(
                  active: isLiveActive,
                  semanticLabel: isLiveActive
                      ? l10n.tr('Luồng đang hoạt động', 'Stream active')
                      : l10n.tr('Luồng ngoại tuyến', 'Stream offline'),
                ),
                if (isDemo)
                  TbStatusBadge.demo(compact: true)
                else
                  TbStatusBadge(
                    label: isLiveActive
                        ? l10n.tr('TRỰC TUYẾN', 'LIVE')
                        : l10n.tr('NGOẠI TUYẾN', 'OFFLINE'),
                    icon: isLiveActive
                        ? TbIconKind.livePulse
                        : TbIconKind.offlineNode,
                    tone: isLiveActive
                        ? TbStatusTone.online
                        : TbStatusTone.offline,
                    compact: true,
                  ),
                if (overallTone == SensorReadingTone.critical)
                  TbStatusBadge(
                    key: const Key('dashboard-summary-tone-badge'),
                    label: l10n.tr('BÁO ĐỘNG', 'ALARM'),
                    icon: TbIconKind.severityCritical,
                    tone: TbStatusTone.critical,
                    compact: true,
                  )
                else if (overallTone == SensorReadingTone.watch)
                  TbStatusBadge(
                    key: const Key('dashboard-summary-tone-badge'),
                    label: l10n.tr('THEO DÕI', 'WATCH'),
                    icon: TbIconKind.severityWarning,
                    tone: TbStatusTone.warning,
                    compact: true,
                  ),
                AnimatedSwitcher(
                  duration: disableAnimations
                      ? Duration.zero
                      : DesignTokens.motionMedium,
                  transitionBuilder: (child, anim) =>
                      FadeTransition(opacity: anim, child: child),
                  child: KeyedSubtree(
                    key: ValueKey<int>(metricCount),
                    child: Text(
                      '$metricCount',
                      key: const Key('dashboard-summary-metrics'),
                      style: countStyle,
                    ),
                  ),
                ),
                Text(
                  l10n.tr('chỉ số', 'metrics'),
                  style: textTheme.labelMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: DesignTokens.spacing8),
            if (targetName != null && targetName!.isNotEmpty)
              TbKvRow(
                label: l10n.tr('Mục tiêu', 'Target'),
                value: targetName!,
                valueKey: const Key('dashboard-summary-target'),
              ),
            if (lastUpdateTs != null)
              TbKvRow(
                label: l10n.tr('Cập nhật', 'Updated'),
                value: _timeFormat.format(
                  DateTime.fromMillisecondsSinceEpoch(lastUpdateTs!),
                ),
                valueKey: const Key('dashboard-summary-updated'),
              ),
            const SizedBox(height: DesignTokens.spacing8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<DashboardTimeWindow>(
                showSelectedIcon: false,
                selected: {timeWindow},
                onSelectionChanged: (selection) {
                  if (selection.isNotEmpty) {
                    onSelectWindow(selection.first);
                  }
                },
                segments: [
                  for (final preset in DashboardTimeWindow.values)
                    ButtonSegment<DashboardTimeWindow>(
                      value: preset,
                      label: Text(preset.label),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
