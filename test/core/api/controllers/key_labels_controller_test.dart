import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/key_labels_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';

import '../../../helpers/fake_app_preferences.dart';

void main() {
  late FakeAppPreferences prefs;
  late ProviderContainer container;

  setUp(() {
    prefs = FakeAppPreferences();
    container = ProviderContainer(
      overrides: [tbAppPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
  });

  test(
    'setLabel stores the name on this device and keyLabelFor falls back to the key',
    () async {
      await container.read(keyLabelsProvider.future);
      await container
          .read(keyLabelsProvider.notifier)
          .setLabel('fw_state', '  Firmware state  ');

      final labels = container.read(keyLabelsProvider).requireValue;
      expect(labels, {'fw_state': 'Firmware state'});
      expect(prefs.keyLabels, {'fw_state': 'Firmware state'});
      expect(keyLabelFor(labels, 'fw_state'), 'Firmware state');
      expect(keyLabelFor(labels, 'temperature'), 'temperature');
    },
  );

  test('a blank name removes the saved label', () async {
    await container.read(keyLabelsProvider.future);
    final notifier = container.read(keyLabelsProvider.notifier);
    await notifier.setLabel('fw_state', 'Firmware state');
    await notifier.setLabel('fw_state', '   ');

    expect(container.read(keyLabelsProvider).requireValue, isEmpty);
    expect(prefs.keyLabels, isEmpty);
  });

  test('a failed write rolls the state back and rethrows', () async {
    await container.read(keyLabelsProvider.future);
    await container
        .read(keyLabelsProvider.notifier)
        .setLabel('fw_state', 'Firmware state');
    prefs.failKeyLabelWrites = true;

    await expectLater(
      container
          .read(keyLabelsProvider.notifier)
          .setLabel('fw_state', 'Renamed'),
      throwsA(isA<StateError>()),
    );
    expect(container.read(keyLabelsProvider).requireValue, {
      'fw_state': 'Firmware state',
    });
    expect(prefs.keyLabels, {'fw_state': 'Firmware state'});
  });

  test('labels saved earlier are loaded on the next launch', () async {
    prefs.keyLabels = {'battery_pct': 'Battery'};
    final loaded = await container.read(keyLabelsProvider.future);
    expect(loaded, {'battery_pct': 'Battery'});
  });
}
