import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/widgets/tb_trend_chart.dart';

Widget _host(Widget child) => MaterialApp(
  theme: tbLightTheme(),
  home: Scaffold(body: SizedBox(width: 320, child: child)),
);

String _whole(double v) => v.round().toString();

void main() {
  testWidgets('labels the value range and the start, middle and end times', (
    tester,
  ) async {
    final t0 = DateTime(2026, 11, 30, 8).millisecondsSinceEpoch;
    final t1 = DateTime(2026, 11, 30, 9).millisecondsSinceEpoch;
    await tester.pumpWidget(
      _host(
        TbTrendChart(
          samples: [(ts: t0, value: 3281), (ts: t1, value: 3288)],
          color: Colors.green,
          formatValue: _whole,
          semanticLabel: 'battery trend',
        ),
      ),
    );

    expect(find.text('3288'), findsOneWidget);
    expect(find.text('3281'), findsOneWidget);
    expect(find.text('08:00'), findsOneWidget);
    expect(find.text('08:30'), findsOneWidget);
    expect(find.text('09:00'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'battery trend',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows dates as well as times for spans over 36 hours', (
    tester,
  ) async {
    final t0 = DateTime(2026, 11, 28, 8).millisecondsSinceEpoch;
    final t1 = DateTime(2026, 11, 30, 8).millisecondsSinceEpoch;
    await tester.pumpWidget(
      _host(
        TbTrendChart(
          samples: [(ts: t0, value: 1), (ts: t1, value: 2)],
          color: Colors.blue,
          formatValue: _whole,
          semanticLabel: 'week trend',
        ),
      ),
    );

    expect(find.text('11-28 08:00'), findsOneWidget);
    expect(find.text('11-30 08:00'), findsOneWidget);
  });

  testWidgets('a single reading shows one time label and flat range labels', (
    tester,
  ) async {
    final t0 = DateTime(2026, 11, 30, 8).millisecondsSinceEpoch;
    await tester.pumpWidget(
      _host(
        TbTrendChart(
          samples: [(ts: t0, value: 5)],
          color: Colors.red,
          formatValue: _whole,
          semanticLabel: 'single trend',
        ),
      ),
    );

    expect(find.text('08:00'), findsOneWidget);
    expect(find.text('5'), findsNWidgets(2));
  });
}
