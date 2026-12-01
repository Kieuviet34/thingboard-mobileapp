import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/ota_controller.dart';
import 'package:thingsboard_democloud_app/core/models/ota_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_search_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';

/// Tenant OTA packages repository screen (`/api/otaPackages`) with
/// Firmware/Software filter chips, debounced search, infinite pagination,
/// SHA-256 inspection, and adaptive 2-pane master-detail.
class OtaPackagesPage extends ConsumerStatefulWidget {
  const OtaPackagesPage({super.key});

  @override
  ConsumerState<OtaPackagesPage> createState() => _OtaPackagesPageState();
}

class _OtaPackagesPageState extends ConsumerState<OtaPackagesPage> {
  final ScrollController _scrollController = ScrollController();
  OtaPackageType? _selectedType;
  String? _searchQuery;
  bool _isSearching = false;
  String? _selectedPackageId;

  TbOtaPackageQuery get _query =>
      TbOtaPackageQuery(type: _selectedType, textSearch: _searchQuery);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    final current = _scrollController.offset;
    if (current >= max - 240) {
      ref.read(otaPackagesListProvider(_query).notifier).loadNextPage();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleSearch(String query) {
    final trimmed = query.trim();
    final next = trimmed.isEmpty ? null : trimmed;
    if (next != _searchQuery) {
      setState(() {
        _searchQuery = next;
      });
    }
  }

  void _closeSearch() {
    setState(() {
      _isSearching = false;
      _searchQuery = null;
    });
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: isError ? TextStyle(color: scheme.onErrorContainer) : null,
        ),
        backgroundColor: isError ? scheme.errorContainer : null,
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          bottomInset + DesignTokens.spacing16,
        ),
      ),
    );
  }

  Future<bool> _confirmAndDelete(TbOtaPackageInfo pkg) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete OTA package?'),
        content: Text('Remove "${pkg.displayTag}" permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;

    try {
      await ref
          .read(otaPackagesListProvider(_query).notifier)
          .deletePackage(pkg.id);
      if (mounted) {
        if (_selectedPackageId == pkg.id) {
          setState(() => _selectedPackageId = null);
        }
        _showSnackBar('Deleted ${pkg.displayTag}');
      }
      return true;
    } on TbFailure catch (e) {
      _showSnackBar(e.message, isError: true);
      return false;
    } catch (e) {
      _showSnackBar(e.toString(), isError: true);
      return false;
    }
  }

  Future<void> _openPackageSheet(
    TbOtaPackageInfo pkg,
    String profileLabel,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: 0.78,
        child: _OtaPackageDetailPane(
          pkg: pkg,
          profileLabel: profileLabel,
          onCopyChecksum: (checksum) {
            Clipboard.setData(ClipboardData(text: checksum));
            Navigator.of(sheetContext).pop();
            _showSnackBar('Checksum copied');
          },
          onDelete: () async {
            Navigator.of(sheetContext).pop();
            await _confirmAndDelete(pkg);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final isTwoPane = width >= DesignTokens.mediumMaxWidth;

    final otaAsync = ref.watch(otaPackagesListProvider(_query));
    final profilesState = ref.watch(deviceProfilesListProvider).valueOrNull;
    final profileNames = <String, String>{
      if (profilesState != null)
        for (final p in profilesState.items) p.id: p.name,
    };

    String resolveProfileName(String? id) {
      if (id == null || id.isEmpty) return 'All profiles';
      return profileNames[id] ??
          'Profile ${id.substring(0, id.length.clamp(0, 8))}';
    }

    final appBar = _isSearching
        ? TbAppSearchBar(
            searchHint: 'Search OTA packages...',
            onSearch: _handleSearch,
            leading: IconButton(
              tooltip: 'Close search',
              constraints: const BoxConstraints(
                minWidth: DesignTokens.minTouchTarget,
                minHeight: DesignTokens.minTouchTarget,
              ),
              icon: const Icon(Icons.arrow_back),
              onPressed: _closeSearch,
            ),
          )
        : TbAppBar(
            canGoBack: false,
            title: const Text('OTA Packages'),
            actions: [
              IconButton(
                tooltip: 'Search OTA packages',
                constraints: const BoxConstraints(
                  minWidth: DesignTokens.minTouchTarget,
                  minHeight: DesignTokens.minTouchTarget,
                ),
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => _isSearching = true),
              ),
            ],
          );

    final listContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignTokens.spacing16,
            vertical: DesignTokens.spacing8,
          ),
          child: Row(
            spacing: DesignTokens.spacing8,
            children: [
              FilterChip(
                label: const Text('All'),
                selected: _selectedType == null,
                onSelected: (_) => setState(() => _selectedType = null),
              ),
              FilterChip(
                label: const Text('Firmware'),
                selected: _selectedType == OtaPackageType.firmware,
                onSelected: (_) =>
                    setState(() => _selectedType = OtaPackageType.firmware),
              ),
              FilterChip(
                label: const Text('Software'),
                selected: _selectedType == OtaPackageType.software,
                onSelected: (_) =>
                    setState(() => _selectedType = OtaPackageType.software),
              ),
            ],
          ),
        ),
        Expanded(
          child: otaAsync.when(
            error: (error, _) {
              final failure = error is TbFailure ? error : null;
              final is403 = failure?.type == TbFailureType.permissionDenied;
              return TbEmptyState(
                icon: TbIconKind.navOta,
                title: is403
                    ? 'Access Restricted'
                    : 'Failed to load OTA packages',
                subtitle: is403
                    ? 'You do not have permission to view OTA packages.'
                    : (failure?.message ?? error.toString()),
                actionLabel: is403 ? null : 'Retry',
                onAction: is403
                    ? null
                    : () => ref
                          .read(otaPackagesListProvider(_query).notifier)
                          .refresh(),
                isError: true,
              );
            },
            loading: () => SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                DesignTokens.spacing16,
                DesignTokens.spacing4,
                DesignTokens.spacing16,
                DesignTokens.bottomScrollPadding(context),
              ),
              child: const TbShimmerList(itemCount: 6),
            ),
            data: (pagedState) {
              if (pagedState.items.isEmpty) {
                final isFiltered =
                    _searchQuery != null || _selectedType != null;
                return TbEmptyState(
                  icon: TbIconKind.navOta,
                  title: isFiltered
                      ? 'No matching packages'
                      : 'No OTA packages',
                  subtitle: isFiltered
                      ? 'Adjust your search or package type filter.'
                      : 'Uploaded firmware and software images appear here.',
                  actionLabel: isFiltered ? 'Clear filters' : null,
                  onAction: isFiltered
                      ? () => setState(() {
                          _searchQuery = null;
                          _selectedType = null;
                          _isSearching = false;
                        })
                      : null,
                );
              }

              if (isTwoPane &&
                  (_selectedPackageId == null ||
                      !pagedState.items.any(
                        (p) => p.id == _selectedPackageId,
                      ))) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && pagedState.items.isNotEmpty) {
                    setState(() {
                      _selectedPackageId = pagedState.items.first.id;
                    });
                  }
                });
              }

              return RefreshIndicator(
                onRefresh: () => ref
                    .read(otaPackagesListProvider(_query).notifier)
                    .refresh(),
                child: ListView.separated(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.spacing16,
                    DesignTokens.spacing4,
                    DesignTokens.spacing16,
                    DesignTokens.bottomScrollPadding(context),
                  ),
                  itemCount:
                      pagedState.items.length +
                      (pagedState.isLoadingMore ? 1 : 0),
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: DesignTokens.spacing8),
                  itemBuilder: (context, index) {
                    if (index >= pagedState.items.length) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: DesignTokens.spacing16,
                          ),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }

                    final pkg = pagedState.items[index];
                    final profileLabel = resolveProfileName(
                      pkg.deviceProfileId,
                    );
                    final isSelected =
                        isTwoPane && pkg.id == _selectedPackageId;

                    return TbStaggeredEntry(
                      index: index,
                      child: _OtaPackageCard(
                        pkg: pkg,
                        profileLabel: profileLabel,
                        isSelected: isSelected,
                        onTap: () {
                          if (isTwoPane) {
                            setState(() => _selectedPackageId = pkg.id);
                          } else {
                            _openPackageSheet(pkg, profileLabel);
                          }
                        },
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );

    final selectedPkg = otaAsync.valueOrNull?.items
        .where((p) => p.id == _selectedPackageId)
        .firstOrNull;

    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        bottom: false,
        child: isTwoPane
            ? Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: DesignTokens.maxReadableWidth,
                        ),
                        child: listContent,
                      ),
                    ),
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: scheme.outlineVariant,
                  ),
                  Expanded(
                    flex: 3,
                    child: selectedPkg != null
                        ? _OtaPackageDetailPane(
                            key: ValueKey(selectedPkg.id),
                            pkg: selectedPkg,
                            profileLabel: resolveProfileName(
                              selectedPkg.deviceProfileId,
                            ),
                            onCopyChecksum: (checksum) {
                              Clipboard.setData(ClipboardData(text: checksum));
                              _showSnackBar('Checksum copied');
                            },
                            onDelete: () => _confirmAndDelete(selectedPkg),
                          )
                        : Center(
                            child: Text(
                              'Select an OTA package',
                              style: Theme.of(context).textTheme.bodyLarge
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                  ),
                ],
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: DesignTokens.maxReadableWidth,
                  ),
                  child: listContent,
                ),
              ),
      ),
    );
  }
}

