import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/tenant_controller.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/tenant_models.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/paged_list_helpers.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_search_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_metric_pill.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

enum _TenantAdminSection {
  overview,
  entityViews,
  edges;

  String localizedLabel(TbStrings l10n) => switch (this) {
    _TenantAdminSection.overview => l10n.tr('Tổng quan', 'Overview'),
    _TenantAdminSection.entityViews => l10n.tr('Chế độ xem', 'Views'),
    _TenantAdminSection.edges => l10n.tr('Biên (Edge)', 'Edges'),
  };
}

enum _SysAdminSection {
  tenants,
  profiles;

  String localizedLabel(TbStrings l10n) => switch (this) {
    _SysAdminSection.tenants => l10n.tr('Tổ chức', 'Tenants'),
    _SysAdminSection.profiles => l10n.tr('Cấu hình', 'Profiles'),
  };
}

/// Role-aware Tenant workspace screen:
/// - `TENANT_ADMIN`: Tenant info + subscription usage, Entity Views, and Edge gateways.
/// - `SYS_ADMIN`: Paginated Tenants CRUD and Tenant Profiles management.
class TenantPage extends ConsumerStatefulWidget {
  const TenantPage({super.key});

  @override
  ConsumerState<TenantPage> createState() => _TenantPageState();
}

class _TenantPageState extends ConsumerState<TenantPage> {
  _TenantAdminSection _tenantSection = _TenantAdminSection.overview;
  _SysAdminSection _sysSection = _SysAdminSection.tenants;
  bool _isSearching = false;
  String? _searchQuery;

  void _handleSearch(String query) {
    final next = normalizeSearchQuery(query);
    if (next != _searchQuery) {
      setState(() => _searchQuery = next);
    }
  }

  void _closeSearch() {
    setState(() {
      _isSearching = false;
      _searchQuery = null;
    });
  }

  Future<void> _openTenantEditor({
    TbTenantInfo? existing,
    required bool isSysAdmin,
  }) async {
    final l10n = context.l10n;
    final submitted = await showModalBottomSheet<TbTenantInfo>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _TenantEditorSheet(existing: existing),
    );

