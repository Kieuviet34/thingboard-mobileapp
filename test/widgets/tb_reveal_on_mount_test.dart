import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/widgets/tb_reveal_on_mount.dart';

void main() {
  Widget host(Widget child, {bool reduceMotion = false}) => MaterialApp(
    theme: tbLightTheme(),
    builder: (context, c) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: c!,
    ),
    home: Scaffold(body: child),
  );

  FadeTransition fade(WidgetTester tester) => tester.widget<FadeTransition>(
    find.descendant(
      of: find.byType(TbRevealOnMount),
      matching: find.byType(FadeTransition),
    ),
  );

  testWidgets('starts transparent and reaches fully visible', (tester) async {
    await tester.pumpWidget(host(const TbRevealOnMount(child: Text('Row'))));
    expect(fade(tester).opacity.value, lessThan(1));
    await tester.pumpAndSettle();
    expect(fade(tester).opacity.value, 1);
    expect(find.text('Row'), findsOneWidget);
  });

  testWidgets('unmounting mid-animation disposes cleanly', (tester) async {
    await tester.pumpWidget(host(const TbRevealOnMount(child: Text('Row'))));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(host(const SizedBox()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion shows the child at once', (tester) async {
    await tester.pumpWidget(
      host(const TbRevealOnMount(child: Text('Row')), reduceMotion: true),
    );
    expect(fade(tester).opacity.value, 1);
  });
}