class _OtaPackageCard extends StatelessWidget {
  const _OtaPackageCard({
    required this.pkg,
    required this.profileLabel,
    required this.isSelected,
    required this.onTap,
  });

  final TbOtaPackageInfo pkg;
  final String profileLabel;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final statusColors = Theme.of(context).extension<TbStatusColors>();
    final isFirmware = pkg.type == OtaPackageType.firmware;

    final badgeBg = !pkg.isUploaded
        ? scheme.surfaceContainerHighest
        : (isFirmware ? scheme.primaryContainer : scheme.secondaryContainer);
    final badgeFg = !pkg.isUploaded
        ? scheme.onSurfaceVariant
        : (isFirmware
              ? scheme.onPrimaryContainer
              : scheme.onSecondaryContainer);

    final fileSummary = pkg.fileName?.trim().isNotEmpty == true
        ? pkg.fileName!
        : (pkg.url?.trim().isNotEmpty == true ? 'External URL' : 'Draft');

    return Semantics(
      button: true,
      selected: isSelected,
      label:
          '${pkg.displayTag}, ${pkg.type.label}, $profileLabel, ${pkg.formattedSize}',
      child: Material(
        color: isSelected
            ? scheme.secondaryContainer.withValues(alpha: 0.45)
            : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusLarge,
          side: BorderSide(
            color: isSelected ? scheme.primary : scheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: DesignTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DesignTokens.spacing12,
                vertical: DesignTokens.spacing12,
              ),
              child: Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: DesignTokens.borderRadiusMedium,
                    ),
                    child: SizedBox.square(
                      dimension: DesignTokens.iconXl,
                      child: Center(
                        child: TbIcon(
                          TbIconKind.navOta,
                          size: DesignTokens.iconSmall,
                          color: badgeFg,
                          filled: pkg.isUploaded,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: DesignTokens.spacing12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                pkg.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: DesignTokens.spacing8),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: DesignTokens.borderRadiusRound,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: DesignTokens.spacing8,
                                  vertical: DesignTokens.spacing2,
                                ),
                                child: Text(
                                  'v${pkg.version}',
                                  maxLines: 1,
                                  style: TbTextStyles.tabular(
                                    textTheme.labelSmall ??
                                        TbTextStyles.labelSmall,
                                  ).copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: DesignTokens.spacing4),
                        Text(
                          '$profileLabel · $fileSummary · ${pkg.formattedSize}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TbTextStyles.tabular(
                            textTheme.bodySmall ?? TbTextStyles.bodySmall,
                          ).copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: DesignTokens.spacing8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: pkg.isUploaded
                          ? (statusColors?.onlineContainer ?? badgeBg)
                          : scheme.surfaceContainerHighest,
                      borderRadius: DesignTokens.borderRadiusRound,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DesignTokens.spacing8,
                        vertical: DesignTokens.spacing4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            pkg.isUploaded
                                ? Icons.check_circle_outline
                                : Icons.schedule_outlined,
                            size: DesignTokens.iconXs,
                            color: pkg.isUploaded
                                ? (statusColors?.onOnlineContainer ?? badgeFg)
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: DesignTokens.spacing4),
                          Text(
                            pkg.isUploaded ? pkg.type.label : 'Draft',
                            style: textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: pkg.isUploaded
                                  ? (statusColors?.onOnlineContainer ?? badgeFg)
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OtaPackageDetailPane extends StatelessWidget {
  const _OtaPackageDetailPane({
    super.key,
    required this.pkg,
    required this.profileLabel,
    required this.onCopyChecksum,
    required this.onDelete,
  });

  final TbOtaPackageInfo pkg;
  final String profileLabel;
  final ValueChanged<String> onCopyChecksum;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final createdStr = pkg.createdTime > 0
        ? DateFormat(
            'yyyy-MM-dd HH:mm',
          ).format(DateTime.fromMillisecondsSinceEpoch(pkg.createdTime))
        : '—';
    final checksum = pkg.checksum?.trim() ?? '';

    return ListView(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        DesignTokens.spacing8,
        DesignTokens.spacing16,
        DesignTokens.bottomScrollPadding(context),
      ),
      children: [
        Row(
          children: [
            TbIcon(
              TbIconKind.navOta,
              size: DesignTokens.iconMedium,
              color: scheme.primary,
              filled: true,
            ),
            const SizedBox(width: DesignTokens.spacing12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pkg.displayTag,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${pkg.type.label} · $profileLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: DesignTokens.spacing16),
        TbSectionCard(
          title: 'Package Metadata',
          child: Column(
            children: [
              TbKvRow(label: 'Title', value: pkg.title),
              TbKvRow(label: 'Version', value: pkg.version),
              TbKvRow(label: 'Tag', value: pkg.displayTag),
              TbKvRow(label: 'Profile', value: profileLabel),
              TbKvRow(label: 'Created', value: createdStr),
              if (pkg.description.isNotEmpty)
                TbKvRow(label: 'Note', value: pkg.description),
            ],
          ),
        ),
        const SizedBox(height: DesignTokens.spacing12),
        TbSectionCard(
          title: 'Binary & Integrity',
          trailing: checksum.isNotEmpty
              ? IconButton(
                  tooltip: 'Copy checksum',
                  constraints: const BoxConstraints(
                    minWidth: DesignTokens.minTouchTarget,
                    minHeight: DesignTokens.minTouchTarget,
                  ),
                  icon: const Icon(
                    Icons.copy_outlined,
                    size: DesignTokens.iconSmall,
                  ),
                  onPressed: () => onCopyChecksum(checksum),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TbKvRow(
                label: 'File',
                value: pkg.fileName ?? pkg.url ?? 'Not uploaded',
              ),
              TbKvRow(label: 'Size', value: pkg.formattedSize),
              TbKvRow(label: 'Content-Type', value: pkg.contentType ?? '—'),
              TbKvRow(label: 'Algorithm', value: pkg.checksumAlgorithm ?? '—'),
              if (checksum.isNotEmpty) ...[
                const SizedBox(height: DesignTokens.spacing8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: DesignTokens.borderRadiusMedium,
                  ),
                  child: Padding(
                    padding: DesignTokens.paddingSmall,
                    child: SelectableText(
                      checksum,
                      style: TbTextStyles.tabular(
                        textTheme.bodySmall ?? TbTextStyles.bodySmall,
                      ).copyWith(fontFamily: 'monospace'),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: DesignTokens.spacing16),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.error,
              side: BorderSide(color: scheme.error.withValues(alpha: 0.5)),
              minimumSize: const Size(
                DesignTokens.minTouchTarget,
                DesignTokens.buttonHeightLarge,
              ),
            ),
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete package'),
          ),
        ),
      ],
    );
  }
}
