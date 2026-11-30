import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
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
    try {
      await widget.ref
          .read(keyLabelsProvider.notifier)
          .setLabel(widget.rawKey, label);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the name. Try again.')),
        );
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Display name'),
      content: TextField(
        key: const Key('key-label-field'),
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        decoration: InputDecoration(
          labelText: 'Name',
          helperText: 'Key: ${widget.rawKey}',
        ),
        onSubmitted: _save,
      ),
      actions: [
        TextButton(
          key: const Key('key-label-reset'),
          onPressed: () => _save(''),
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('key-label-save'),
          onPressed: () => _save(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
