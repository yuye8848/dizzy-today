// Build26 workflow C: voice-guide announcement discipline.
//
// The logic's contract: speak a bad grade only once it has been
// CONTINUOUSLY present for stableMs; never repeat a cue inside
// its window; keep a global min gap between cues; the aligned
// confirmation fires only on recovery from an announced bad
// state. Platform speech itself (flutter_tts against a device
// engine) cannot run in unit tests - what is pinned here is
// every decision about WHETHER to speak.
import 'package:dizzy_today/qc_logic.dart';
import 'package:dizzy_today/voice_guide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VoiceGuideLogic', () {
    test('a transient bad grade is never spoken', () {
      final l = VoiceGuideLogic();
      expect(l.onGrade(FaceGrade.noFace, 0), isNull); // first seen
      expect(l.onGrade(FaceGrade.ok, 300), isNull); // gone in 300 ms
      expect(l.onGrade(FaceGrade.ok, 2000), isNull);
    });

    test('a stable bad grade is spoken once, then throttled', () {
      final l = VoiceGuideLogic();
      expect(l.onGrade(FaceGrade.noFace, 0), isNull);
      expect(l.onGrade(FaceGrade.noFace, 699), isNull);
      expect(l.onGrade(FaceGrade.noFace, 700), VoiceCue.noFace);
      // Still bad: not re-spoken inside the 10 s repeat window.
      expect(l.onGrade(FaceGrade.noFace, 3000), isNull);
      expect(l.onGrade(FaceGrade.noFace, 10699), isNull);
      expect(l.onGrade(FaceGrade.noFace, 10700), VoiceCue.noFace);
    });

    test('a different bad grade speaks after its own stability', () {
      final l = VoiceGuideLogic();
      l.onGrade(FaceGrade.noFace, 0);
      expect(l.onGrade(FaceGrade.noFace, 700), VoiceCue.noFace);
      expect(l.onGrade(FaceGrade.tooClose, 900), isNull);
      // Stable at 1600 but the global min gap (1200 ms from the
      // 700 cue) also has to pass.
      expect(l.onGrade(FaceGrade.tooClose, 1600), isNull);
      expect(l.onGrade(FaceGrade.tooClose, 1900), VoiceCue.tooClose);
    });

    test('recovery speaks aligned once; page-open ok stays silent',
        () {
      final l = VoiceGuideLogic();
      // Framing from scratch: ok the whole time - no chirp.
      expect(l.onGrade(FaceGrade.ok, 0), isNull);
      expect(l.onGrade(FaceGrade.ok, 5000), isNull);
      // Bad, announced, then fixed.
      expect(l.onGrade(FaceGrade.tooClose, 6000), isNull);
      expect(l.onGrade(FaceGrade.tooClose, 6700), VoiceCue.tooClose);
      expect(l.onGrade(FaceGrade.ok, 7000), isNull);
      expect(l.onGrade(FaceGrade.ok, 7900), VoiceCue.aligned);
      // Staying ok does not re-confirm.
      expect(l.onGrade(FaceGrade.ok, 9000), isNull);
    });

    test('record cues are immediate but de-duped by the min gap',
        () {
      final l = VoiceGuideLogic();
      expect(l.onRecordStart(1000), VoiceCue.recStarted);
      expect(l.onRecordStop(1500), isNull); // inside min gap
      expect(l.onRecordStop(2200), VoiceCue.recStopped);
      expect(l.onRecordStop(3000), isNull); // repeat window
    });

    test('reset clears announcement memory', () {
      final l = VoiceGuideLogic();
      l.onGrade(FaceGrade.noFace, 0);
      expect(l.onGrade(FaceGrade.noFace, 700), VoiceCue.noFace);
      l.reset();
      expect(l.onGrade(FaceGrade.noFace, 800), isNull);
      expect(l.onGrade(FaceGrade.noFace, 1500), VoiceCue.noFace);
    });
  });

  group('ttsLanguageForCode', () {
    test('all 11 app locales map to engine tags', () {
      expect(ttsLanguageForCode('en'), 'en-US');
      expect(ttsLanguageForCode('zh'), 'zh-CN');
      expect(ttsLanguageForCode('zh_Hant'), 'zh-TW');
      expect(ttsLanguageForCode('es'), 'es-ES');
      expect(ttsLanguageForCode('pt'), 'pt-PT');
      expect(ttsLanguageForCode('ja'), 'ja-JP');
      expect(ttsLanguageForCode('fr'), 'fr-FR');
      expect(ttsLanguageForCode('de'), 'de-DE');
      expect(ttsLanguageForCode('it'), 'it-IT');
      expect(ttsLanguageForCode('ko'), 'ko-KR');
      expect(ttsLanguageForCode('ru'), 'ru-RU');
    });
  });

  group('hapticPatternFor', () {
    test('every cue has a non-empty, distinct-length pattern', () {
      final lens = {
        for (final c in VoiceCue.values) c: hapticPatternFor(c).length
      };
      expect(lens[VoiceCue.tooClose], 3);
      expect(lens[VoiceCue.noFace], 2);
      expect(lens[VoiceCue.recStopped], 2);
      expect(lens[VoiceCue.eyesNotVisible], 1);
      expect(lens[VoiceCue.aligned], 1);
      expect(lens[VoiceCue.recStarted], 1);
    });
  });
}
