import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_live_status_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/ws/device_live_status.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/modules/device/device_details_page.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/paged_list_helpers.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_search_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_metric_pill.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

final class _DeviceRowEntry {
  const _DeviceRowEntry({
    required this.device,
    required this.region,
    required this.sensorStatus,
    required this.staggerIndex,
    this.groupHeaderCount,
  });

  final TbDeviceInfo device;
  final DeviceRegionInfo region;
  final SensorNodeStatus? sensorStatus;
  final int staggerIndex;

  /// Non-null on the first device of a region group when grouping is enabled.
  final int? groupHeaderCount;
}

/// Material 3 Devices list with profile filter, Online/Offline/Region FilterChips,
/// region grouping, debounced + instant accent-insensitive search, pagination,
/// <=3-line telemetry rows, and >=840dp 2-pane layout.
class DevicesListPage extends ConsumerStatefulWidget {
  const DevicesListPage({
    super.key,
    this.deviceProfileId,
    this.deviceType,
    this.active,
    this.searchMode = false,
    this.initialSelectedDeviceId,
    this.initialRegion,
  });

  final String? deviceProfileId;
  final String? deviceType;
  final bool? active;
  final bool searchMode;
  final String? initialSelectedDeviceId;
  final String? initialRegion;

  @override
  ConsumerState<DevicesListPage> createState() => _DevicesListPageState();
}

class _DevicesListPageState extends ConsumerState<DevicesListPage> {
  String _lastMismatchSignature = '';

  final ScrollController _scrollController = ScrollController();
  late bool _isSearching;
  late String? _profileId;
  late String? _profileTitle;
  late bool? _activeFilter;
  String? _regionFilterKey;
  bool _groupByRegion = true;
  String _searchText = '';
  String _draftSearchText = '';
  String? _selectedDeviceId;
  PagedListState<TbDeviceInfo>? _lastLoadedPage;

  @override
  void initState() {
    super.initState();
    _isSearching = widget.searchMode;
    _profileId = widget.deviceProfileId;
    _profileTitle = widget.deviceType;
    _activeFilter = widget.active;
    final initialReg = widget.initialRegion?.trim();
    _regionFilterKey = (initialReg != null && initialReg.isNotEmpty)
        ? initialReg
        : null;
    _selectedDeviceId = widget.initialSelectedDeviceId;
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  TbDeviceQuery get _query => TbDeviceQuery(
    deviceProfileId: _profileId,
    deviceType: _profileTitle,
    active: _activeFilter,
    textSearch: _searchText.isEmpty ? null : _searchText,
  );

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (isNearBottom(pos)) {
      ref.read(devicesListProvider(_query).notifier).loadNextPage();
    }
  }

  void _clearFilters() {
    setState(() {
      _profileId = null;
      _profileTitle = null;
      _activeFilter = null;
      _regionFilterKey = null;
      _searchText = '';
      _draftSearchText = '';
    });
  }

  void _openDevice(TbDeviceInfo device, {required bool useTwoPane}) {
    if (useTwoPane) {
      setState(() => _selectedDeviceId = device.id);
      return;
    }
    GoRouter.maybeOf(context)?.push(AppRoutes.deviceDetailsPath(device.id));
  }

  static bool _matchesDeviceDraft(
    TbDeviceInfo d,
    DeviceRegionInfo region,
    String query,
  ) => matchesSearchTokens(query, <String?>[
    d.name,
    d.label,
    d.type,
    d.deviceProfileName,
    d.ownerName,
    ...region.searchableTerms,
    ...d.telemetry.keys,
    ...d.telemetry.values,
  ]);

  static bool _matchesRegionFilter(DeviceRegionInfo region, String filterKey) {
    if (region.key == filterKey) return true;
    if (region.macroRegion != null &&
        'MACRO-${region.macroRegion!.code}' == filterKey.toUpperCase()) {
      return true;
    }
    final normFilter = normalizeVietnameseForSearch(filterKey);
    return normalizeVietnameseForSearch(region.shortLabel(isVi: true)) ==
            normFilter ||
        normalizeVietnameseForSearch(region.shortLabel(isVi: false)) ==
            normFilter;
  }

