// Smoke test: first launch must NOT open on a language-choice page
// when the system language is supported (user report 2026-11-11:
// "first open still makes me choose a language"), and must NOT open
// on a role picker either (role removed, user decision 2026-11-12 -
// single-role product). Onboarding starts directly at the guide
// step. The test environment's system locale is en-US.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dizzy_today/main.dart';

void main() {
  testWidgets('app boots to onboarding guide step, no language or role page',
      (tester) async {
    await tester.pumpWidget(const DizzyApp());
    await tester.pumpAndSettle();
    expect(find.byType(RadioListTile<String>), findsNothing);
    expect(find.text('Who will use this phone?'), findsNothing);
    expect(find.text('How it works for you'), findsOneWidget);
    expect(systemLanguageSupported(), isTrue); // en-US test environment
  });
}
