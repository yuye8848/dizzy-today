// Build29 item 6: the prompt redesign (user ruling 2026-11-23).
// Voice prompts become short English phrases (en-US, at most
// three words each) with the graded vibration kept; a TTS
// self-check on record-page entry decides - on the record -
// whether speech exists at all; the settings choice replaces
// the old on/off switch, whose stored value migrates.
import 'package:dizzy_today/voice_guide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('English phrase table', () {
    test('every cue has a phrase', () {
      for (final cue in VoiceCue.values) {
        expect(kEnglishCuePhrases[cue], isNotNull, reason: '$cue');
        expect(kEnglishCuePhrases[cue]!, isNotEmpty, reason: '$cue');
      }
    });

    test('every phrase is at most three words', () {
      for (final e in kEnglishCuePhrases.entries) {
        expect(e.value.trim().split(RegExp(r'\s+')).length,
            lessThanOrEqualTo(3),
            reason: '${e.key}: "${e.value}"');
      }
    });

    test("the user's named phrases are exact", () {
      expect(kEnglishCuePhrases[VoiceCue.noFace], 'No face');
      expect(kEnglishCuePhrases[VoiceCue.tooFar], 'Closer');
      expect(kEnglishCuePhrases[VoiceCue.tooClose], 'Move back');
      expect(kEnglishCuePhrases[VoiceCue.unsteady], 'Hold still');
      expect(kEnglishCuePhrases[VoiceCue.aligned], 'Good');
      expect(kEnglishCuePhrases[VoiceCue.tooDark], 'Too dark');
    });
  });

  group('prompt mode migration', () {
    test('a stored mode code always wins', () {
      expect(
          migratePromptMode(storedCode: 'zh', legacyVoiceEnabled: false),
          PromptMode.chinese);
      expect(
          migratePromptMode(storedCode: 'off', legacyVoiceEnabled: true),
          PromptMode.off);
      expect(
          migratePromptMode(
              storedCode: 'vibration', legacyVoiceEnabled: null),
          PromptMode.vibration);
    });

    test('legacy off was deliberate: it migrates to off', () {
      expect(migratePromptMode(legacyVoiceEnabled: false), PromptMode.off);
    });

    test('legacy on (or never set) migrates to the new default', () {
      expect(
          migratePromptMode(legacyVoiceEnabled: true), PromptMode.english);
      expect(migratePromptMode(), PromptMode.english);
    });

    test('codes round-trip; unknown codes land on the default', () {
      for (final m in PromptMode.values) {
        expect(promptModeFromCode(promptModeCode(m)), m);
      }
      expect(promptModeFromCode('bogus'), PromptMode.english);
      expect(promptModeFromCode(null), PromptMode.english);
    });
  });

  group('VoiceGuideLogic dark / unsteady channels', () {
    test('sustained dark speaks Too dark under the repeat rule', () {
      final l = VoiceGuideLogic();
      expect(l.onDark(true, 0), isNull);
      expect(l.onDark(true, 699), isNull);
      expect(l.onDark(true, 700), VoiceCue.tooDark);
      expect(l.onDark(true, 3000), isNull, reason: 'repeat window');
      expect(l.onDark(false, 3100), isNull);
      expect(l.onDark(true, 3200), isNull,
          reason: 'a new dark spell restarts the stability clock');
      expect(l.onDark(true, 3900), isNull,
          reason: 'still inside the first cue\'s repeat window');
      expect(l.onDark(true, 10701), VoiceCue.tooDark);
    });

    test('sustained shaking speaks Hold still; calm never does', () {
      final l = VoiceGuideLogic();
      expect(l.onShaky(false, 0), isNull);
      expect(l.onShaky(false, 5000), isNull);
      expect(l.onShaky(true, 6000), isNull);
      expect(l.onShaky(true, 6700), VoiceCue.unsteady);
    });
  });

  group('VoiceGuide self-check and dispatch', () {
    // Build31 (item 1) rewrote this group's english-mode and
    // failed-check cases: english cues are bundled audio clips
    // now (the device TTS engine is never probed in that mode),
    // and a failed chinese-mode check falls back to the clips
    // instead of going silent. The build29 wordings asserted
    // the TTS dispatch this item retired.
    testWidgets('english mode: no probe, cues play the bundled clip',
        (tester) async {
      final g = VoiceGuide();
      g.mode = PromptMode.english;
      var probed = false;
      g.probeOverride = (_) async {
        probed = true;
        return true;
      };
      g.cueAudio.playOverride = (_) async {};
      expect(await g.checkSpeech('zh'), isTrue);
      expect(probed, isFalse,
          reason: 'english mode never consults the TTS engine');
      expect(g.ttsAvailable, isNull,
          reason: 'no probe ran, so no probe result is claimed');
      expect(g.speechReady, isTrue);
      await tester.runAsync(() => g.announce(VoiceCue.noFace, '没找到脸'));
      expect(g.cueAudio.lastPlayed, VoiceCue.noFace,
          reason: 'the clip channel took the cue');
      expect(g.lastSpokenText, isNull,
          reason: 'TTS was not handed anything');
      await tester.runAsync(() => g.announce(VoiceCue.tooClose, '太近了'));
      expect(g.cueAudio.lastPlayed, VoiceCue.tooClose);
    });

    testWidgets('chinese mode: cues speak the localized text',
        (tester) async {
      final g = VoiceGuide();
      g.mode = PromptMode.chinese;
      String? probedTag;
      g.probeOverride = (tag) async {
        probedTag = tag;
        return true;
      };
      expect(await g.checkSpeech('zh'), isTrue);
      expect(probedTag, 'zh-CN');
      expect(g.ttsAvailable, isTrue);
      await tester.runAsync(() => g.announce(VoiceCue.noFace, '没找到脸'));
      expect(g.lastSpokenText, '没找到脸');
      expect(g.cueAudio.lastPlayed, isNull,
          reason: 'a healthy engine means the clips stay silent');
    });

    testWidgets('FAILED chinese self-check: bundled-clip fallback, '
        'never silence', (tester) async {
      final g = VoiceGuide();
      g.mode = PromptMode.chinese;
      g.probeOverride = (_) async => false;
      g.cueAudio.playOverride = (_) async {};
      expect(await g.checkSpeech('zh'), isTrue,
          reason: 'a channel exists even with a dead engine');
      expect(g.ttsAvailable, isFalse,
          reason: 'the failure is a recorded fact, not a silent hope');
      expect(g.speechReady, isTrue);
      await tester.runAsync(() => g.announce(VoiceCue.noFace, '没找到脸'));
      expect(g.lastSpokenText, isNull,
          reason: 'TTS was not handed anything it cannot say');
      expect(g.cueAudio.lastPlayed, VoiceCue.noFace,
          reason: 'the bundled clip spoke instead');
    });

    testWidgets('vibration mode never probes and never speaks',
        (tester) async {
      final g = VoiceGuide();
      g.mode = PromptMode.vibration;
      var probed = false;
      g.probeOverride = (_) async {
        probed = true;
        return true;
      };
      expect(await g.checkSpeech('zh'), isFalse);
      expect(probed, isFalse);
      await tester.runAsync(() => g.announce(VoiceCue.aligned, 'Face in frame'));
      expect(g.lastSpokenText, isNull);
      expect(g.cueAudio.lastPlayed, isNull);
    });
    testWidgets('dispose ends an in-flight announcement: no dangling '
        'gap timer', (tester) async {
      // Regression (build29 item 4's timer-fed voice logic made
      // late cues routine): an announcement's 160 ms inter-impact
      // gap used to be a naked Future.delayed that outlived the
      // record page - the build24 e2e caught it as a pending
      // timer after the widget tree was disposed.
      final g = VoiceGuide();
      g.mode = PromptMode.vibration;
      // Real-async zone: the haptic channel only answers there,
      // and the gap timer under test is a real one.
      await tester.runAsync(() async {
        var done = false;
        final f =
            g.announce(VoiceCue.noFace, 'x').then((_) => done = true);
        await Future.delayed(const Duration(milliseconds: 50));
        await g.dispose();
        await f.timeout(const Duration(seconds: 2));
        expect(done, isTrue,
            reason: 'dispose completes the announcement, timer and all');
      });
    });

    testWidgets('off mode: announce is a complete no-op', (tester) async {
      final g = VoiceGuide();
      g.mode = PromptMode.off;
      g.probeOverride = (_) async => true;
      await g.checkSpeech('zh');
      await tester.runAsync(() => g.announce(VoiceCue.noFace, '没找到脸'));
      expect(g.lastSpokenText, isNull);
    });
  });
}
