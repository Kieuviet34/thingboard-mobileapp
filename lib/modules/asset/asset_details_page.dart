import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/asset_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/asset_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/modules/device/device_details_page.dart'
    show TbTelemetryTile;
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Asset details screen with 4 M3 tabs: Telemetry, Attributes, Alarms, and Relations.
class AssetDetailsPage extends ConsumerStatefulWidget {
  const AssetDetailsPage({
    super.key,
    required this.assetId,
    this.embedded = false,
  });

  final String assetId;
  final bool embedded;

  @override
  ConsumerState<AssetDetailsPage> createState() => _AssetDetailsPageState();
}

class _AssetDetailsPageState extends ConsumerState<AssetDetailsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  TbAttributeScope _attributeScope = TbAttributeScope.serverScope;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  EntityId get _entityId =>
      EntityId(entityType: EntityType.asset, id: widget.assetId);

  TbAlarmFilter get _assetActiveAlarmsFilter => TbAlarmFilter(
    originatorId: _entityId,
    statusList: const {AlarmSearchStatus.active},
  );

  Widget _bottomSafeState(Widget child) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final minHeight = constraints.hasBoundedHeight
            ? math.max(0.0, constraints.maxHeight - bottomInset)
            : 0.0;
        return SingleChildScrollView(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Center(child: child),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final assetAsync = ref.watch(assetDetailsProvider(widget.assetId));
    final scheme = Theme.of(context).colorScheme;

    final content = assetAsync.when(
      data: (asset) => _buildAssetContent(context, asset),
      loading: () => const _AssetDetailsShimmer(),
      error: (error, _) {
        final failure = error is TbFailure ? error : null;
        final is403 = failure?.type == TbFailureType.permissionDenied;
        return _bottomSafeState(
          TbEmptyState(
            icon: TbIconKind.assetBuilding,
            title: is403
                ? l10n.accessRestricted
                : l10n.tr('Không tải được tài sản', 'Failed to load asset'),
            subtitle: is403
                ? l10n.tr(
                    'Bạn không có quyền xem tài sản này.',
                    'You do not have permission to view this asset.',
                  )
                : (failure?.message ?? error.toString()),
            actionLabel: is403 ? null : l10n.retry,
            onAction: is403
                ? null
                : () => ref.invalidate(assetDetailsProvider(widget.assetId)),
            isError: true,
          ),
        );
      },
    );

    if (widget.embedded) {
      return Container(color: scheme.surface, child: content);
    }

    final title =
        assetAsync.valueOrNull?.name ??
        l10n.tr('Chi tiết tài sản', 'Asset Details');
    return Scaffold(
      appBar: TbAppBar(canGoBack: true, title: Text(title)),
      body: SafeArea(bottom: false, child: content),
    );
  }

  Widget _buildAssetContent(BuildContext context, TbAssetInfo asset) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final scrollableTabs =
        MediaQuery.textScalerOf(context).scale(1.0) > 1.2 ||
        MediaQuery.sizeOf(context).width < 360;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DesignTokens.maxReadableWidth,
        ),
        child: NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  DesignTokens.spacing16,
                  DesignTokens.spacing16,
                  DesignTokens.spacing16,
                  DesignTokens.spacing8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TbStaggeredEntry(
                      index: 0,
                      child: _AssetHeaderCard(
                        asset: asset,
                        entityId: _entityId,
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing12),
                    TbSectionCard(
                      title: l10n.tr('Chi tiết', 'Details'),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TbKvRow(
                            label: l10n.tr('Loại', 'Type'),
                            value: asset.type,
                          ),
                          if (asset.label.isNotEmpty)
                            TbKvRow(
                              label: l10n.tr('Nhãn', 'Label'),
                              value: asset.label,
                            ),
                          if (asset.ownerName.isNotEmpty)
                            TbKvRow(
                              label: l10n.tr('Chủ sở hữu', 'Owner'),
                              value: asset.ownerName,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _TabBarHeaderDelegate(
                TabBar(
                  controller: _tabController,
                  isScrollable: scrollableTabs,
                  tabAlignment: scrollableTabs
                      ? TabAlignment.startOffset
                      : TabAlignment.fill,
                  labelColor: scheme.primary,
                  unselectedLabelColor: scheme.onSurfaceVariant,
                  indicatorColor: scheme.primary,
                  tabs: [
                    Tab(text: l10n.telemetry),
                    Tab(text: l10n.attributes),
                    Tab(text: l10n.alarmsTitle),
                    Tab(text: l10n.relations),
                  ],
                ),
                color: scheme.surface,
              ),
            ),
          ],
          body: TabBarView(
            controller: _tabController,
            children: [
              _buildTelemetryTab(),
              _buildAttributesTab(),
              _buildAlarmsTab(),
              _buildRelationsTab(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorState(String title, VoidCallback onRetry) => TbEmptyState(
    icon: TbIconKind.assetBuilding,
    title: title,
    actionLabel: context.l10n.retry,
    onAction: onRetry,
    isError: true,
  );

  Widget _tabList(
    List<Widget> children, {
    double topPadding = DesignTokens.spacing16,
  }) => ListView(
    padding: EdgeInsets.fromLTRB(
      DesignTokens.spacing16,
      topPadding,
      DesignTokens.spacing16,
      DesignTokens.bottomScrollPadding(context),
    ),
    children: children,
  );

  Widget _buildTelemetryTab() {
    final l10n = context.l10n;
    final telemetryAsync = ref.watch(entityLatestTelemetryProvider(_entityId));
    final historyAsync = ref.watch(entityTelemetryHistoryProvider(_entityId));
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(entityLatestTelemetryProvider(_entityId));
        ref.invalidate(entityTelemetryHistoryProvider(_entityId));
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          DesignTokens.spacing16,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        children: [
          TbSectionCard(
            title: l10n.tr('Mới nhất', 'Latest'),
            child: telemetryAsync.when(
              error: (e, _) => _errorState(
                l10n.tr('Không tải được đo lường', 'Failed to load telemetry'),
                () => ref.invalidate(entityLatestTelemetryProvider(_entityId)),
              ),
              loading: () => const TbShimmerList(itemCount: 2),
              data: (latest) {
                if (latest.isEmpty) {
                  return Text(
                    l10n.tr('Chưa có dữ liệu đo lường', 'No telemetry values'),
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  );
                }
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final tileWidth =
                        (constraints.maxWidth - DesignTokens.spacing8) / 2;
                    var i = 0;
                    return Wrap(
                      spacing: DesignTokens.spacing8,
                      runSpacing: DesignTokens.spacing8,
                      children: [
                        for (final entry in latest.entries)
                          SizedBox(
                            key: ValueKey<String>('metric-${entry.key}'),
                            width: tileWidth,
                            child: TbStaggeredEntry(
                              index: i++,
                              child: TbTelemetryTile(
                                metricKey: entry.key,
                                value: entry.value.displayValue,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          const SizedBox(height: DesignTokens.spacing12),
          TbSectionCard(
            title: l10n.tr('Lịch sử (24 giờ)', 'History (24 Hours)'),
            child: historyAsync.when(
              error: (e, _) => _errorState(
                l10n.tr('Không tải được lịch sử', 'Failed to load history'),
                () => ref.invalidate(entityTelemetryHistoryProvider(_entityId)),
              ),
              loading: () => const TbShimmer(height: 96),
              data: (history) {
                if (history.isEmpty) {
                  return Text(
                    l10n.tr('Chưa có dữ liệu lịch sử', 'No history points'),
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: DesignTokens.spacing12,
                  children: [
                    for (final entry in history.entries)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: DesignTokens.spacing8,
                        children: [
                          _SeriesLabel(seriesKey: entry.key),
                          TbSparklineChart(
                            values: [
                              for (final pt in entry.value)
                                pt.numericValue ?? 0.0,
                            ],
                            height: 64,
                            color: TbTelemetryTile.toneFor(
                              context,
                              entry.key,
                            ).accent,
                            semanticLabel: l10n.tr(
                              'Biểu đồ chuỗi ${entry.key}',
                              '${entry.key} sparkline chart',
                            ),
                          ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _scopeLabel(TbAttributeScope scope, TbStrings l10n) => switch (scope) {
    TbAttributeScope.clientScope => l10n.tr('Thiết bị', 'Client'),
    TbAttributeScope.sharedScope => l10n.tr('Chia sẻ', 'Shared'),
    TbAttributeScope.serverScope => l10n.tr('Máy chủ', 'Server'),
  };

  Widget _buildAttributesTab() {
    final l10n = context.l10n;
    final provider = entityAttributesProvider((
      id: _entityId,
      scope: _attributeScope,
    ));
    final attributesAsync = ref.watch(provider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            DesignTokens.spacing16,
            DesignTokens.spacing8,
            DesignTokens.spacing16,
            DesignTokens.spacing4,
          ),
          child: Row(
            spacing: DesignTokens.spacing8,
            children: [
              for (final scope in TbAttributeScope.values)
                FilterChip(
                  label: Text(_scopeLabel(scope, l10n)),
                  selected: _attributeScope == scope,
                  onSelected: (_) => setState(() => _attributeScope = scope),
                ),
            ],
          ),
        ),
        Expanded(
          child: attributesAsync.when(
            error: (e, _) => _bottomSafeState(
              _errorState(
                l10n.tr(
                  'Không tải được thuộc tính',
                  'Failed to load attributes',
                ),
                () => ref.invalidate(provider),
              ),
            ),
            loading: () => SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                DesignTokens.spacing16,
                DesignTokens.spacing4,
                DesignTokens.spacing16,
                DesignTokens.bottomScrollPadding(context),
              ),
              child: const TbShimmerList(itemCount: 4),
            ),
            data: (attributes) {
              if (attributes.isEmpty) {
                return _bottomSafeState(
                  TbEmptyState(
                    icon: TbIconKind.attributesTag,
                    title: l10n.tr(
                      'Không có thuộc tính trong phạm vi này',
                      'No attributes in scope',
                    ),
                    subtitle: l10n.tr(
                      'Chọn phạm vi thuộc tính khác ở trên.',
                      'Select another attribute scope above.',
                    ),
                  ),
                );
              }
              return _tabList([
                TbSectionCard(
                  title: l10n.attributes,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final attr in attributes)
                        TbKvRow(label: attr.key, value: attr.displayValue),
                    ],
                  ),
                ),
              ], topPadding: DesignTokens.spacing4);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAlarmsTab() {
    final l10n = context.l10n;
    final filter = _assetActiveAlarmsFilter;
    final alarmsAsync = ref.watch(alarmsListProvider(filter));

    return alarmsAsync.when(
      error: (e, _) => _bottomSafeState(
        _errorState(
          l10n.failedToLoadAlarms,
          () => ref.invalidate(alarmsListProvider(filter)),
        ),
      ),
      loading: () => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          DesignTokens.spacing16,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        child: const TbShimmerList(itemCount: 3),
      ),
      data: (pagedAlarms) {
        if (pagedAlarms.items.isEmpty) {
          return _bottomSafeState(
            TbEmptyState(
              icon: TbIconKind.severityCritical,
              title: l10n.tr(
                'Không có cảnh báo đang hoạt động',
                'No active alarms',
              ),
              subtitle: l10n.tr(
                'Tài sản này chưa có cảnh báo nào được kích hoạt.',
                'This asset has no triggered alarms.',
              ),
            ),
          );
        }
        return _tabList([
          TbSectionCard(
            title: l10n.alarmsTitle,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final alarm in pagedAlarms.items)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TbListRow(
                        title: alarm.type,
                        meta: alarm.createdTime > 0
                            ? DateFormat.yMMMd().add_jm().format(
                                DateTime.fromMillisecondsSinceEpoch(
                                  alarm.createdTime,
                                ),
                              )
                            : null,
                        leading: TbStatusBadge.severity(
                          alarm.severity,
                          compact: true,
                        ),
                      ),
                      if (!alarm.acknowledged || !alarm.cleared)
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: DesignTokens.spacing8,
                            runSpacing: DesignTokens.spacing8,
                            children: [
                              if (!alarm.acknowledged)
                                TextButton(
                                  onPressed: () => ref
                                      .read(alarmsListProvider(filter).notifier)
                                      .acknowledge(alarm.id),
                                  child: Text(l10n.acknowledge),
                                ),
                              if (!alarm.cleared)
                                FilledButton.tonal(
                                  onPressed: () => ref
                                      .read(alarmsListProvider(filter).notifier)
                                      .clear(alarm.id),
                                  child: Text(l10n.clearShort),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ]);
      },
    );
  }

  Widget _buildRelationsTab() {
    final l10n = context.l10n;
    final provider = entityRelationsProvider((
      entity: _entityId,
      outgoing: true,
    ));
    final relationsAsync = ref.watch(provider);
    final scheme = Theme.of(context).colorScheme;

    return relationsAsync.when(
      error: (e, _) => _bottomSafeState(
        _errorState(
          l10n.tr('Không tải được quan hệ', 'Failed to load relations'),
          () => ref.invalidate(provider),
        ),
      ),
      loading: () => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          DesignTokens.spacing16,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        child: const TbShimmerList(itemCount: 3),
      ),
      data: (relations) {
        if (relations.isEmpty) {
          return _bottomSafeState(
            TbEmptyState(
              icon: TbIconKind.relationsGraph,
              title: l10n.tr('Không tìm thấy quan hệ', 'No relations found'),
              subtitle: l10n.tr(
                'Thiết bị và tài sản trực thuộc sẽ hiển thị tại đây.',
                'Contained devices and assets will appear here.',
              ),
            ),
          );
        }
        return _tabList([
          TbSectionCard(
            title: l10n.relations,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, rel) in relations.indexed)
                  TbStaggeredEntry(index: i, child: _relationRow(rel, scheme)),
              ],
            ),
          ),
        ]);
      },
    );
  }

  Widget _relationRow(TbEntityRelationInfo rel, ColorScheme scheme) {
    final isDevice = rel.to.entityType == EntityType.device;
    final isAsset = rel.to.entityType == EntityType.asset;
    final route = isDevice
        ? AppRoutes.deviceDetailsPath(rel.to.id)
        : isAsset
        ? AppRoutes.assetDetailsPath(rel.to.id)
        : null;

    return TbListRow(
      title: rel.toName.isNotEmpty ? rel.toName : rel.to.id,
      meta: '${rel.type} · ${rel.to.entityType.wireValue}',
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: isDevice ? scheme.secondaryContainer : scheme.primaryContainer,
          borderRadius: DesignTokens.borderRadiusLarge,
        ),
        alignment: Alignment.center,
        child: TbIcon(
          isDevice ? TbIconKind.sensorNode : TbIconKind.assetBuilding,
          color: isDevice
              ? scheme.onSecondaryContainer
              : scheme.onPrimaryContainer,
          size: DesignTokens.iconMedium,
        ),
      ),
      trailing: route == null
          ? null
          : Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
      onTap: route == null
          ? null
          : () {
              if (GoRouter.maybeOf(context) != null) context.push(route);
            },
    );
  }
}

/// Highlighted header: tonal gradient, category tile, name and animated stats.
class _AssetHeaderCard extends ConsumerWidget {
  const _AssetHeaderCard({required this.asset, required this.entityId});

  final TbAssetInfo asset;
  final EntityId entityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final status = TbStatusColors.of(context);
    final metrics = ref
        .watch(entityLatestTelemetryProvider(entityId))
        .valueOrNull;
    final alarms = ref
        .watch(
          alarmsListProvider(
            TbAlarmFilter(
              originatorId: entityId,
              statusList: const {AlarmSearchStatus.active},
            ),
          ),
        )
        .valueOrNull;
    final openAlarms = alarms?.items
        .where((a) => !a.cleared && !a.acknowledged)
        .length;
    final onColor = scheme.onPrimaryContainer;

    return Container(
      key: const Key('asset-header-card'),
      padding: DesignTokens.cardPadding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            scheme.primaryContainer,
            Color.lerp(scheme.primaryContainer, scheme.surface, 0.45)!,
          ],
        ),
        borderRadius: DesignTokens.borderRadiusXl,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: DesignTokens.spacing12,
        children: [
          Row(
            children: [
              Container(
                key: const Key('asset-header-tile'),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer,
                  borderRadius: DesignTokens.borderRadiusLarge,
                ),
                alignment: Alignment.center,
                child: TbIcon(
                  TbIconKind.assetBuilding,
                  size: DesignTokens.iconMedium,
                  color: scheme.onTertiaryContainer,
                ),
              ),
              const SizedBox(width: DesignTokens.spacing12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: DesignTokens.spacing2,
                  children: [
                    Text(
                      asset.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        color: onColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      asset.type.isNotEmpty
                          ? l10n.tr(
                              'Tài sản · ${asset.type}',
                              'Asset · ${asset.type}',
                            )
                          : l10n.tr('Tài sản', 'Asset'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(color: onColor),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (metrics != null || openAlarms != null)
            Row(
              spacing: DesignTokens.spacing8,
              children: [
                if (metrics != null)
                  Expanded(
                    child: _HeaderStat(
                      key: const Key('asset-header-metrics'),
                      icon: TbIconKind.sensorNode,
                      label: l10n.tr('Chỉ số trực tiếp', 'Live metrics'),
                      value: metrics.length,
                      bg: scheme.tertiaryContainer,
                      fg: scheme.onTertiaryContainer,
                    ),
                  ),
                if (openAlarms != null)
                  Expanded(
                    child: _HeaderStat(
                      key: const Key('asset-header-alarms'),
                      icon: TbIconKind.navAlarms,
                      label: l10n.tr('Cảnh báo mở', 'Open alarms'),
                      value: openAlarms,
                      bg: openAlarms > 0
                          ? status.warningContainer
                          : status.clearedContainer,
                      fg: openAlarms > 0
                          ? status.onWarningContainer
                          : status.onClearedContainer,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _HeaderStat extends StatelessWidget {
  const _HeaderStat({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.bg,
    required this.fg,
  });

  final TbIconKind icon;
  final String label;
  final int value;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      label: '$label $value',
      child: Container(
        constraints: const BoxConstraints(
          minHeight: DesignTokens.minTouchTarget,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: DesignTokens.spacing12,
          vertical: DesignTokens.spacing8,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: DesignTokens.borderRadiusLarge,
        ),
        child: Row(
          children: [
            TbIcon(icon, size: DesignTokens.iconSmall, color: fg),
            const SizedBox(width: DesignTokens.spacing8),
            TbAnimatedNumber(
              value: value,
              style: textTheme.titleMedium?.copyWith(
                color: fg,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: DesignTokens.spacing8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelMedium?.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeriesLabel extends StatelessWidget {
  const _SeriesLabel({required this.seriesKey});

  final String seriesKey;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tone = TbTelemetryTile.toneFor(context, seriesKey);
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: tone.bg,
            borderRadius: DesignTokens.borderRadiusMedium,
          ),
          alignment: Alignment.center,
          child: TbIcon(
            TbIcons.kindForTelemetryKey(seriesKey),
            size: DesignTokens.iconXs,
            color: tone.fg,
          ),
        ),
        const SizedBox(width: DesignTokens.spacing8),
        Expanded(
          child: Text(
            seriesKey,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelLarge,
          ),
        ),
      ],
    );
  }
}

class _TabBarHeaderDelegate extends SliverPersistentHeaderDelegate {
  _TabBarHeaderDelegate(this.tabBar, {required this.color});

  final TabBar tabBar;
  final Color color;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(color: color, child: tabBar);
  }

  @override
  bool shouldRebuild(covariant _TabBarHeaderDelegate oldDelegate) {
    return tabBar != oldDelegate.tabBar || color != oldDelegate.color;
  }
}

class _AssetDetailsShimmer extends StatelessWidget {
  const _AssetDetailsShimmer();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        DesignTokens.spacing16,
        DesignTokens.spacing16,
        DesignTokens.bottomScrollPadding(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: const [
          TbShimmer(height: 84),
          SizedBox(height: DesignTokens.spacing16),
          TbShimmer(height: 48),
          SizedBox(height: DesignTokens.spacing16),
          TbShimmerList(itemCount: 3),
        ],
      ),
    );
  }
}