  PagedListState<TbDeviceInfo> _applyDraftAndRegionFilter(
    PagedListState<TbDeviceInfo> source, {
    required DeviceLiveSnapshot? live,
    required Map<String, SensorMapNode> nodesById,
    required bool isFallbackWhileLoading,
  }) {
    final draft = _draftSearchText.trim();
    final filterLocal =
        isFallbackWhileLoading ||
        _regionFilterKey != null ||
        (draft.isNotEmpty && draft != _searchText);
    if (!filterLocal) {
      return source;
    }
    final filtered = source.items
        .where((raw) {
          final d = live?.withStatus(raw) ?? raw;
          final effectiveActive = nodesById[d.id]?.device.active ?? d.active;
          if (_activeFilter != null && effectiveActive != _activeFilter) {
            return false;
          }
          if (_profileId != null &&
              _profileId!.isNotEmpty &&
              d.deviceProfileId != null &&
              d.deviceProfileId != _profileId) {
            return false;
          }
          if (_profileTitle != null &&
              _profileTitle!.isNotEmpty &&
              d.type != _profileTitle) {
            return false;
          }
          final region = resolveRegionForDevice(d, node: nodesById[d.id]);
          if (_regionFilterKey != null &&
              !_matchesRegionFilter(region, _regionFilterKey!)) {
            return false;
          }
          if (draft.isNotEmpty && !_matchesDeviceDraft(d, region, draft)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);
    return PagedListState<TbDeviceInfo>(
      items: filtered,
      hasNext: isFallbackWhileLoading ? false : source.hasNext,
      totalElements: filtered.length,
      page: source.page,
    );
  }

  List<({DeviceRegionInfo region, int count})> _collectAvailableRegions(
    List<TbDeviceInfo> items,
    Map<String, SensorMapNode> nodesById, {
    required bool isVi,
  }) {
    final counts = <String, ({DeviceRegionInfo region, int count})>{};
    for (final d in items) {
      final r = resolveRegionForDevice(d, node: nodesById[d.id]);
      final prev = counts[r.key];
      counts[r.key] = (region: r, count: (prev?.count ?? 0) + 1);
    }
    final list = counts.values.toList(growable: false)
      ..sort((a, b) {
        final rank = a.region.sortRank.compareTo(b.region.sortRank);
        if (rank != 0) return rank;
        return a.region
            .shortLabel(isVi: isVi)
            .compareTo(b.region.shortLabel(isVi: isVi));
      });
    return list;
  }

  List<_DeviceRowEntry> _buildEntries(
    List<TbDeviceInfo> items, {
    required DeviceLiveSnapshot? live,
    required Map<String, SensorMapNode> nodesById,
    required bool isVi,
  }) {
    final resolved = [
      for (final raw in items)
        (
          device: live?.withStatus(raw) ?? raw,
          region: resolveRegionForDevice(raw, node: nodesById[raw.id]),
          sensorStatus: nodesById[raw.id]?.status,
        ),
    ];

    if (!_groupByRegion) {
      return [
        for (var i = 0; i < resolved.length; i++)
          _DeviceRowEntry(
            device: resolved[i].device,
            region: resolved[i].region,
            sensorStatus: resolved[i].sensorStatus,
            staggerIndex: i,
          ),
      ];
    }

    final buckets =
        <
          String,
          List<
            ({
              TbDeviceInfo device,
              DeviceRegionInfo region,
              SensorNodeStatus? sensorStatus,
            })
          >
        >{};
    final regionByKey = <String, DeviceRegionInfo>{};
    for (final item in resolved) {
      final k = item.region.key;
      regionByKey[k] = item.region;
      (buckets[k] ??= []).add(item);
    }

    final orderedKeys = buckets.keys.toList(growable: false)
      ..sort((a, b) {
        final rA = regionByKey[a]!;
        final rB = regionByKey[b]!;
        final rank = rA.sortRank.compareTo(rB.sortRank);
        if (rank != 0) return rank;
        return rA.groupLabel(isVi: isVi).compareTo(rB.groupLabel(isVi: isVi));
      });

    final entries = <_DeviceRowEntry>[];
    var stagger = 0;
    for (final key in orderedKeys) {
      final groupItems = buckets[key]!;
      for (var i = 0; i < groupItems.length; i++) {
        final item = groupItems[i];
        entries.add(
          _DeviceRowEntry(
            device: item.device,
            region: item.region,
            sensorStatus: item.sensorStatus,
            staggerIndex: stagger++,
            groupHeaderCount: i == 0 ? groupItems.length : null,
          ),
        );
      }
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final query = _query;
    final devicesAsync = ref.watch(devicesListProvider(query));
    final nodesById = ref.watch(deviceNodesByIdProvider);
    if (devicesAsync.valueOrNull case final loaded?) {
      if (loaded.items.isNotEmpty || _searchText.isEmpty) {
        _lastLoadedPage = loaded;
      }
    }
    final live = ref.watch(
      deviceLiveStatusProvider.select((s) => s.valueOrNull),
    );
    // A list filtered by Online or Offline was fetched before live changes:
    // refetch once per change that makes the loaded page disagree with live state.
    ref.listen(deviceLiveStatusProvider, (_, next) {
      final snapshot = next.valueOrNull;
      final loaded = ref.read(devicesListProvider(query)).valueOrNull;
      if (snapshot == null || loaded == null) return;
      if (ref.read(devicesListProvider(query)).isLoading) return;
      // The live count covers every device, so it only compares with a list that
      // is not narrowed by profile, type, region or search.
      final unnarrowed =
          _profileId == null &&
          _profileTitle == null &&
          _regionFilterKey == null &&
          _searchText.isEmpty;
      final key = filteredListRefetchKey(
        snapshot,
        rows: loaded.items,
        totalElements: unnarrowed ? loaded.totalElements : null,
        activeFilter: _activeFilter,
      );
      if (key == null || key == _lastMismatchSignature) return;
      _lastMismatchSignature = key;
      ref.read(devicesListProvider(query).notifier).refresh();
    });
    final width = MediaQuery.sizeOf(context).width;
    final useTwoPane = width >= DesignTokens.mediumMaxWidth;
    final scheme = Theme.of(context).colorScheme;
    final bottomPadding = DesignTokens.bottomScrollPadding(context);

    final hasFilters =
        _profileId != null ||
        _profileTitle != null ||
        _activeFilter != null ||
        _regionFilterKey != null ||
        _searchText.isNotEmpty ||
        _draftSearchText.trim().isNotEmpty;

    final sourceForRegions =
        devicesAsync.valueOrNull?.items ??
        _lastLoadedPage?.items ??
        const <TbDeviceInfo>[];
    final availableRegions = _collectAvailableRegions(
      sourceForRegions,
      nodesById,
      isVi: l10n.isVi,
    );

    final PreferredSizeWidget appBar = _isSearching
        ? TbAppSearchBar(
            searchHint: l10n.tr(
              'Tìm theo tên, nhãn, vùng miền, loại...',
              'Search name, label, region, or type...',
            ),
            showLoadingIndicator:
                devicesAsync.isLoading && _lastLoadedPage != null,
            leading: IconButton(
              key: const Key('devices-search-close-button'),
              tooltip: l10n.closeSearch,
              constraints: const BoxConstraints(
                minWidth: DesignTokens.minTouchTarget,
                minHeight: DesignTokens.minTouchTarget,
              ),
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                setState(() {
                  _searchText = '';
                  _draftSearchText = '';
                  _isSearching = false;
                });
                if (widget.searchMode) {
                  GoRouter.maybeOf(context)?.pop();
                }
              },
            ),
            onChanged: (q) => setState(() => _draftSearchText = q),
            onSearch: (q) => setState(() {
              final trimmed = q.trim();
              _searchText = trimmed;
              _draftSearchText = q;
            }),
          )
        : TbAppBar(
            title: Text(
              _profileTitle != null && _profileTitle!.isNotEmpty
                  ? _profileTitle!
                  : l10n.devicesTitle,
            ),
            actions: [
              IconButton(
                key: const Key('devices-list-search-toggle'),
                tooltip: l10n.searchDevices,
                constraints: const BoxConstraints(
                  minWidth: DesignTokens.minTouchTarget,
                  minHeight: DesignTokens.minTouchTarget,
                ),
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => _isSearching = true),
              ),
            ],
          );

    final filterBar = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignTokens.spacing16,
            vertical: DesignTokens.spacing4,
          ),
          child: Row(
            spacing: DesignTokens.spacing8,
            children: [
              FilterChip(
                key: const Key('device-filter-all'),
                label: Text(l10n.allLabel),
                selected: _activeFilter == null,
                onSelected: (_) => setState(() => _activeFilter = null),
              ),
              FilterChip(
                key: const Key('device-filter-online'),
                avatar: const TbIcon(
                  TbIconKind.livePulse,
                  size: DesignTokens.iconXs,
                ),
                label: Text(l10n.onlineLabel),
                selected: _activeFilter == true,
                onSelected: (selected) =>
                    setState(() => _activeFilter = selected ? true : null),
              ),
              FilterChip(
                key: const Key('device-filter-offline'),
                avatar: const TbIcon(
                  TbIconKind.offlineNode,
                  size: DesignTokens.iconXs,
                ),
                label: Text(l10n.offlineLabel),
                selected: _activeFilter == false,
                onSelected: (selected) =>
                    setState(() => _activeFilter = selected ? false : null),
              ),
              if (_profileId != null || _profileTitle != null)
                InputChip(
                  key: const Key('device-profile-filter-chip'),
                  label: Text(_profileTitle ?? _profileId!),
                  onDeleted: () => setState(() {
                    _profileId = null;
                    _profileTitle = null;
                  }),
                ),
              FilterChip(
                key: const Key('device-group-by-region-chip'),
                avatar: const Icon(
                  Icons.workspaces_outline,
                  size: DesignTokens.iconXs,
                ),
                label: Text(l10n.tr('Nhóm theo vùng', 'Group by region')),
                selected: _groupByRegion,
                onSelected: (selected) =>
                    setState(() => _groupByRegion = selected),
              ),
            ],
          ),
        ),
        if (availableRegions.length > 1 || _regionFilterKey != null)
          SingleChildScrollView(
            key: const Key('device-region-filter-bar'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              DesignTokens.spacing16,
              0,
              DesignTokens.spacing16,
              DesignTokens.spacing4,
            ),
            child: Row(
              spacing: DesignTokens.spacing8,
              children: [
                FilterChip(
                  key: const Key('device-region-chip-all'),
                  visualDensity: VisualDensity.compact,
                  label: Text(l10n.tr('Tất cả vùng', 'All regions')),
                  selected: _regionFilterKey == null,
                  onSelected: (_) => setState(() => _regionFilterKey = null),
                ),
                for (final item in availableRegions)
                  FilterChip(
                    key: Key('device-region-chip-${item.region.key}'),
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '${item.region.shortLabel(isVi: l10n.isVi)} (${item.count})',
                    ),
                    selected:
                        _regionFilterKey != null &&
                        _matchesRegionFilter(item.region, _regionFilterKey!),
                    onSelected: (selected) => setState(
                      () =>
                          _regionFilterKey = selected ? item.region.key : null,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );

    Widget wrapWithFilters(Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        filterBar,
        Expanded(child: child),
      ],
    );

    Widget buildFilteredBody(PagedListState<TbDeviceInfo> paged) {
      if (paged.items.isEmpty) {
        return wrapWithFilters(
          TbEmptyState(
            icon: TbIconKind.navDevices,
            title: l10n.isVi ? 'Không tìm thấy thiết bị' : 'No devices found',
            subtitle: hasFilters
                ? (l10n.isVi ? 'Thử xóa bộ lọc' : 'Try clearing filters')
                : null,
            actionLabel: hasFilters ? l10n.clearFilters : l10n.refresh,
            onAction: hasFilters
                ? _clearFilters
                : () => ref.read(devicesListProvider(query).notifier).refresh(),
          ),
        );
      }

      final effectiveSelectedId = useTwoPane
          ? (_selectedDeviceId != null &&
                    paged.items.any((d) => d.id == _selectedDeviceId)
                ? _selectedDeviceId
                : paged.items.first.id)
          : _selectedDeviceId;

      final entries = _buildEntries(
        paged.items,
        live: live,
        nodesById: nodesById,
        isVi: l10n.isVi,
      );

      final listView = RefreshIndicator(
        onRefresh: () =>
            ref.read(devicesListProvider(query).notifier).refresh(),
        child: ListView.builder(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            DesignTokens.spacing16,
            DesignTokens.spacing4,
            DesignTokens.spacing16,
            bottomPadding,
          ),
          itemCount: entries.length + (paged.hasNext ? 1 : 0),
          itemBuilder: (context, index) {
            if (index >= entries.length) {
              return Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: DesignTokens.spacing12,
                ),
                child: Center(
                  child: paged.loadMoreError != null
                      ? TextButton(
                          onPressed: () => ref
                              .read(devicesListProvider(query).notifier)
                              .loadNextPage(),
                          child: Text(l10n.retryLoadingMore),
                        )
                      : const TbShimmer(width: 140, height: 18),
                ),
              );
            }
            final entry = entries[index];
            final device = entry.device;
            final isSelected = useTwoPane && effectiveSelectedId == device.id;
            final rowWidget = Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spacing8),
              child: TbStaggeredEntry(
                key: ValueKey<String>(device.id),
                index: entry.staggerIndex,
                child: _DeviceListRow(
                  device: device,
                  region: entry.region,
                  sensorStatus: entry.sensorStatus,
                  selected: isSelected,
                  enableHero: !useTwoPane,
                  onTap: () => _openDevice(device, useTwoPane: useTwoPane),
                ),
              ),
            );
            final headerCount = entry.groupHeaderCount;
            if (headerCount == null) return rowWidget;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _RegionGroupHeader(
                  key: Key('device-region-header-${entry.region.key}'),
                  label: entry.region.groupLabel(isVi: l10n.isVi),
                  count: headerCount,
                ),
                rowWidget,
              ],
            );
          },
        ),
      );

      if (!useTwoPane) return wrapWithFilters(listView);

      return Row(
        children: [
          Expanded(flex: 4, child: wrapWithFilters(listView)),
          VerticalDivider(width: 1, thickness: 1, color: scheme.outlineVariant),
          Expanded(
            flex: 6,
            child: effectiveSelectedId != null
                ? DeviceDetailsPage(
                    key: ValueKey<String>('pane-device-$effectiveSelectedId'),
                    deviceId: effectiveSelectedId,
                    embedded: true,
                  )
                : TbEmptyState(
                    icon: TbIconKind.navDevices,
                    title: l10n.isVi ? 'Chọn thiết bị' : 'Select a device',
                  ),
          ),
        ],
      );
    }

    final bodyContent = devicesAsync.when(
      loading: () {
        if (_lastLoadedPage != null) {
          final preview = _applyDraftAndRegionFilter(
            _lastLoadedPage!,
            live: live,
            nodesById: nodesById,
            isFallbackWhileLoading: true,
          );
          if (preview.items.isNotEmpty) {
            return buildFilteredBody(preview);
          }
        }
        return wrapWithFilters(
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              DesignTokens.spacing16,
              DesignTokens.spacing4,
              DesignTokens.spacing16,
              bottomPadding,
            ),
            child: const TbShimmerList(itemCount: 5),
          ),
        );
      },
      error: (err, _) {
        final is403 =
            err is TbFailure && err.type == TbFailureType.permissionDenied;
        return wrapWithFilters(
          TbEmptyState(
            icon: TbIconKind.severityCritical,
            title: is403
                ? l10n.accessRestricted
                : (l10n.isVi
                      ? 'Không tải được thiết bị'
                      : 'Failed to load devices'),
            subtitle: is403
                ? (l10n.isVi
                      ? 'Bạn không có quyền xem thiết bị.'
                      : 'You do not have permission to view devices.')
                : (err is TbFailure ? err.message : err.toString()),
            isError: true,
            actionLabel: is403 ? null : l10n.retry,
            onAction: is403
                ? null
                : () => ref.read(devicesListProvider(query).notifier).refresh(),
          ),
        );
      },
      data: (rawPaged) => buildFilteredBody(
        _applyDraftAndRegionFilter(
          rawPaged,
          live: live,
          nodesById: nodesById,
          isFallbackWhileLoading: false,
        ),
      ),
    );

    return Scaffold(
      appBar: appBar,
      body: SafeArea(bottom: false, child: bodyContent),
    );
  }
}

