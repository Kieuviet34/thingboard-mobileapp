import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/widgets/alarm_quick_actions.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    theme: tbLightTheme(),
    home: Scaffold(body: child),
  );

  testWidgets('shows labelled Ack and Clear and calls their callbacks', (
    tester,
  ) async {
    var acks = 0;
    var clears = 0;
    await tester.pumpWidget(
      host(
        AlarmQuickActions(
          ackKey: const Key('ack'),
          clearKey: const Key('clear'),
          onAck: () => acks++,
          onClear: () => clears++,
        ),
      ),
    );
    expect(find.text('Ack'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ack')));
    await tester.tap(find.byKey(const Key('clear')));
    expect((acks, clears), (1, 1));
    expect(
      tester.getSize(find.byKey(const Key('ack'))).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('a null callback hides its button', (tester) async {
    await tester.pumpWidget(host(AlarmQuickActions(onClear: () {})));
    expect(find.text('Ack'), findsNothing);
    expect(find.text('Clear'), findsOneWidget);
  });

  testWidgets('no callbacks renders nothing', (tester) async {
    await tester.pumpWidget(host(const AlarmQuickActions()));
    expect(find.byType(TextButton), findsNothing);
  });
}
