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

/// Material 3 Devices list with profile filter, Online/Offline FilterChips,
/// debounced + instant accent-insensitive search, pagination, <=3-line telemetry rows,
/// and >=840dp 2-pane layout.
class DevicesListPage extends ConsumerStatefulWidget {
  const DevicesListPage({
    super.key,
    this.deviceProfileId,
    this.deviceType,
    this.active,
    this.searchMode = false,
    this.initialSelectedDeviceId,
  });

  final String? deviceProfileId;
  final String? deviceType;
  final bool? active;
  final bool searchMode;
  final String? initialSelectedDeviceId;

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

  static bool _matchesDeviceDraft(TbDeviceInfo d, String query) =>
      matchesSearchTokens(query, <String?>[
        d.name,
        d.label,
        d.type,
        d.deviceProfileName,
        d.ownerName,
        ...d.telemetry.keys,
        ...d.telemetry.values,
      ]);

  PagedListState<TbDeviceInfo> _applyDraftFilter(
    PagedListState<TbDeviceInfo> source, {
    required bool isFallbackWhileLoading,
  }) {
    final draft = _draftSearchText.trim();
    final filterLocal =
        isFallbackWhileLoading || (draft.isNotEmpty && draft != _searchText);
    if (!filterLocal && !isFallbackWhileLoading) {
      return source;
    }
    final filtered = source.items
        .where((d) {
          if (_activeFilter != null && d.active != _activeFilter) return false;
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
          if (draft.isNotEmpty && !_matchesDeviceDraft(d, draft)) {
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final query = _query;
    final devicesAsync = ref.watch(devicesListProvider(query));
    if (devicesAsync.valueOrNull case final loaded?) {
      if (loaded.items.isNotEmpty || _searchText.isEmpty) {
        _lastLoadedPage = loaded;
      }
    }
    final live = ref.watch(deviceLiveStatusProvider).valueOrNull;
    // A list filtered by Online or Offline was fetched before live changes:
    // refetch once per change that makes the loaded page disagree with live state.
    ref.listen(deviceLiveStatusProvider, (_, next) {
      final snapshot = next.valueOrNull;
      final loaded = ref.read(devicesListProvider(query)).valueOrNull;
      if (snapshot == null || loaded == null) return;
      if (ref.read(devicesListProvider(query)).isLoading) return;
      // The live count covers every device, so it only compares with a list that
      // is not narrowed by profile, type or search.
      final unnarrowed =
          _profileId == null && _profileTitle == null && _searchText.isEmpty;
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
        _searchText.isNotEmpty ||
        _draftSearchText.trim().isNotEmpty;

    final PreferredSizeWidget appBar = _isSearching
        ? TbAppSearchBar(
            searchHint: l10n.tr(
              'Tìm theo tên, nhãn, loại thiết bị...',
              'Search name, label, or type...',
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

    final filterBar = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing16,
        vertical: DesignTokens.spacing8,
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
        ],
      ),
    );

    Widget wrapWithFilters(Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        filterBar,
        Expanded(child: child),
      ],
    );

    Widget buildLoadedBody(PagedListState<TbDeviceInfo> rawPaged) {
      final paged = _applyDraftFilter(
        rawPaged,
        isFallbackWhileLoading: devicesAsync.isLoading,
      );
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
          itemCount: paged.items.length + (paged.hasNext ? 1 : 0),
          itemBuilder: (context, index) {
            if (index >= paged.items.length) {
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
            final device =
                live?.withStatus(paged.items[index]) ?? paged.items[index];
            final isSelected = useTwoPane && effectiveSelectedId == device.id;
            return Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spacing8),
              child: TbStaggeredEntry(
                key: ValueKey<String>(device.id),
                index: index,
                child: _DeviceListRow(
                  device: device,
                  selected: isSelected,
                  enableHero: !useTwoPane,
                  onTap: () => _openDevice(device, useTwoPane: useTwoPane),
                ),
              ),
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
          final preview = _applyDraftFilter(
            _lastLoadedPage!,
            isFallbackWhileLoading: true,
          );
          if (preview.items.isNotEmpty) {
            return buildLoadedBody(_lastLoadedPage!);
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
      data: buildLoadedBody,
    );

    return Scaffold(
      appBar: appBar,
      body: SafeArea(bottom: false, child: bodyContent),
    );
  }
}

class _DeviceListRow extends StatelessWidget {
  const _DeviceListRow({
    required this.device,
    required this.selected,
    required this.enableHero,
    required this.onTap,
  });

  final TbDeviceInfo device;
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
                  child: TbStatusBadge.online(
                    device.active,
                    key: ValueKey<bool>(device.active),
                    compact: true,
                  ),
                ),
              ),
              if (telemetryEntries.isNotEmpty)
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
                    children: [
                      for (final entry in telemetryEntries)
                        TbMetricPill(
                          icon: TbIcons.kindForTelemetryKey(entry.key),
                          value: entry.value,
                        ),
                    ],
                  ),
                )
              else if (device.createdTime > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    DesignTokens.spacing16,
                    0,
                    DesignTokens.spacing16,
                    DesignTokens.spacing12,
                  ),
                  child: Text(
                    _relativeTime(device.createdTime, isVi: l10n.isVi),
                    style: TbTextStyles.tabular(
                      textTheme.labelSmall ?? TbTextStyles.labelSmall,
                    ).copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
