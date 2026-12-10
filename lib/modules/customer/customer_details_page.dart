import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/customer_controller.dart';
import 'package:thingsboard_democloud_app/core/models/customer_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:url_launcher/url_launcher.dart';

/// Customer details screen displaying contact info, location, address, and quick actions.
class CustomerDetailsPage extends ConsumerWidget {
  const CustomerDetailsPage({
    super.key,
    required this.customerId,
    this.embedded = false,
    this.onLaunchUrl,
  });

  final String customerId;
  final bool embedded;
  final Future<bool> Function(Uri uri)? onLaunchUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final customerAsync = ref.watch(customerDetailsProvider(customerId));
    final scheme = Theme.of(context).colorScheme;

    final content = customerAsync.when(
      data: (customer) => _CustomerDetailsBody(
        customer: customer,
        onRefresh: () =>
            ref.refresh(customerDetailsProvider(customerId).future),
        onLaunchUrl: onLaunchUrl ?? _defaultLaunchUrl,
      ),
      loading: () => const _CustomerDetailsShimmer(),
      error: (error, _) {
        final failure = error is TbFailure ? error : null;
        final is403 = failure?.type == TbFailureType.permissionDenied;
        return TbEmptyState(
          icon: TbIconKind.customerOrg,
          title: is403
              ? l10n.accessRestricted
              : l10n.tr('Không tải được khách hàng', 'Failed to load customer'),
          subtitle: is403
              ? l10n.tr(
                  'Bạn không có quyền xem khách hàng này.',
                  'You do not have permission to view this customer organization.',
                )
              : (failure?.message ?? error.toString()),
          actionLabel: is403 ? null : l10n.retry,
          onAction: is403
              ? null
              : () => ref.invalidate(customerDetailsProvider(customerId)),
          isError: true,
        );
      },
    );

    if (embedded) {
      return Container(color: scheme.surface, child: content);
    }

    final title =
        customerAsync.valueOrNull?.title ??
        l10n.tr('Chi tiết khách hàng', 'Customer Details');
    return Scaffold(
      appBar: TbAppBar(canGoBack: true, title: Text(title)),
      body: SafeArea(bottom: false, child: content),
    );
  }

  static Future<bool> _defaultLaunchUrl(Uri uri) async {
    try {
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri);
      }
    } catch (_) {}
    return false;
  }
}

class _CustomerDetailsBody extends StatelessWidget {
  const _CustomerDetailsBody({
    required this.customer,
    required this.onRefresh,
    required this.onLaunchUrl,
  });

  final TbCustomerInfo customer;
  final Future<void> Function() onRefresh;
  final Future<bool> Function(Uri uri) onLaunchUrl;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final formattedCreated = customer.createdTime > 0
        ? DateFormat.yMMMd().format(
            DateTime.fromMillisecondsSinceEpoch(customer.createdTime),
          )
        : '';

    final formattedSince = customer.createdTime > 0
        ? DateFormat.yMMM().format(
            DateTime.fromMillisecondsSinceEpoch(customer.createdTime),
          )
        : '';