class _RegionGroupHeader extends StatelessWidget {
  const _RegionGroupHeader({
    super.key,
    required this.label,
    required this.count,
  });

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(
        top: DesignTokens.spacing4,
        bottom: DesignTokens.spacing4,
      ),
      child: Row(
        children: [
          Icon(
            Icons.place_outlined,
            size: DesignTokens.iconXs,
            color: scheme.primary,
          ),
          const SizedBox(width: DesignTokens.spacing4),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: DesignTokens.spacing8),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: DesignTokens.spacing8,
              vertical: DesignTokens.spacing2,
            ),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: DesignTokens.borderRadiusRound,
            ),
            child: Text(
              '$count',
              style:
                  TbTextStyles.tabular(
                    textTheme.labelSmall ?? TbTextStyles.labelSmall,
                  ).copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceRegionPill extends StatelessWidget {
  const _DeviceRegionPill({
    super.key,
    required this.label,
    required this.isAssigned,
  });

  final String label;
  final bool isAssigned;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bg = isAssigned
        ? scheme.secondaryContainer.withValues(alpha: 0.7)
        : scheme.surfaceContainerHighest;
    final fg = isAssigned
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing8,
        vertical: DesignTokens.spacing4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: DesignTokens.borderRadiusRound,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.place_outlined, size: 12, color: fg),
          const SizedBox(width: DesignTokens.spacing4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (textTheme.labelSmall ?? TbTextStyles.labelSmall).copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceListRow extends StatelessWidget {
  const _DeviceListRow({
    required this.device,
    required this.region,
    required this.sensorStatus,
    required this.selected,
    required this.enableHero,
    required this.onTap,
  });

  final TbDeviceInfo device;
  final DeviceRegionInfo region;
  final SensorNodeStatus? sensorStatus;
  final bool selected;
  final bool enableHero;
  final VoidCallback onTap;

  static const double _rowMinHeight = 110;

  String _relativeTime(int epochMs, {required bool isVi}) {
    if (epochMs <= 0) return '';
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(epochMs),
    );
    if (diff.inMinutes < 60) {
      return isVi ? '${diff.inMinutes}p trước' : '${diff.inMinutes}m ago';
    }
    if (diff.inHours < 24) {
      return isVi ? '${diff.inHours}g trước' : '${diff.inHours}h ago';
    }
    return isVi ? '${diff.inDays}ng trước' : '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final iconKind = TbIcons.kindForDeviceType(device.type);
    final telemetryEntries = device.telemetry.entries.take(3).toList();
    final subtitleParts = <String>[
      if (device.type.isNotEmpty) device.type,
      if (device.label.isNotEmpty) device.label,
      if (device.label.isEmpty && device.ownerName.isNotEmpty) device.ownerName,
    ];

    final statusColors = TbStatusColors.of(context);
    final tileBg = device.active
        ? statusColors.onlineContainer
        : statusColors.offlineContainer;
    final tileFg = device.active
        ? statusColors.onOnlineContainer
        : statusColors.onOfflineContainer;

    final iconBox = Container(
      key: Key('device-tile-${device.id}'),
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: tileBg,
        borderRadius: DesignTokens.borderRadiusLarge,
      ),
      alignment: Alignment.center,
      child: TbIcon(
        iconKind,
        size: DesignTokens.iconMedium,
        color: tileFg,
        semanticLabel: device.type,
      ),
    );

    final heroOrIcon = enableHero
        ? Hero(tag: 'device-${device.id}', child: iconBox)
        : iconBox;

    final statusBadge =
        (device.active && sensorStatus == SensorNodeStatus.watch)
        ? TbStatusBadge(
            key: const ValueKey<String>('watch'),
            label: l10n.tr('THEO DÕI', 'WATCH'),
            icon: TbIconKind.severityWarning,
            tone: TbStatusTone.warning,
            compact: true,
          )
        : TbStatusBadge.online(
            device.active,
            key: ValueKey<bool>(device.active),
            compact: true,
          );

    return Material(
      key: Key('device-row-${device.id}'),
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.45)
          : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: DesignTokens.borderRadiusLarge,
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: TbPressScale(
        onTap: onTap,
        child: ConstrainedBox(
          // Equal row heights whether or not telemetry is present.
          constraints: const BoxConstraints(minHeight: _rowMinHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TbListRow(
                title: device.name,
                meta: subtitleParts.join(' · '),
                leading: heroOrIcon,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: DesignTokens.spacing16,
                  vertical: DesignTokens.spacing8,
                ),
                trailing: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : DesignTokens.motionMedium,
                  child: statusBadge,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  DesignTokens.spacing16,
                  0,
                  DesignTokens.spacing16,
                  DesignTokens.spacing12,
                ),
                child: Wrap(
                  spacing: DesignTokens.spacing8,
                  runSpacing: DesignTokens.spacing8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _DeviceRegionPill(
                      key: Key('device-region-pill-${device.id}'),
                      label: region.shortLabel(isVi: l10n.isVi),
                      isAssigned: region.isAssigned,
                    ),
                    for (final entry in telemetryEntries)
                      TbMetricPill(
                        icon: TbIcons.kindForTelemetryKey(entry.key),
                        value: entry.value,
                      ),
                    if (telemetryEntries.isEmpty && device.createdTime > 0)
                      Text(
                        _relativeTime(device.createdTime, isVi: l10n.isVi),
                        style: TbTextStyles.tabular(
                          textTheme.labelSmall ?? TbTextStyles.labelSmall,
                        ).copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
