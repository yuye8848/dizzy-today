import 'package:flutter/material.dart';
import 'l10n/app_localizations.dart';

class IrisMeasurePage extends StatelessWidget {
  const IrisMeasurePage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.irisTestTitle)),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(s.irisTestIntro, style: const TextStyle(fontSize: 17)),
      ),
    );
  }
}
