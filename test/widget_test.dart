import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rilievo_disto/main.dart';

void main() {
  testWidgets('RilievoDistoApp builds and renders main shell', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const RilievoDistoApp());
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(RilievoDistoApp), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
