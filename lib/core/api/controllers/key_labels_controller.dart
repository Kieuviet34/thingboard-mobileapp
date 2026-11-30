import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';

/// User-chosen names for telemetry and attribute keys. Stored on this device
/// only (the server never sees them), keyed by the raw key, so a name applies
/// to that key on every device.
class KeyLabelsNotifier extends AsyncNotifier<Map<String, String>> {
  @override
  Future<Map<String, String>> build() =>
      ref.read(tbAppPreferencesProvider).getKeyLabels();

  /// Sets [key]'s name. A blank [label] removes it, so the raw key shows again.
  Future<void> setLabel(String key, String label) async {
    final trimmed = label.trim();
    // Wait for the stored map first: saving over a still-loading state would
    // write back only the new name and drop the rest.
    final next = Map<String, String>.of(await future);
    if (trimmed.isEmpty) {
      next.remove(key);
    } else {
      next[key] = trimmed;
    }
    state = AsyncData(next);
    await ref.read(tbAppPreferencesProvider).setKeyLabels(next);
  }
}

final keyLabelsProvider =
    AsyncNotifierProvider<KeyLabelsNotifier, Map<String, String>>(
      KeyLabelsNotifier.new,
    );

/// The name to show for [key]: the user's label, or the raw key.
String keyLabelFor(Map<String, String> labels, String key) =>
    labels[key] ?? key;
