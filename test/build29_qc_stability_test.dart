// Build29 item 4: the record page's face verdict must stop
// flickering. Device evidence 2026-11-23 (build28): face plainly
// in frame, the chip intermittently flashed "no face", and the
// voice/haptic guidance never fired - slow on-device inference
// let completed checks age past the freshness window, so the
// raw grade blipped to noFace for a few hundred ms at a time:
// long enough to flash, too short to ever announce.
//
// The fix pinned here is the asymmetric hysteresis of
// StableFaceVerdict (entering noFace needs confirmation,
// leaving a bad state is instant, a lone expiry blip does
// nothing) plus the QcDiagnostics bookkeeping that lands in
// the recording's sidecar.
import 'package:dizzy_today/qc_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StableFaceVerdict', () {
    test('starts at the honest noFace', () {
      expect(StableFaceVerdict().display, FaceGrade.noFace);
    });

    test('a face completion applies immediately', () {
      final v = StableFaceVerdict();
      expect(v.onCompleted(FaceGrade.ok, 0), FaceGrade.ok);
      expect(v.onCompleted(FaceGrade.tooClose, 500), FaceGrade.tooClose);
    });

    test('ONE noFace completion cannot break a good state; two can', () {
      final v = StableFaceVerdict();
      v.onCompleted(FaceGrade.ok, 0);
      expect(v.onCompleted(FaceGrade.noFace, 600), FaceGrade.ok,
          reason: 'a single bad result is a blip, not a verdict');
      expect(v.onCompleted(FaceGrade.noFace, 1200), FaceGrade.noFace,
          reason: 'two consecutive noFace completions confirm');
    });

    test('a face completion resets the noFace streak', () {
      final v = StableFaceVerdict();
      v.onCompleted(FaceGrade.ok, 0);
      v.onCompleted(FaceGrade.noFace, 600);
      v.onCompleted(FaceGrade.ok, 900);
      expect(v.onCompleted(FaceGrade.noFace, 1500), FaceGrade.ok,
          reason: 'the streak restarted with the recovery');
    });

    test('recovery from a confirmed noFace is instant', () {
      final v = StableFaceVerdict();
      v.onCompleted(FaceGrade.ok, 0);
      v.onCompleted(FaceGrade.noFace, 500);
      v.onCompleted(FaceGrade.noFace, 1000);
      expect(v.display, FaceGrade.noFace);
      expect(v.onCompleted(FaceGrade.eyesNotVisible, 1100),
          FaceGrade.eyesNotVisible);
    });

    test('the expiry path: raw noFace must PERSIST for confirmMs', () {
      final v = StableFaceVerdict();
      v.onCompleted(FaceGrade.ok, 0);
      // Checks stop completing; the tracker starts reading
      // noFace at t=1000. The display holds...
      expect(v.onRawTick(FaceGrade.noFace, 1000), FaceGrade.ok);
      expect(v.onRawTick(FaceGrade.noFace, 2000), FaceGrade.ok);
      expect(v.onRawTick(FaceGrade.noFace, 2499), FaceGrade.ok);
      // ...until the raw noFace has stood for the full window.
      expect(v.onRawTick(FaceGrade.noFace, 2500), FaceGrade.noFace);
    });

    test('the device case: slow completions with expiry blips between '
        'them never flash the display', () {
      final v = StableFaceVerdict();
      // Face check completes at t=0 (face). Inference is slow:
      // the next completion lands at t=1900. In between, the
      // tracker's freshness expires (1500 ms) and reads noFace
      // at the 500 ms ticks - the build28 flash.
      v.onCompleted(FaceGrade.ok, 0);
      expect(v.onRawTick(FaceGrade.noFace, 1500), FaceGrade.ok);
      expect(v.onRawTick(FaceGrade.noFace, 1800), FaceGrade.ok);
      // The slow completion arrives, still a face: no flash ever
      // reached the display, and the pending clock is gone.
      expect(v.onCompleted(FaceGrade.ok, 1900), FaceGrade.ok);
      expect(v.onRawTick(FaceGrade.noFace, 3400), FaceGrade.ok,
          reason: 'a new pending window starts from this blip');
      expect(v.onRawTick(FaceGrade.noFace, 4901), FaceGrade.noFace,
          reason: 'but a genuinely sustained absence still lands');
    });

    test('a bad-but-present grade is protected the same way', () {
      final v = StableFaceVerdict();
      v.onCompleted(FaceGrade.tooClose, 0);
      expect(v.onCompleted(FaceGrade.noFace, 500), FaceGrade.tooClose);
      expect(v.onCompleted(FaceGrade.ok, 800), FaceGrade.ok);
    });

    test('reset returns to the honest initial state', () {
      final v = StableFaceVerdict();
      v.onCompleted(FaceGrade.ok, 0);
      v.reset();
      expect(v.display, FaceGrade.noFace);
      expect(v.onCompleted(FaceGrade.noFace, 100), FaceGrade.noFace);
    });
  });

  group('QcDiagnostics', () {
    test('latency distribution: count, mean, max, buckets', () {
      final d = QcDiagnostics()..reset(0);
      for (final v in [100, 300, 700, 1500, 2500]) {
        d.onCheckCompleted(v);
      }
      final j = d.toJson(10000);
      expect(j['checks'], 5);
      expect(j['latency_mean_ms'], 1020);
      expect(j['latency_max_ms'], 2500);
      expect(j['latency_buckets'], {
        'lt250': 1,
        '250_500': 1,
        '500_1000': 1,
        '1000_2000': 1,
        'gte2000': 1,
      });
    });

    test('no checks: null latency fields, never a fabricated zero', () {
      final j = (QcDiagnostics()..reset(0)).toJson(1000);
      expect(j['checks'], 0);
      expect(j['latency_mean_ms'], isNull);
      expect(j['latency_max_ms'], isNull);
    });

    test('dwell and transitions account the displayed grade only', () {
      final d = QcDiagnostics()..reset(0);
      d.onDisplayGrade(FaceGrade.ok, 0);
      d.onDisplayGrade(FaceGrade.ok, 500); // no change, no count
      d.onDisplayGrade(FaceGrade.noFace, 1000);
      d.onDisplayGrade(FaceGrade.ok, 1600);
      final j = d.toJson(3000);
      expect(j['grade_transitions'], 2);
      expect(j['grade_dwell_ms'], {'ok': 2400, 'noFace': 600});
    });

    test('tts / prompt fields ride along only when provided', () {
      final d = QcDiagnostics()..reset(0);
      final bare = d.toJson(0);
      expect(bare.containsKey('tts_available'), isFalse);
      expect(bare.containsKey('prompt_mode'), isFalse);
      final full = d.toJson(0, ttsAvailable: false, promptMode: 'en');
      expect(full['tts_available'], isFalse);
      expect(full['prompt_mode'], 'en');
    });
  });
}
