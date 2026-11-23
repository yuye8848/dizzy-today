// Build26 workflow A: QC face-verdict truthfulness.
//
// Device evidence 2026-11-23: all-green QC chips over a
// ceiling-only preview, 18 s into a recording, and (the mirror
// complaint) faces in frame that were never recognised. The
// pre-build26 publish path could freeze the grade at its initial
// FaceGrade.ok three different ways; these tests pin the two
// pure mechanisms that replace it:
//   * FaceVerdictTracker - a grade stands only while its check
//     is fresh (<= staleMs); before the first completion and
//     after expiry the verdict is noFace.
//   * LatestCallGate - a completion publishes only for the most
//     recently STARTED check, so slow-but-real detections are no
//     longer discarded for the crime of finishing after the next
//     sample began.
import 'package:dizzy_today/qc_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FaceVerdictTracker', () {
    test('never completed: verdict is noFace at any time', () {
      final t = FaceVerdictTracker();
      expect(t.hasCompleted, isFalse);
      expect(t.gradeAt(0), FaceGrade.noFace);
      expect(t.gradeAt(60000), FaceGrade.noFace);
    });

    test('fresh grade stands, then expires to noFace', () {
      final t = FaceVerdictTracker(); // staleMs 1500
      t.onCompleted(FaceGrade.ok, 1000);
      expect(t.gradeAt(1000), FaceGrade.ok);
      expect(t.gradeAt(1000 + 1500), FaceGrade.ok);
      expect(t.gradeAt(1000 + 1501), FaceGrade.noFace);
    });

    test('face -> no-face sequence flips on the no-face completion',
        () {
      final t = FaceVerdictTracker();
      t.onCompleted(FaceGrade.ok, 0);
      t.onCompleted(FaceGrade.ok, 500);
      expect(t.gradeAt(900), FaceGrade.ok);
      t.onCompleted(FaceGrade.noFace, 1000);
      expect(t.gradeAt(1000), FaceGrade.noFace);
      expect(t.gradeAt(1400), FaceGrade.noFace);
    });

    test('completions stop after ok: expiry flips the verdict', () {
      // The hung-detector case: the last thing the page ever
      // learns is "ok" at t=1000; the chip must not still be
      // claiming it at t=10000.
      final t = FaceVerdictTracker();
      t.onCompleted(FaceGrade.ok, 1000);
      expect(t.gradeAt(10000), FaceGrade.noFace);
    });

    test('no-face sequence never reports ok', () {
      final t = FaceVerdictTracker();
      for (var ms = 0; ms <= 5000; ms += 500) {
        t.onCompleted(FaceGrade.noFace, ms);
        expect(t.gradeAt(ms), FaceGrade.noFace);
        expect(t.gradeAt(ms + 250), FaceGrade.noFace);
      }
    });

    test('graded bad states are preserved while fresh', () {
      final t = FaceVerdictTracker();
      t.onCompleted(FaceGrade.tooClose, 2000);
      expect(t.gradeAt(2100), FaceGrade.tooClose);
      t.onCompleted(FaceGrade.eyesNotVisible, 2600);
      expect(t.gradeAt(2700), FaceGrade.eyesNotVisible);
      expect(t.gradeAt(2600 + 1501), FaceGrade.noFace);
    });
  });

  group('LatestCallGate', () {
    test('single call publishes once', () {
      final g = LatestCallGate();
      final s = g.begin();
      expect(g.accept(s), isTrue);
      expect(g.accept(s), isFalse); // never twice
    });

    test('slow latest call still publishes (the missed-face fix)',
        () {
      // Latency above the sampler period: check 1 is still the
      // most recently STARTED check when it completes (the busy
      // guard started no other), so its result must land - the
      // pre-build26 rule discarded exactly this completion.
      final g = LatestCallGate();
      final s1 = g.begin();
      expect(g.accept(s1), isTrue);
    });

    test('older completion after a newer start is rejected', () {
      final g = LatestCallGate();
      final s1 = g.begin();
      final s2 = g.begin(); // wedge escape started a replacement
      expect(g.accept(s1), isFalse); // wedged call returns late
      expect(g.accept(s2), isTrue);
    });
  });
}
