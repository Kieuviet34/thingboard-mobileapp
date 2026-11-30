import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/widgets/paged_list_helpers.dart';

void main() {
  test('normalizeSearchQuery trims and treats blank as no search', () {
    expect(normalizeSearchQuery('  pump  '), 'pump');
    expect(normalizeSearchQuery('   '), isNull);
    expect(normalizeSearchQuery(''), isNull);
  });

  testWidgets('isNearBottom is true only within the threshold of the end', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListView.builder(
          controller: controller,
          itemCount: 200,
          itemBuilder: (_, i) => SizedBox(height: 100, child: Text('$i')),
        ),
      ),
    );
    final pos = controller.position;
    expect(isNearBottom(pos), isFalse);
    controller.jumpTo(pos.maxScrollExtent - 100);
    await tester.pump();
    expect(isNearBottom(pos), isTrue);
  });
}
