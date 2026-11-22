// Build23: record-page QC verdict logic (lib/qc_logic.dart).
// Constructed frame statistics only - the camera's real behaviour
// is adjudicated on the device, but the DECISIONS the page makes
// from a frame's numbers are pinned here:
//  * a near-black frame must fail the light check;
//  * a mostly-crushed frame must fail even when a bright background
//    lifts its whole-frame mean over the old line;
//  * an over-close face cropped by the frame grades tooClose (the
//    "move the phone away" guidance), not "eyes not found";
//  * the dark state cannot oscillate at the sampler rate;
//  * the exposure stabiliser locks only on convergence and unlocks
//    only on a sustained scene change.
import 'package:flutter_test/flutter_test.dart';
import 'package:dizzy_today/qc_logic.dart';

/// A synthetic Y plane: [fill] everywhere except an optional bright
/// patch of [patchValue] covering the top-left [patchFraction] of
/// the sampled rows.
List<int> plane(int w, int h, int fill, {int? patchValue, double patchFraction = 0}) {
  final bytes = List<int>.filled(w * h, fill);
  if (patchValue != null) {
    final rows = (h * patchFraction).round();
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < w; c++) {
        bytes[r * w + c] = patchValue;
      }
    }
  }
  return bytes;
}

void main() {
  group('luma stats + dark verdict', () {
    test('near-black frame: mean at floor, black fraction 1, dark', () {
      final s = lumaStatsFromYPlane(plane(64, 64, 5), 64, 64, 64);
      expect(s.mean, closeTo(5, 0.001));
      expect(s.blackFraction, 1.0);
      expect(isDarkFrame(s.mean, s.blackFraction), isTrue);
    });

    test('normal lit frame passes', () {
      final s = lumaStatsFromYPlane(plane(64, 64, 140), 64, 64, 64);
      expect(s.mean, closeTo(140, 0.001));
      expect(s.blackFraction, 0.0);
      expect(isDarkFrame(s.mean, s.blackFraction), isFalse);
    });

    test('mostly crushed frame fails even with mean lifted by a bright patch', () {
      // 80% crushed black, 20% blown-out background: the old
      // whole-frame-mean-only check passed this (mean ~55 > 40)
      // while the face sat in the black region.
      final s = lumaStatsFromYPlane(
          plane(64, 64, 4, patchValue: 255, patchFraction: 0.2), 64, 64, 64);
      expect(s.mean, greaterThan(kDarkMeanThreshold));
      expect(s.blackFraction, greaterThan(kDarkBlackFraction));
      expect(isDarkFrame(s.mean, s.blackFraction), isTrue);
    });

    test('dim but visible frame (mean 30, nothing crushed) is dark by the mean line', () {
      final s = lumaStatsFromYPlane(plane(64, 64, 30), 64, 64, 64);
      expect(s.blackFraction, 0.0);
      expect(isDarkFrame(s.mean, s.blackFraction), isTrue);
    });
  });

  group('dark hysteresis (fill light cannot oscillate)', () {
    test('turns dark on the first dark frame', () {
      final hyst = DarkHysteresis();
      expect(
          hyst.update(frameDark: true, mean: 5, blackFraction: 1.0),
          isTrue);
    });

    test('one bright frame does not clear it; two consecutive do', () {
      final hyst = DarkHysteresis();
      hyst.update(frameDark: true, mean: 5, blackFraction: 1.0);
      expect(
          hyst.update(frameDark: false, mean: 200, blackFraction: 0.0),
          isTrue);
      expect(
          hyst.update(frameDark: false, mean: 200, blackFraction: 0.0),
          isFalse);
    });

    test('an in-between frame resets the bright streak (no flicker-off)', () {
      final hyst = DarkHysteresis();
      hyst.update(frameDark: true, mean: 5, blackFraction: 1.0);
      hyst.update(frameDark: false, mean: 200, blackFraction: 0.0);
      // mean 50 / bf 0.1 is neither dark nor clearly bright.
      expect(
          hyst.update(frameDark: false, mean: 50, blackFraction: 0.1),
          isTrue);
      expect(
          hyst.update(frameDark: false, mean: 200, blackFraction: 0.0),
          isTrue);
    });

    test('alternating dark/bright samples hold dark (the build22 flicker pattern)', () {
      final hyst = DarkHysteresis();
      for (int i = 0; i < 6; i++) {
        hyst.update(frameDark: true, mean: 8, blackFraction: 0.9);
        expect(
            hyst.update(frameDark: false, mean: 180, blackFraction: 0.0),
            isTrue,
            reason: 'cycle $i must not clear dark on a single bright sample');
      }
    });
  });

  group('face grading', () {
    const w = 640.0, h = 480.0;

    test('no face detected -> noFace', () {
      expect(gradeFace(facePresent: false), FaceGrade.noFace);
    });

    test('over-close face spanning the frame height -> tooClose (device case)', () {
      // The 2026-11-22 screenshots: face fills the frame, forehead
      // and chin cropped - ML Kit's box is clipped to the frame.
      final g = gradeFace(
        facePresent: true,
        left: 40, top: 0, right: 600, bottom: 480,
        frameWidth: w, frameHeight: h,
        leftEyeOpen: 0.9, rightEyeOpen: 0.9,
      );
      expect(g, FaceGrade.tooClose);
    });

    test('face touching both left and right edges -> tooClose', () {
      final g = gradeFace(
        facePresent: true,
        left: 0, top: 90, right: 640, bottom: 390,
        frameWidth: w, frameHeight: h,
      );
      expect(g, FaceGrade.tooClose);
    });

    test('tooClose takes precedence over closed eyes', () {
      final g = gradeFace(
        facePresent: true,
        left: 40, top: 0, right: 600, bottom: 480,
        frameWidth: w, frameHeight: h,
        leftEyeOpen: 0.05, rightEyeOpen: 0.05,
      );
      expect(g, FaceGrade.tooClose);
    });

    test('centred face with open eyes -> ok', () {
      final g = gradeFace(
        facePresent: true,
        left: 160, top: 70, right: 480, bottom: 410,
        frameWidth: w, frameHeight: h,
        leftEyeOpen: 0.95, rightEyeOpen: 0.92,
      );
      expect(g, FaceGrade.ok);
    });

    test('centred face with both eyes closed -> eyesNotVisible', () {
      final g = gradeFace(
        facePresent: true,
        left: 160, top: 70, right: 480, bottom: 410,
        frameWidth: w, frameHeight: h,
        leftEyeOpen: 0.1, rightEyeOpen: 0.2,
      );
      expect(g, FaceGrade.eyesNotVisible);
    });

    test('one eye open is enough to pass', () {
      final g = gradeFace(
        facePresent: true,
        left: 160, top: 70, right: 480, bottom: 410,
        frameWidth: w, frameHeight: h,
        leftEyeOpen: 0.1, rightEyeOpen: 0.9,
      );
      expect(g, FaceGrade.ok);
    });

    test('no eye probabilities reported -> in-frame face passes unjudged', () {
      final g = gradeFace(
        facePresent: true,
        left: 160, top: 70, right: 480, bottom: 410,
        frameWidth: w, frameHeight: h,
      );
      expect(g, FaceGrade.ok);
    });

    test('face near one edge only (off-centre, normal distance) -> ok', () {
      final g = gradeFace(
        facePresent: true,
        left: 0, top: 100, right: 260, bottom: 380,
        frameWidth: w, frameHeight: h,
        leftEyeOpen: 0.9, rightEyeOpen: 0.9,
      );
      expect(g, FaceGrade.ok);
    });
  });

  group('exposure stabiliser', () {
    test('locks after a stable run of samples', () {
      final st = ExposureStabilizer();
      expect(st.onSample(100), ExposureAction.none);
      expect(st.onSample(102), ExposureAction.none);
      expect(st.onSample(99), ExposureAction.none);
      expect(st.onSample(101), ExposureAction.lock);
      expect(st.locked, isTrue);
      expect(st.lockedMean, closeTo(100.5, 0.001));
    });

    test('oscillating means never lock (the flicker pattern)', () {
      final st = ExposureStabilizer();
      for (int i = 0; i < 12; i++) {
        expect(st.onSample(i.isEven ? 30 : 160), ExposureAction.none);
      }
      expect(st.locked, isFalse);
    });

    test('a single dip does not unlock; a sustained shift does', () {
      final st = ExposureStabilizer();
      for (final v in [100.0, 102.0, 99.0, 101.0]) {
        st.onSample(v);
      }
      expect(st.locked, isTrue);
      expect(st.onSample(30), ExposureAction.none);
      expect(st.onSample(100), ExposureAction.none); // streak reset
      expect(st.onSample(30), ExposureAction.none);
      expect(st.onSample(28), ExposureAction.none);
      expect(st.onSample(31), ExposureAction.unlock);
      expect(st.locked, isFalse);
    });

    test('after unlock it can re-converge and lock at the new level', () {
      final st = ExposureStabilizer();
      for (final v in [100.0, 102.0, 99.0, 101.0]) {
        st.onSample(v);
      }
      for (final v in [30.0, 30.0, 30.0]) {
        st.onSample(v);
      }
      expect(st.locked, isFalse);
      expect(st.onSample(30), ExposureAction.none);
      expect(st.onSample(31), ExposureAction.none);
      expect(st.onSample(29), ExposureAction.none);
      expect(st.onSample(30), ExposureAction.lock);
      expect(st.lockedMean, closeTo(30, 0.001));
    });

    test('pitch-black stability does not lock (no signal to hold)', () {
      final st = ExposureStabilizer();
      for (int i = 0; i < 6; i++) {
        expect(st.onSample(0), ExposureAction.none);
      }
      expect(st.locked, isFalse);
    });
  });
}
