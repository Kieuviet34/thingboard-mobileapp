import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/modules/device/device_details_page.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    theme: tbLightTheme(),
    home: Scaffold(body: child),
  );

  testWidgets('tile shows the display name instead of the key', (tester) async {
    await tester.pumpWidget(
      host(
        const TbTelemetryTile(
          metricKey: 'fw_state',
          label: 'Firmware state',
          value: 'FAILED',
        ),
      ),
    );
    expect(find.text('Firmware state'), findsOneWidget);
    expect(find.text('fw_state'), findsNothing);
    expect(find.text('FAILED'), findsOneWidget);
  });

  testWidgets('tile without a label shows the key', (tester) async {
    await tester.pumpWidget(
      host(const TbTelemetryTile(metricKey: 'fw_state', value: 'FAILED')),
    );
    expect(find.text('fw_state'), findsOneWidget);
  });

  testWidgets('long-press calls onLongPress', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      host(
        TbTelemetryTile(
          metricKey: 'fw_state',
          value: 'FAILED',
          onLongPress: () => calls++,
        ),
      ),
    );
    await tester.longPress(find.text('FAILED'));
    expect(calls, 1);
  });
}
