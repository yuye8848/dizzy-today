// Build29 item 5: distance + framing guidance on the record
// page. The estimate is a pinhole model over the detected face
// box - real focal data when the camera reports it, a nominal
// FOV otherwise - and every surface labels it approximate.
// These tests pin the conversion arithmetic, the tier
// boundaries (and that the centimetre and fraction bands agree
// under the nominal model, so the fallback cannot flip a tier
// the real focal would not), and the tier channel's
// announcement discipline in the voice guide.
import 'package:dizzy_today/qc_logic.dart';
import 'package:dizzy_today/voice_guide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('distance conversion', () {
    test('focal length in pixels from physical data', () {
      expect(
          focalPxFromPhysical(
              focalMm: 4.0, sensorWidthMm: 5.0, frameWidthPx: 1280),
          closeTo(1024, 1e-9));
    });

    test('nominal focal at 60 degrees FOV', () {
      // 1280 / (2 * tan(30 deg)) = 1108.5
      expect(nominalFocalPx(1280), closeTo(1108.5, 0.1));
    });

    test('pinhole estimate with a real focal', () {
      // 1024 px focal, face 256 px wide, 14 cm face -> 56 cm.
      expect(
          estimateDistanceCm(
              faceWidthPx: 256, frameWidthPx: 1280, focalPx: 1024),
          closeTo(56, 1e-9));
    });

    test('nominal fallback estimate', () {
      // Face a quarter of a 1280 frame: 1108.5 * 14 / 320 = 48.5.
      expect(estimateDistanceCm(faceWidthPx: 320, frameWidthPx: 1280),
          closeTo(48.5, 0.1));
    });

    test('unsupportable inputs estimate nothing', () {
      expect(estimateDistanceCm(faceWidthPx: 0, frameWidthPx: 1280), isNull);
      expect(estimateDistanceCm(faceWidthPx: 100, frameWidthPx: 0), isNull);
    });
  });

  group('framingTierFor boundaries', () {
    FramingTier byDist(double cm) => framingTierFor(
        faceWidthFraction: 0.3, edgeTouch: false, distanceCm: cm);
    FramingTier byFrac(double f) =>
        framingTierFor(faceWidthFraction: f, edgeTouch: false);

    test('centimetre bands: 55 / 24 are the good band edges', () {
      expect(byDist(55), FramingTier.good);
      expect(byDist(55.1), FramingTier.tooFar);
      expect(byDist(24), FramingTier.good);
      expect(byDist(23.9), FramingTier.tooClose);
      expect(byDist(35), FramingTier.good);
    });

    test('fraction bands mirror the centimetre bands', () {
      expect(byFrac(0.220), FramingTier.good);
      expect(byFrac(0.219), FramingTier.tooFar);
      expect(byFrac(0.505), FramingTier.good);
      expect(byFrac(0.506), FramingTier.tooClose);
    });

    test('edge evidence wins over any distance', () {
      expect(
          framingTierFor(
              faceWidthFraction: 0.3, edgeTouch: true, distanceCm: 35),
          FramingTier.tooClose);
      expect(framingTierFor(faceWidthFraction: 0.3, edgeTouch: true),
          FramingTier.tooClose);
    });

    test('calibration: nominal distance and fraction bands agree', () {
      // For face fractions across the working range, the tier
      // from the nominal-model distance equals the tier from the
      // fraction bands - the fallback path cannot disagree with
      // itself. (Points sit away from the shared boundaries.)
      for (final frac in [0.10, 0.15, 0.19, 0.26, 0.35, 0.45, 0.55, 0.70]) {
        final dist =
            estimateDistanceCm(faceWidthPx: frac * 1280, frameWidthPx: 1280)!;
        expect(
            framingTierFor(
                faceWidthFraction: frac, edgeTouch: false, distanceCm: dist),
            byFrac(frac),
            reason: 'fraction $frac (nominal ${dist.toStringAsFixed(1)} cm)');
      }
    });
  });

  group('VoiceGuideLogic.onTier', () {
    test('a stable tooFar announces "closer" once, then throttles', () {
      final l = VoiceGuideLogic();
      expect(l.onTier(FramingTier.tooFar, FaceGrade.ok, 0), isNull,
          reason: 'first sighting starts the stability clock');
      expect(l.onTier(FramingTier.tooFar, FaceGrade.ok, 699), isNull);
      expect(l.onTier(FramingTier.tooFar, FaceGrade.ok, 700),
          VoiceCue.tooFar);
      expect(l.onTier(FramingTier.tooFar, FaceGrade.ok, 2000), isNull,
          reason: 'repeat window');
      expect(l.onTier(FramingTier.tooFar, FaceGrade.ok, 10701),
          VoiceCue.tooFar,
          reason: 'after the repeat window it may speak again');
    });

    test('tier tooClose defers to the grade channel when the grade '
        'is also tooClose', () {
      final l = VoiceGuideLogic();
      expect(l.onTier(FramingTier.tooClose, FaceGrade.tooClose, 0), isNull);
      expect(l.onTier(FramingTier.tooClose, FaceGrade.tooClose, 1000),
          isNull,
          reason: 'the cropped-face cue belongs to onGrade');
    });

    test('distance-only tooClose (grade ok) announces move-back', () {
      final l = VoiceGuideLogic();
      expect(l.onTier(FramingTier.tooClose, FaceGrade.ok, 0), isNull);
      expect(l.onTier(FramingTier.tooClose, FaceGrade.ok, 800),
          VoiceCue.tooClose);
    });

    test('good after an announced bad tier confirms alignment once', () {
      final l = VoiceGuideLogic();
      l.onTier(FramingTier.tooFar, FaceGrade.ok, 0);
      expect(l.onTier(FramingTier.tooFar, FaceGrade.ok, 700),
          VoiceCue.tooFar);
      expect(l.onTier(FramingTier.good, FaceGrade.ok, 2000), isNull,
          reason: 'tier change restarts the stability clock');
      expect(l.onTier(FramingTier.good, FaceGrade.ok, 2700),
          VoiceCue.aligned);
      expect(l.onTier(FramingTier.good, FaceGrade.ok, 5000), isNull,
          reason: 'no second confirmation without a new bad tier');
    });

    test('good with nothing announced stays silent', () {
      final l = VoiceGuideLogic();
      l.onTier(FramingTier.good, FaceGrade.ok, 0);
      expect(l.onTier(FramingTier.good, FaceGrade.ok, 5000), isNull);
    });

    test('reset clears the tier state', () {
      final l = VoiceGuideLogic();
      l.onTier(FramingTier.tooFar, FaceGrade.ok, 0);
      l.onTier(FramingTier.tooFar, FaceGrade.ok, 700);
      l.reset();
      expect(l.onTier(FramingTier.good, FaceGrade.ok, 5000), isNull,
          reason: 'the announced-bad memory is gone after reset');
    });
  });
}
