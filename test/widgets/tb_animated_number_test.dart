import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';

Widget _host(Widget child, {bool reduceMotion = false}) => MaterialApp(
  theme: tbLightTheme(),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  testWidgets('TbAnimatedNumber settles on the target value with suffix', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const TbAnimatedNumber(value: 0, suffix: ' online')),
    );
    await tester.pumpWidget(
      _host(const TbAnimatedNumber(value: 7, suffix: ' online')),
    );
    await tester.pumpAndSettle();
    expect(find.text('7 online'), findsOneWidget);
  });

  testWidgets(
    'TbAnimatedNumber shows the value immediately with reduced motion',
    (tester) async {
      await tester.pumpWidget(
        _host(const TbAnimatedNumber(value: 3), reduceMotion: true),
      );
      expect(find.text('3'), findsOneWidget);
    },
  );

  testWidgets(
    'TbAnimatedNumber animates intermediate values when motion is allowed',
    (tester) async {
      await tester.pumpWidget(_host(const TbAnimatedNumber(value: 0)));
      await tester.pumpWidget(_host(const TbAnimatedNumber(value: 100)));
      await tester.pump(const Duration(milliseconds: 100));
      final shown = tester.widget<Text>(find.byType(Text)).data!;
      expect(int.parse(shown) > 0 && int.parse(shown) < 100, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('100'), findsOneWidget);
    },
  );
}