    final hasPhone = customer.phone.trim().isNotEmpty;
    final hasEmail = customer.email.trim().isNotEmpty;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DesignTokens.maxReadableWidth,
          ),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              DesignTokens.spacing16,
              DesignTokens.spacing16,
              DesignTokens.spacing16,
              DesignTokens.bottomScrollPadding(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TbStaggeredEntry(
                  index: 0,
                  child: _CustomerHeaderCard(
                    customer: customer,
                    sinceLabel: formattedSince,
                    onEmail: hasEmail
                        ? () =>
                              onLaunchUrl(Uri.parse('mailto:${customer.email}'))
                        : null,
                    onCall: hasPhone
                        ? () => onLaunchUrl(Uri.parse('tel:${customer.phone}'))
                        : null,
                  ),
                ),
                const SizedBox(height: DesignTokens.spacing16),
                if (hasPhone || hasEmail) ...[
                  TbStaggeredEntry(
                    index: 1,
                    child: TbSectionCard(
                      title: l10n.tr('Liên hệ', 'Contact'),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (hasEmail)
                            _ContactRow(
                              icon: Icons.email_outlined,
                              label: 'Email',
                              value: customer.email,
                              actionTooltip: l10n.tr('Gửi email', 'Send email'),
                              onAction: () => onLaunchUrl(
                                Uri.parse('mailto:${customer.email}'),
                              ),
                            ),
                          if (hasPhone)
                            _ContactRow(
                              icon: Icons.phone_outlined,
                              label: l10n.tr('Điện thoại', 'Phone'),
                              value: customer.phone,
                              actionTooltip: l10n.tr('Gọi điện', 'Call phone'),
                              onAction: () => onLaunchUrl(
                                Uri.parse('tel:${customer.phone}'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: DesignTokens.spacing16),
                ],
                TbStaggeredEntry(
                  index: 2,
                  child: TbSectionCard(
                    title: l10n.tr('Chi tiết', 'Details'),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TbKvRow(
                          label: l10n.tr('Vị trí', 'Location'),
                          value: customer.locationSummary,
                        ),
                        if (customer.address.isNotEmpty)
                          TbKvRow(
                            label: l10n.tr('Địa chỉ', 'Address'),
                            value: customer.address,
                          ),
                        if (customer.address2.isNotEmpty)
                          TbKvRow(
                            label: l10n.tr('Địa chỉ 2', 'Address 2'),
                            value: customer.address2,
                          ),
                        if (customer.zip.isNotEmpty)
                          TbKvRow(
                            label: l10n.tr('Mã bưu chính', 'ZIP'),
                            value: customer.zip,
                          ),
                        if (formattedCreated.isNotEmpty)
                          TbKvRow(
                            label: l10n.tr('Ngày tạo', 'Created'),
                            value: formattedCreated,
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
    );
  }
}

/// Highlighted header: tonal gradient, org tile, title, "since" chip and quick
/// email / call actions.
class _CustomerHeaderCard extends StatelessWidget {
  const _CustomerHeaderCard({
    required this.customer,
    required this.sinceLabel,
    required this.onEmail,
    required this.onCall,
  });

  final TbCustomerInfo customer;
  final String sinceLabel;
  final VoidCallback? onEmail;
  final VoidCallback? onCall;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final onColor = scheme.onPrimaryContainer;

    return Container(
      key: const Key('customer-header-card'),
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
                key: const Key('customer-header-tile'),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: DesignTokens.borderRadiusLarge,
                ),
                alignment: Alignment.center,
                child: TbIcon(
                  TbIconKind.customerOrg,
                  size: DesignTokens.iconMedium,
                  color: scheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: DesignTokens.spacing12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: DesignTokens.spacing2,
                  children: [
                    Text(
                      customer.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        color: onColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      sinceLabel.isNotEmpty
                          ? l10n.tr(
                              'Khách hàng · từ $sinceLabel',
                              'Customer · since $sinceLabel',
                            )
                          : l10n.tr('Khách hàng', 'Customer'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(color: onColor),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (onEmail != null || onCall != null)
            Row(
              spacing: DesignTokens.spacing8,
              children: [
                if (onEmail != null)
                  Expanded(
                    child: _QuickAction(
                      key: const Key('customer-quick-email'),
                      icon: Icons.email_outlined,
                      label: 'Email',
                      bg: scheme.tertiaryContainer,
                      fg: scheme.onTertiaryContainer,
                      onTap: onEmail!,
                    ),
                  ),
                if (onCall != null)
                  Expanded(
                    child: _QuickAction(
                      key: const Key('customer-quick-call'),
                      icon: Icons.phone_outlined,
                      label: l10n.tr('Gọi', 'Call'),
                      bg: scheme.secondaryContainer,
                      fg: scheme.onSecondaryContainer,
                      onTap: onCall!,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: bg,
        borderRadius: DesignTokens.borderRadiusLarge,
        child: TbPressScale(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: DesignTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DesignTokens.spacing12,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: DesignTokens.iconSmall, color: fg),
                  const SizedBox(width: DesignTokens.spacing8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelLarge?.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w600,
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

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.actionTooltip,
    required this.onAction,
  });

  final IconData icon;
  final String label;
  final String value;
  final String actionTooltip;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TbListRow(
      title: value,
      meta: label,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer,
          borderRadius: DesignTokens.borderRadiusLarge,
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: DesignTokens.iconMedium,
          color: scheme.onTertiaryContainer,
        ),
      ),
      trailing: IconButton(
        tooltip: actionTooltip,
        constraints: const BoxConstraints(
          minWidth: DesignTokens.minTouchTarget,
          minHeight: DesignTokens.minTouchTarget,
        ),
        padding: DesignTokens.paddingZero,
        icon: const Icon(Icons.open_in_new_rounded),
        onPressed: onAction,
      ),
      onTap: onAction,
    );
  }
}

class _CustomerDetailsShimmer extends StatelessWidget {
  const _CustomerDetailsShimmer();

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
          TbShimmer(height: 120),
          SizedBox(height: DesignTokens.spacing16),
          TbShimmer(height: 140),
        ],
      ),
    );
  }
}
