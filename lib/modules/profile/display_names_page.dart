import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/key_labels_controller.dart';
import 'package:thingsboard_democloud_app/modules/profile/key_label_dialog.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';

/// Lists every display name saved on this device. Each row shows the name and,
/// beneath it, the raw key the server uses.
class DisplayNamesPage extends ConsumerWidget {
  const DisplayNamesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final labels = ref.watch(keyLabelsProvider).valueOrNull ?? const {};
    final entries = labels.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));

    return Scaffold(
      appBar: TbAppBar(canGoBack: true, title: Text(l10n.displayNames)),
      body: entries.isEmpty
          ? TbEmptyState(
              icon: TbIconKind.temperature,
              title: l10n.tr('Chưa có tên hiển thị', 'No display names yet'),
              subtitle: l10n.tr(
                'Nhấn giữ vào một giá trị đo lường trên thiết bị để đặt tên.',
                'Long-press a telemetry value on a device to name it.',
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(DesignTokens.spacing16),
              itemCount: entries.length,
              itemBuilder: (context, i) {
                final e = entries[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: DesignTokens.spacing8),
                  child: TbListRow(
                    title: e.value,
                    meta: e.key,
                    trailing: IconButton(
                      tooltip: l10n.tr('Sửa ${e.key}', 'Edit ${e.key}'),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => showKeyLabelDialog(context, ref, e.key),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
