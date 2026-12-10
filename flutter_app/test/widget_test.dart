import 'package:flutter_test/flutter_test.dart';
import 'package:rilievo_disto/main.dart';

void main() {
  testWidgets('RilievoDistoApp builds smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const RilievoDistoApp());
    expect(find.byType(RilievoDistoApp), findsOneWidget);
  });
}
