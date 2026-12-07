import 'package:flutter/material.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';

/// Ack and Clear as labelled buttons, shared by the Alarms list and a device's
/// Alarms tab. A null callback hides that button; both null renders nothing.
class AlarmQuickActions extends StatelessWidget {
  const AlarmQuickActions({
    super.key,
    this.onAck,
    this.onClear,
    this.ackKey,
    this.clearKey,
  });

  final VoidCallback? onAck;
  final VoidCallback? onClear;
  final Key? ackKey;
  final Key? clearKey;

  @override
  Widget build(BuildContext context) {
    if (onAck == null && onClear == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    const minimumSize = Size(
      DesignTokens.minTouchTarget,
      DesignTokens.minTouchTarget,
    );
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: DesignTokens.spacing8,
      runSpacing: DesignTokens.spacing4,
      children: [
        if (onAck != null)
          TextButton.icon(
            key: ackKey,
            style: TextButton.styleFrom(minimumSize: minimumSize),
            onPressed: onAck,
            icon: const Icon(Icons.check, size: DesignTokens.iconSmall),
            label: Text(l10n.ackShort),
          ),
        if (onClear != null)
          TextButton.icon(
            key: clearKey,
            style: TextButton.styleFrom(minimumSize: minimumSize),
            onPressed: onClear,
            icon: const Icon(Icons.done_all, size: DesignTokens.iconSmall),
            label: Text(l10n.clearShort),
          ),
      ],
    );
  }
}
