// Smoke test: the app boots into the onboarding language step.
// (Replaces the flutter-create template counter test, which referenced a
// MyApp class this project never had.)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dizzy_today/main.dart';

void main() {
  testWidgets('app boots to onboarding language step', (tester) async {
    await tester.pumpWidget(const DizzyApp());
    await tester.pumpAndSettle();
    expect(find.byType(RadioListTile<String>), findsWidgets);
  });
}
