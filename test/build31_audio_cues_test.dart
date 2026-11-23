// Build31 item 1: bundled prompt sounds. The TTS route died
// on the user's handset (no en-US voice on a Chinese-ROM
// device -> the build29 self-check honestly degraded to
// vibration-only -> "no voice, ever", three builds running).
// The fix removes the device engine from the loop: nine
// pre-recorded clips ship in assets/cues/, english mode plays
// them without ever consulting TTS, chinese mode falls back
// to them when its engine check fails, and the settings page
// can play every clip on demand (the acceptance test the user
// can run without recording anything).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/voice_guide.dart';

void main() {
  group('cue asset table', () {
    test('every cue has a bundled clip, parallel to the phrases', () {
      for (final cue in VoiceCue.values) {
        expect(kCueAudioAssets[cue], isNotNull, reason: '$cue');
        expect(kCueAudioAssets[cue]!, startsWith('cues/'), reason: '$cue');
        expect(kCueAudioAssets[cue]!, endsWith('.mp3'), reason: '$cue');
        expect(kEnglishCuePhrases[cue], isNotNull, reason: '$cue');
      }
      expect(kCueAudioAssets.length, VoiceCue.values.length);
    });
  });

  group('cueChannelFor: mode -> channel mapping', () {
    test('english is ALWAYS the bundled audio, TTS never consulted', () {
      expect(
          cueChannelFor(mode: PromptMode.english, ttsReady: true),
          CueChannel.audio);
      expect(
          cueChannelFor(mode: PromptMode.english, ttsReady: false),
          CueChannel.audio);
    });

    test('chinese is TTS when healthy, bundled audio when not', () {
      expect(
          cueChannelFor(mode: PromptMode.chinese, ttsReady: true),
          CueChannel.tts);
      expect(
          cueChannelFor(mode: PromptMode.chinese, ttsReady: false),
          CueChannel.audio,
          reason: 'the fallback is what "never silent" means');
    });

    test('vibration and off have no audible channel', () {
      for (final ready in [true, false]) {
        expect(cueChannelFor(mode: PromptMode.vibration, ttsReady: ready),
            CueChannel.none);
        expect(cueChannelFor(mode: PromptMode.off, ttsReady: ready),
            CueChannel.none);
      }
    });
  });

  group('settings cue preview', () {
    testWidgets('the entry exists and opens a page with all nine cues',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        locale: const Locale('en'),
        home: const SettingsPage(),
      ));
      await tester.pump();
      expect(find.text('Preview prompt sounds'), findsOneWidget);
      await tester.tap(find.text('Preview prompt sounds'));
      await tester.pumpAndSettle();
      expect(find.byType(CuePreviewPage), findsOneWidget);
      // Tapping a row plays through the shared preview player.
      // The platform player is absent in tests, so the play
      // call is intercepted - what is asserted is the wiring:
      // this row asks for THIS cue.
      sharedCueAudio.playOverride = (_) async {};
      addTearDown(() => sharedCueAudio.playOverride = null);
      await tester.tap(find.text('No face found'));
      await tester.pump();
      expect(sharedCueAudio.lastPlayed, VoiceCue.noFace);
      // All nine cues have a row. The page is a ListView, so
      // rows below the fold are only built once scrolled to -
      // assert each cue's row by scrolling it into view rather
      // than counting built tiles. Rows are located by their
      // English-phrase SUBTITLE (a phrase can also be a row's
      // title - 'Good' is both - so a bare text finder is
      // ambiguous).
      Finder rowFor(String phrase) => find.byWidgetPredicate((w) =>
          w is ListTile &&
          w.subtitle is Text &&
          (w.subtitle as Text).data == phrase);
      for (final cue in VoiceCue.values) {
        final row = rowFor(kEnglishCuePhrases[cue]!);
        await tester.scrollUntilVisible(row, 120);
        expect(row, findsOneWidget, reason: '$cue');
      }
    });
  });
}
