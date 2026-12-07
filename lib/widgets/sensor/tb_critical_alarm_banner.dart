import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_notification_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// High-contrast M3 active unacknowledged alarm banner with one-tap Acknowledge.
class TbCriticalAlarmBanner extends ConsumerWidget {
  const TbCriticalAlarmBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref
        .watch(alarmNotificationControllerProvider)
        .valueOrNull;
    final topAlarm = authState?.topAlarm;
    if (topAlarm == null) {
      return const SizedBox.shrink();
    }

    final l10n = context.l10n;
    final statusColors = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isCritical =
        topAlarm.severity == AlarmSeverity.critical ||
        topAlarm.severity == AlarmSeverity.major;

    final bgColor = isCritical
        ? statusColors.criticalContainer
        : statusColors.warningContainer;
    final fgColor = isCritical
        ? statusColors.onCriticalContainer
        : statusColors.onWarningContainer;
    final accentColor = isCritical
        ? statusColors.critical
        : statusColors.warning;

    final originator = topAlarm.displayOriginator.isNotEmpty
        ? topAlarm.displayOriginator
        : 'Sensor';
    final headline = l10n.alarmAlertHeadline(originator, topAlarm.type);

    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Active alarm: $headline',
      child: Material(
        key: const Key('critical-alarm-banner'),
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusLarge,
          side: BorderSide(color: accentColor.withValues(alpha: 0.55)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(AppRoutes.alarmDetailsPath(topAlarm.id)),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: DesignTokens.spacing12,
              vertical: DesignTokens.spacing8,
            ),
            child: Wrap(
              spacing: DesignTokens.spacing8,
              runSpacing: DesignTokens.spacing8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 180),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TbIcons.severity(
                        topAlarm.severity,
                        size: DesignTokens.iconSmall,
                        color: accentColor,
                      ),
                      const SizedBox(width: DesignTokens.spacing8),
                      Flexible(
                        child: Text(
                          headline,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelLarge?.copyWith(
                            color: fgColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: DesignTokens.minTouchTarget,
                  ),
                  child: FilledButton.tonal(
                    key: const Key('critical-alarm-ack-btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: accentColor,
                      foregroundColor: isCritical
                          ? statusColors.onCritical
                          : statusColors.onWarning,
                      padding: const EdgeInsets.symmetric(
                        horizontal: DesignTokens.spacing12,
                      ),
                    ),
                    onPressed: () async {
                      try {
                        await ref
                            .read(alarmNotificationControllerProvider.notifier)
                            .acknowledgeAlarm(topAlarm.id);
                      } catch (_) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.couldNotAckAlarm)),
                        );
                      }
                    },
                    child: Text(l10n.acknowledge),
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

/// AppBar / header action button opening the Alarm Notification Authority sheet.
class TbAlarmAuthorityIconButton extends ConsumerWidget {
  const TbAlarmAuthorityIconButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref
        .watch(alarmNotificationControllerProvider)
        .valueOrNull;
    final authorized = authState?.isFullyAuthorized ?? false;
    final statusColors = TbStatusColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return IconButton(
      key: const Key('alarm-authority-button'),
      tooltip: authorized
          ? 'Alarm notifications active'
          : 'Grant alarm notification authority',
      constraints: const BoxConstraints(
        minWidth: DesignTokens.minTouchTarget,
        minHeight: DesignTokens.minTouchTarget,
      ),
      onPressed: () => showTbAlarmAuthoritySheet(context),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(
            authorized
                ? Icons.notifications_active_outlined
                : Icons.notification_important_outlined,
            color: authorized ? statusColors.online : statusColors.warning,
          ),
          if (!authorized)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: statusColors.critical,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.surface, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens the M3 modal sheet for granting OS + ThingsBoard alarm notification authority.
Future<void> showTbAlarmAuthoritySheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => const _TbAlarmAuthoritySheet(),
  );
}

class _TbAlarmAuthoritySheet extends ConsumerWidget {
  const _TbAlarmAuthoritySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(alarmNotificationControllerProvider);
    final authState = asyncState.valueOrNull;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final osGranted = authState?.osPermissionGranted ?? false;
    final tbEnabled = authState?.tbAlarmDeliveryEnabled ?? true;
    final isUpdating = authState?.isUpdating ?? false;
    final activeCount = authState?.activeUnacknowledgedAlarms.length ?? 0;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          DesignTokens.spacing8,
          DesignTokens.spacing16,
          MediaQuery.viewInsetsOf(context).bottom + DesignTokens.spacing24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TbIcon(
                    TbIconKind.navAlarms,
                    size: DesignTokens.iconMedium,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: DesignTokens.spacing12),
                  Expanded(
                    child: Text(
                      'Alarm Notification Authority',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TbStatusBadge(
                    label: (osGranted && tbEnabled) ? 'ACTIVE' : 'REQUIRED',
                    icon: (osGranted && tbEnabled)
                        ? TbIconKind.livePulse
                        : TbIconKind.severityWarning,
                    tone: (osGranted && tbEnabled)
                        ? TbStatusTone.online
                        : TbStatusTone.warning,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: DesignTokens.spacing16),
              Material(
                color: scheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: DesignTokens.borderRadiusLarge,
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      leading: Icon(
                        osGranted
                            ? Icons.verified_user_outlined
                            : Icons.security_update_warning_outlined,
                        color: scheme.primary,
                      ),
                      title: const Text('Device System Alerts'),
                      subtitle: Text(
                        osGranted ? 'Authorized' : 'Permission required',
                      ),
                      trailing: TbStatusBadge(
                        label: osGranted ? 'GRANTED' : 'OFF',
                        icon: osGranted
                            ? TbIconKind.statusCleared
                            : TbIconKind.offlineNode,
                        tone: osGranted
                            ? TbStatusTone.online
                            : TbStatusTone.offline,
                        compact: true,
                      ),
                    ),
                    Divider(height: 1, color: scheme.outlineVariant),
                    SwitchListTile(
                      key: const Key('tb-alarm-delivery-switch'),
                      secondary: Icon(
                        Icons.cloud_sync_outlined,
                        color: scheme.primary,
                      ),
                      title: const Text('ThingsBoard Alarm Delivery'),
                      subtitle: Text('Unacknowledged active: $activeCount'),
                      value: tbEnabled,
                      onChanged: isUpdating
                          ? null
                          : (val) async {
                              await ref
                                  .read(
                                    alarmNotificationControllerProvider
                                        .notifier,
                                  )
                                  .setThingsBoardAlarmDelivery(val);
                            },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: DesignTokens.spacing16),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: DesignTokens.minTouchTarget,
                ),
                child: FilledButton.icon(
                  key: const Key('grant-alarm-authority-btn'),
                  onPressed: isUpdating
                      ? null
                      : () async {
                          final ok = await ref
                              .read(
                                alarmNotificationControllerProvider.notifier,
                              )
                              .grantAlarmAuthority();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'Alarm notification authority granted'
                                    : 'System notification permission not granted',
                              ),
                            ),
                          );
                          if (ok) {
                            Navigator.of(context).pop();
                          }
                        },
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: Text(
                    (osGranted && tbEnabled)
                        ? 'Re-verify Alarm Authority'
                        : 'Grant Alarm Authority',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
