// Smoke test: first launch must NOT open on a language-choice page
// when the system language is supported (user report 2026-11-11:
// "first open still makes me choose a language"). The test
// environment's system locale is en-US, so onboarding should start
// directly at the role step; the language page only appears for
// unsupported system languages.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dizzy_today/main.dart';

void main() {
  testWidgets('app boots to onboarding role step, no language page',
      (tester) async {
    await tester.pumpWidget(const DizzyApp());
    await tester.pumpAndSettle();
    expect(find.byType(RadioListTile<String>), findsNothing);
    expect(find.text('Who will use this phone?'), findsOneWidget);
    expect(systemLanguageSupported(), isTrue); // en-US test environment
  });
}
