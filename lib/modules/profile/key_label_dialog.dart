import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/key_labels_controller.dart';

/// Asks for a display name for [rawKey]. Saving a blank name, or Reset, falls
/// back to the raw key.
Future<void> showKeyLabelDialog(
  BuildContext context,
  WidgetRef ref,
  String rawKey,
) {
  final current = ref.read(keyLabelsProvider).valueOrNull?[rawKey] ?? '';
  return showDialog<void>(
    context: context,
    builder: (_) => _KeyLabelDialog(ref: ref, rawKey: rawKey, initial: current),
  );
}

class _KeyLabelDialog extends StatefulWidget {
  const _KeyLabelDialog({
    required this.ref,
    required this.rawKey,
    required this.initial,
  });

  final WidgetRef ref;
  final String rawKey;
  final String initial;

  @override
  State<_KeyLabelDialog> createState() => _KeyLabelDialogState();
}

class _KeyLabelDialogState extends State<_KeyLabelDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save(String label) async {
    final l10n = context.l10n;
    try {
      await widget.ref
          .read(keyLabelsProvider.notifier)
          .setLabel(widget.rawKey, label);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.tr(
                'Không thể lưu tên. Vui lòng thử lại.',
                'Could not save the name. Try again.',
              ),
            ),
          ),
        );
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.tr('Tên hiển thị', 'Display name')),
      content: TextField(
        key: const Key('key-label-field'),
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        decoration: InputDecoration(
          labelText: l10n.nameLabel,
          helperText: l10n.tr(
            'Khóa: ${widget.rawKey}',
            'Key: ${widget.rawKey}',
          ),
        ),
        onSubmitted: _save,
      ),
      actions: [
        TextButton(
          key: const Key('key-label-reset'),
          onPressed: () => _save(''),
          child: Text(l10n.reset),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('key-label-save'),
          onPressed: () => _save(_controller.text),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