    if (submitted == null || !mounted) return;
    try {
      if (isSysAdmin) {
        await ref
            .read(tenantsListProvider(_searchQuery).notifier)
            .saveTenant(submitted);
      } else {
        await ref.read(currentTenantInfoProvider.notifier).save(submitted);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.tr('Đã lưu tổ chức', 'Tenant saved'))),
        );
      }
    } on TbFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final authState = ref.watch(authProvider).valueOrNull;
    final authority = authState is AuthAuthenticated
        ? authState.user.authority
        : Authority.unknown;
    final isSysAdmin = authority == Authority.sysAdmin;
    final canAccess = canAccessTenantWorkspace(authority);

    final showSearchAction =
        canAccess &&
        (isSysAdmin || _tenantSection != _TenantAdminSection.overview);

    final appBar = _isSearching
        ? TbAppSearchBar(
            searchHint: l10n.tr('Tìm kiếm...', 'Search...'),
            onSearch: _handleSearch,
            leading: IconButton(
              tooltip: l10n.closeSearch,
              constraints: const BoxConstraints(
                minWidth: DesignTokens.minTouchTarget,
                minHeight: DesignTokens.minTouchTarget,
              ),
              icon: const Icon(Icons.arrow_back),
              onPressed: _closeSearch,
            ),
          )
        : TbAppBar(
            canGoBack: true,
            title: Text(
              isSysAdmin ? l10n.tr('Các tổ chức', 'Tenants') : l10n.tenantTitle,
            ),
            actions: [
              if (showSearchAction)
                IconButton(
                  tooltip: l10n.tr('Tìm kiếm', 'Search'),
                  constraints: const BoxConstraints(
                    minWidth: DesignTokens.minTouchTarget,
                    minHeight: DesignTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.search),
                  onPressed: () => setState(() => _isSearching = true),
                ),
            ],
          );

    if (!canAccess) {
      return Scaffold(
        appBar: appBar,
        body: SafeArea(
          bottom: false,
          child: TbEmptyState(
            icon: TbIconKind.customerOrg,
            title: l10n.accessRestricted,
            subtitle: l10n.tr(
              'Khu vực tổ chức yêu cầu quyền Quản trị Tổ chức hoặc Hệ thống.',
              'Tenant workspace requires Tenant or System Admin role.',
            ),
            isError: true,
          ),
        ),
      );
    }

    return Scaffold(
      appBar: appBar,
      floatingActionButton:
          (isSysAdmin && _sysSection == _SysAdminSection.tenants)
          ? FloatingActionButton(
              key: const Key('add_tenant_fab'),
              tooltip: l10n.tr('Tạo tổ chức mới', 'New tenant'),
              onPressed: () => _openTenantEditor(isSysAdmin: true),
              child: const Icon(Icons.add),
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: DesignTokens.maxReadableWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    DesignTokens.spacing16,
                    DesignTokens.spacing12,
                    DesignTokens.spacing16,
                    DesignTokens.spacing8,
                  ),
                  child: isSysAdmin
                      ? SegmentedButton<_SysAdminSection>(
                          showSelectedIcon: false,
                          selected: {_sysSection},
                          onSelectionChanged: (s) {
                            if (s.isNotEmpty) {
                              setState(() {
                                _sysSection = s.first;
                                _closeSearch();
                              });
                            }
                          },
                          segments: [
                            for (final tab in _SysAdminSection.values)
                              ButtonSegment<_SysAdminSection>(
                                value: tab,
                                label: Text(tab.localizedLabel(l10n)),
                              ),
                          ],
                        )
                      : SegmentedButton<_TenantAdminSection>(
                          showSelectedIcon: false,
                          selected: {_tenantSection},
                          onSelectionChanged: (s) {
                            if (s.isNotEmpty) {
                              setState(() {
                                _tenantSection = s.first;
                                _closeSearch();
                              });
                            }
                          },
                          segments: [
                            for (final tab in _TenantAdminSection.values)
                              ButtonSegment<_TenantAdminSection>(
                                value: tab,
                                label: Text(tab.localizedLabel(l10n)),
                              ),
                          ],
                        ),
                ),
                Expanded(
                  child: isSysAdmin
                      ? (_sysSection == _SysAdminSection.tenants
                            ? _SysAdminTenantsList(
                                searchQuery: _searchQuery,
                                onEdit: (t) => _openTenantEditor(
                                  existing: t,
                                  isSysAdmin: true,
                                ),
                              )
                            : _SysAdminProfilesList(searchQuery: _searchQuery))
                      : switch (_tenantSection) {
                          _TenantAdminSection.overview =>
                            _TenantOverviewSection(
                              onEdit: (t) => _openTenantEditor(
                                existing: t,
                                isSysAdmin: false,
                              ),
                            ),
                          _TenantAdminSection.entityViews =>
                            _TenantEntityViewsList(searchQuery: _searchQuery),
                          _TenantAdminSection.edges => _TenantEdgesList(
                            searchQuery: _searchQuery,
                          ),
                        },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TenantOverviewSection extends ConsumerWidget {
  const _TenantOverviewSection({required this.onEdit});

  final ValueChanged<TbTenantInfo> onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final tenantAsync = ref.watch(currentTenantInfoProvider);
    final subAsync = ref.watch(tenantSubscriptionSummaryProvider);
    final homeDashAsync = ref.watch(tenantHomeDashboardProvider);

    return tenantAsync.when(
      loading: () => SingleChildScrollView(
        padding: _listPadding(context),
        child: const TbShimmerList(itemCount: 3),
      ),
      error: (error, _) {
        final failure = error is TbFailure ? error : null;
        final is403 = failure?.type == TbFailureType.permissionDenied;
        return TbEmptyState(
          icon: TbIconKind.customerOrg,
          title: is403
              ? l10n.accessRestricted
              : l10n.tr('Không tải được tổ chức', 'Failed to load tenant'),
          subtitle: failure?.message,
          actionLabel: is403 ? null : l10n.retry,
          onAction: is403
              ? null
              : () => ref.invalidate(currentTenantInfoProvider),
          isError: true,
        );
      },
      data: (tenant) {
        if (tenant == null) {
          return TbEmptyState(
            icon: TbIconKind.customerOrg,
            title: l10n.tr('Chưa có hồ sơ tổ chức', 'No tenant profile'),
          );
        }

        final sub = subAsync.valueOrNull;
        final homeDash = homeDashAsync.valueOrNull;
        final location = tenant.locationSummary;

        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(currentTenantInfoProvider);
            ref.invalidate(tenantSubscriptionSummaryProvider);
            ref.invalidate(tenantHomeDashboardProvider);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: _listPadding(context),
            children: [
              TbStaggeredEntry(
                index: 0,
                child: TbSectionCard(
                  title: l10n.tr('Tổ chức', 'Organization'),
                  trailing: IconButton(
                    key: const Key('edit_tenant_button'),
                    tooltip: l10n.tr('Sửa tổ chức', 'Edit tenant'),
                    constraints: const BoxConstraints(
                      minWidth: DesignTokens.minTouchTarget,
                      minHeight: DesignTokens.minTouchTarget,
                    ),
                    padding: DesignTokens.paddingZero,
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => onEdit(tenant),
                  ),
                  child: Column(
                    children: [
                      TbListRow(
                        leading: _TonalTile(
                          icon: TbIconKind.customerOrg,
                          container: scheme.primaryContainer,
                          on: scheme.onPrimaryContainer,
                        ),
                        title: tenant.title,
                        meta: _joinMeta([
                          tenant.tenantProfileName,
                          tenant.region,
                        ]),
                        trailing: TbStatusBadge.online(
                          tenant.active,
                          compact: true,
                        ),
                      ),
                      if (location.isNotEmpty)
                        TbKvRow(
                          label: l10n.tr('Vị trí', 'Location'),
                          value: location,
                        ),
                      if (tenant.email.isNotEmpty)
                        TbKvRow(label: 'Email', value: tenant.email),
                      if (tenant.phone.isNotEmpty)
                        TbKvRow(
                          label: l10n.tr('Điện thoại', 'Phone'),
                          value: tenant.phone,
                        ),
                    ],
                  ),
                ),
              ),
              if (sub != null) ...[
                const SizedBox(height: DesignTokens.spacing12),
                TbStaggeredEntry(
                  index: 1,
                  child: TbSectionCard(
                    title:
                        sub.planName ?? l10n.tr('Gói dịch vụ', 'Subscription'),
                    trailing: (sub.state != null && sub.state!.isNotEmpty)
                        ? _MetaChip(label: sub.state!)
                        : null,
                    child: sub.usage.isEmpty
                        ? const SizedBox.shrink()
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (sub.usage['devices'] != null)
                                Expanded(
                                  child: _UsageStat(
                                    icon: TbIconKind.sensorNode,
                                    label: l10n.devicesTitle,
                                    used: _asInt(sub.usage['devices']),
                                    max: _asInt(sub.usage['maxDevices']),
                                  ),
                                ),
                              if (sub.usage['devices'] != null &&
                                  sub.usage['assets'] != null)
                                const SizedBox(width: DesignTokens.spacing12),
                              if (sub.usage['assets'] != null)
                                Expanded(
                                  child: _UsageStat(
                                    icon: TbIconKind.assetBuilding,
                                    label: l10n.assetsTitle,
                                    used: _asInt(sub.usage['assets']),
                                    max: _asInt(sub.usage['maxAssets']),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
              ],
              if (homeDash?.dashboardId != null) ...[
                const SizedBox(height: DesignTokens.spacing12),
                TbStaggeredEntry(
                  index: 2,
                  child: TbSectionCard(
                    title: l10n.tr('Bảng điều khiển chính', 'Home dashboard'),
                    child: TbListRow(
                      leading: _TonalTile(
                        icon: TbIconKind.dashboardTile,
                        container: scheme.secondaryContainer,
                        on: scheme.onSecondaryContainer,
                      ),
                      title: l10n.tr(
                        'Trang chủ: ${homeDash!.dashboardId}',
                        'Home: ${homeDash.dashboardId}',
                      ),
                      meta: homeDash.hideDashboardToolbar
                          ? l10n.tr('Tối giản', 'Clean')
                          : l10n.tr('Thanh công cụ', 'Toolbar'),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

EdgeInsets _listPadding(BuildContext context, {bool hasFab = false}) =>
    EdgeInsets.fromLTRB(
      DesignTokens.spacing16,
      DesignTokens.spacing8,
      DesignTokens.spacing16,
      DesignTokens.bottomScrollPadding(
        context,
        extra: hasFab
            ? DesignTokens.spacing64 + DesignTokens.spacing24
            : DesignTokens.spacing16,
      ),
    );

String _joinMeta(List<String> parts) =>
    parts.where((p) => p.isNotEmpty).join(' · ');

/// Refreshable list page: one [TbSectionCard] holding [TbListRow] items.
class _SectionList extends StatelessWidget {
  const _SectionList({
    required this.title,
    required this.onRefresh,
    required this.children,
    this.hasFab = false,
  });

  final String title;
  final Future<void> Function() onRefresh;
  final List<Widget> children;
  final bool hasFab;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: _listPadding(context, hasFab: hasFab),
        children: [
          TbSectionCard(
            title: title,
            trailing: _CountChip(count: children.length),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++)
                  TbStaggeredEntry(index: i, child: children[i]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TenantEntityViewsList extends ConsumerWidget {
  const _TenantEntityViewsList({required this.searchQuery});

  final String? searchQuery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final viewsAsync = ref.watch(tenantEntityViewsProvider(searchQuery));

    return viewsAsync.when(
      loading: () => SingleChildScrollView(
        padding: _listPadding(context),
        child: const TbShimmerList(itemCount: 4),
      ),
      error: (err, _) => TbEmptyState(
        icon: TbIconKind.relationsGraph,
        title: l10n.tr('Không tải được chế độ xem', 'Failed to load views'),
        subtitle: err is TbFailure ? err.message : null,
        actionLabel: l10n.retry,
        isError: true,
        onAction: () =>
            ref.read(tenantEntityViewsProvider(searchQuery).notifier).refresh(),
      ),
      data: (paged) {
        if (paged.items.isEmpty) {
          return TbEmptyState(
            icon: TbIconKind.relationsGraph,
            title: l10n.tr('Chưa có chế độ xem thực thể', 'No entity views'),
          );
        }
        return _SectionList(
          title: l10n.tr('Chế độ xem', 'Views'),
          onRefresh: () => ref
              .read(tenantEntityViewsProvider(searchQuery).notifier)
              .refresh(),
          children: [
            for (final view in paged.items)
              TbListRow(
                leading: _TonalTile(
                  icon: TbIconKind.relationsGraph,
                  container: scheme.tertiaryContainer,
                  on: scheme.onTertiaryContainer,
                ),
                title: view.name,
                meta: _joinMeta([view.type, view.ownerName]),
              ),
          ],
        );
      },
    );
  }
}

class _TenantEdgesList extends ConsumerWidget {
  const _TenantEdgesList({required this.searchQuery});

  final String? searchQuery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final status = TbStatusColors.of(context);
    final edgesAsync = ref.watch(tenantEdgesProvider(searchQuery));

    return edgesAsync.when(
      loading: () => SingleChildScrollView(
        padding: _listPadding(context),
        child: const TbShimmerList(itemCount: 4),
      ),
      error: (err, _) => TbEmptyState(
        icon: TbIconKind.gateway,
        title: l10n.tr('Không tải được nút biên', 'Failed to load edges'),
        subtitle: err is TbFailure ? err.message : null,
        actionLabel: l10n.retry,
        isError: true,
        onAction: () =>
            ref.read(tenantEdgesProvider(searchQuery).notifier).refresh(),
      ),
      data: (paged) {
        if (paged.items.isEmpty) {
          return TbEmptyState(
            icon: TbIconKind.gateway,
            title: l10n.tr('Chưa có nút biên', 'No edge instances'),
          );
        }
        return _SectionList(
          title: l10n.tr('Biên (Edge)', 'Edges'),
          onRefresh: () =>
              ref.read(tenantEdgesProvider(searchQuery).notifier).refresh(),
          children: [
            for (final edge in paged.items)
              TbListRow(
                leading: _TonalTile(
                  icon: TbIconKind.gateway,
                  container: status.onlineContainer,
                  on: status.onOnlineContainer,
                ),
                title: edge.name,
                meta: _joinMeta([edge.type, edge.label]),
              ),
          ],
        );
      },
    );
  }
}

class _SysAdminTenantsList extends ConsumerWidget {
  const _SysAdminTenantsList({required this.searchQuery, required this.onEdit});

  final String? searchQuery;
  final ValueChanged<TbTenantInfo> onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final tenantsAsync = ref.watch(tenantsListProvider(searchQuery));

    return tenantsAsync.when(
      loading: () => SingleChildScrollView(
        padding: _listPadding(context, hasFab: true),
        child: const TbShimmerList(itemCount: 4),
      ),
      error: (err, _) => TbEmptyState(
        icon: TbIconKind.customerOrg,
        title: l10n.tr('Không tải được tổ chức', 'Failed to load tenants'),
        subtitle: err is TbFailure ? err.message : null,
        actionLabel: l10n.retry,
        isError: true,
        onAction: () =>
            ref.read(tenantsListProvider(searchQuery).notifier).refresh(),
      ),
      data: (paged) {
        if (paged.items.isEmpty) {
          return TbEmptyState(
            icon: TbIconKind.customerOrg,
            title: l10n.tr('Chưa có tổ chức', 'No tenants'),
          );
        }
        return _SectionList(
          title: l10n.tr('Tổ chức', 'Tenants'),
          hasFab: true,
          onRefresh: () =>
              ref.read(tenantsListProvider(searchQuery).notifier).refresh(),
          children: [
            for (final tenant in paged.items)
              TbListRow(
                leading: _TonalTile(
                  icon: TbIconKind.customerOrg,
                  container: scheme.primaryContainer,
                  on: scheme.onPrimaryContainer,
                ),
                title: tenant.title,
                meta: _joinMeta([tenant.tenantProfileName, tenant.email]),
                trailing: IconButton(
                  tooltip: l10n.tr('Xóa tổ chức', 'Delete tenant'),
                  constraints: const BoxConstraints(
                    minWidth: DesignTokens.minTouchTarget,
                    minHeight: DesignTokens.minTouchTarget,
                  ),
                  padding: DesignTokens.paddingZero,
                  icon: Icon(Icons.delete_outline, color: scheme.error),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (dialogCtx) => AlertDialog(
                        title: Text(l10n.tr('Xóa tổ chức?', 'Delete tenant?')),
                        content: Text(
                          l10n.tr(
                            'Xóa tổ chức "${tenant.title}"? Hành động này không thể hoàn tác.',
                            'Delete tenant "${tenant.title}"? This cannot be undone.',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(dialogCtx).pop(false),
                            child: Text(l10n.cancel),
                          ),
                          FilledButton(
                            key: const Key('confirm_delete_tenant_button'),
                            style: FilledButton.styleFrom(
                              backgroundColor: scheme.error,
                              foregroundColor: scheme.onError,
                            ),
                            onPressed: () => Navigator.of(dialogCtx).pop(true),
                            child: Text(l10n.delete),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true || !context.mounted) return;
                    try {
                      await ref
                          .read(tenantsListProvider(searchQuery).notifier)
                          .deleteTenant(tenant.id);
                    } on TbFailure catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(e.message)));
                      }
                    }
                  },
                ),
                onTap: () => onEdit(tenant),
              ),
          ],
        );
      },
    );
  }
}

class _SysAdminProfilesList extends ConsumerWidget {
  const _SysAdminProfilesList({required this.searchQuery});

  final String? searchQuery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final profilesAsync = ref.watch(tenantProfilesListProvider(searchQuery));

    return profilesAsync.when(
      loading: () => SingleChildScrollView(
        padding: _listPadding(context),
        child: const TbShimmerList(itemCount: 4),
      ),
      error: (err, _) => TbEmptyState(
        icon: TbIconKind.attributesTag,
        title: l10n.tr('Không tải được cấu hình', 'Failed to load profiles'),
        subtitle: err is TbFailure ? err.message : null,
        actionLabel: l10n.retry,
        isError: true,
        onAction: () => ref
            .read(tenantProfilesListProvider(searchQuery).notifier)
            .refresh(),
      ),
      data: (paged) {
        if (paged.items.isEmpty) {
          return TbEmptyState(
            icon: TbIconKind.attributesTag,
            title: l10n.tr('Chưa có cấu hình tổ chức', 'No tenant profiles'),
          );
        }
        return _SectionList(
          title: l10n.tr('Cấu hình', 'Profiles'),
          onRefresh: () => ref
              .read(tenantProfilesListProvider(searchQuery).notifier)
              .refresh(),
          children: [
            for (final profile in paged.items)
              TbListRow(
                leading: _TonalTile(
                  icon: TbIconKind.attributesTag,
                  container: scheme.secondaryContainer,
                  on: scheme.onSecondaryContainer,
                ),
                title: profile.name,
                meta: profile.description,
                trailing: profile.isDefault
                    ? _MetaChip(label: l10n.tr('Mặc định', 'Default'))
                    : TextButton(
                        onPressed: () => ref
                            .read(
                              tenantProfilesListProvider(searchQuery).notifier,
                            )
                            .setDefault(profile.id),
                        child: Text(l10n.tr('Đặt mặc định', 'Set default')),
                      ),
              ),
          ],
        );
      },
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing8,
        vertical: DesignTokens.spacing2,
      ),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: DesignTokens.borderRadiusRound,
      ),
      child: Text(
        label,
        style: textTheme.labelSmall?.copyWith(
          color: scheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

int? _asInt(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// 44dp rounded tonal icon tile used as a row's leading widget.
class _TonalTile extends StatelessWidget {
  const _TonalTile({
    required this.icon,
    required this.container,
    required this.on,
  });

  final TbIconKind icon;
  final Color container;
  final Color on;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('tenant_tonal_tile'),
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: container,
        borderRadius: BorderRadius.circular(DesignTokens.radiusLarge),
      ),
      child: TbIcon(icon, color: on),
    );
  }
}

/// Small tonal chip showing an animated item count.
class _CountChip extends StatelessWidget {
  const _CountChip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('tenant_count_chip'),
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing8,
        vertical: DesignTokens.spacing2,
      ),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: DesignTokens.borderRadiusRound,
      ),
      child: TbAnimatedNumber(
        value: count,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Subscription usage stat: animated used count, optional limit and a progress bar.
class _UsageStat extends StatelessWidget {
  const _UsageStat({
    required this.icon,
    required this.label,
    required this.used,
    required this.max,
  });

  final TbIconKind icon;
  final String label;
  final int? used;
  final int? max;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final usedValue = used ?? 0;
    final limit = (max != null && max! > 0) ? max : null;
    final ratio = limit == null ? 0.0 : (usedValue / limit).clamp(0.0, 1.0);
    final pct = (ratio * 100).round();

    return Semantics(
      container: true,
      label: limit == null
          ? '$label $usedValue'
          : l10n.tr(
              '$label $usedValue trên $limit',
              '$label $usedValue of $limit',
            ),
      child: Container(
        key: const Key('tenant_usage_stat'),
        padding: const EdgeInsets.all(DesignTokens.spacing12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DesignTokens.radiusLarge),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [scheme.primaryContainer, scheme.surfaceContainerLow],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                TbIcon(
                  icon,
                  size: DesignTokens.iconSmall,
                  color: scheme.onPrimaryContainer,
                ),
                const SizedBox(width: DesignTokens.spacing8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: DesignTokens.spacing8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                TbAnimatedNumber(
                  value: usedValue,
                  style: textTheme.headlineSmall?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (limit != null)
                  Flexible(
                    child: Text(
                      ' / $limit',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelLarge?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
            if (limit != null) ...[
              const SizedBox(height: DesignTokens.spacing8),
              ClipRRect(
                borderRadius: DesignTokens.borderRadiusRound,
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 6,
                  color: scheme.primary,
                  backgroundColor: scheme.surface,
                ),
              ),
              const SizedBox(height: DesignTokens.spacing8),
              TbMetricPill(
                icon: icon,
                label: l10n.tr('Đã dùng', 'Used'),
                value: '$pct%',
                accentColor: scheme.primary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TenantEditorSheet extends StatefulWidget {
  const _TenantEditorSheet({this.existing});

  final TbTenantInfo? existing;

  @override
  State<_TenantEditorSheet> createState() => _TenantEditorSheetState();
}

class _TenantEditorSheetState extends State<_TenantEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _regionCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _countryCtrl;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _titleCtrl = TextEditingController(text: existing?.title ?? '');
    _regionCtrl = TextEditingController(text: existing?.region ?? '');
    _emailCtrl = TextEditingController(text: existing?.email ?? '');
    _phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    _cityCtrl = TextEditingController(text: existing?.city ?? '');
    _countryCtrl = TextEditingController(text: existing?.country ?? '');
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _regionCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _cityCtrl.dispose();
    _countryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sheetL10n = context.l10n;
    final existing = widget.existing;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing20,
        DesignTokens.spacing20,
        DesignTokens.spacing20,
        MediaQuery.viewInsetsOf(context).bottom + DesignTokens.spacing20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              existing == null
                  ? sheetL10n.tr('Tạo tổ chức mới', 'New Tenant')
                  : sheetL10n.tr('Sửa tổ chức', 'Edit Tenant'),
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: DesignTokens.spacing16),
            TbSectionCard(
              title: sheetL10n.tr('Chi tiết', 'Details'),
              child: Column(
                children: [
                  TextField(
                    key: const Key('tenant_title_field'),
                    controller: _titleCtrl,
                    decoration: InputDecoration(
                      labelText: sheetL10n.tr('Tên tổ chức', 'Title'),
                    ),
                  ),
                  const SizedBox(height: DesignTokens.spacing12),
                  TextField(
                    key: const Key('tenant_region_field'),
                    controller: _regionCtrl,
                    decoration: InputDecoration(
                      labelText: sheetL10n.tr('Khu vực', 'Region'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: DesignTokens.spacing12),
            TbSectionCard(
              title: sheetL10n.tr('Liên hệ', 'Contact'),
              child: Column(
                children: [
                  TextField(
                    key: const Key('tenant_email_field'),
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email'),
                  ),
                  const SizedBox(height: DesignTokens.spacing12),
                  TextField(
                    key: const Key('tenant_phone_field'),
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: sheetL10n.tr('Điện thoại', 'Phone'),
                    ),
                  ),
                  const SizedBox(height: DesignTokens.spacing12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('tenant_city_field'),
                          controller: _cityCtrl,
                          decoration: InputDecoration(
                            labelText: sheetL10n.tr('Thành phố', 'City'),
                          ),
                        ),
                      ),
                      const SizedBox(width: DesignTokens.spacing12),
                      Expanded(
                        child: TextField(
                          key: const Key('tenant_country_field'),
                          controller: _countryCtrl,
                          decoration: InputDecoration(
                            labelText: sheetL10n.tr('Quốc gia', 'Country'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: DesignTokens.spacing20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(sheetL10n.cancel),
                ),
                const SizedBox(width: DesignTokens.spacing8),
                FilledButton(
                  key: const Key('save_tenant_button'),
                  onPressed: () {
                    final title = _titleCtrl.text.trim();
                    if (title.isEmpty) return;
                    final base =
                        existing ?? const TbTenantInfo(id: '', title: '');
                    Navigator.of(context).pop(
                      base.copyWith(
                        title: title,
                        region: _regionCtrl.text.trim(),
                        email: _emailCtrl.text.trim(),
                        phone: _phoneCtrl.text.trim(),
                        city: _cityCtrl.text.trim(),
                        country: _countryCtrl.text.trim(),
                      ),
                    );
                  },
                  child: Text(sheetL10n.save),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
