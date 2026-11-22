// Build22 (2026-11-22): the extraction-implementation contract.
//
// The native extractor now serves a pass primarily through a
// sequential MediaCodec decoder and reports per chunk which
// implementation served it ('mediacodec_seq' / 'retriever_fallback'
// / 'retriever'). These tests pin the Dart-visible layer of that
// contract: how a chunk response is parsed, how per-chunk labels
// fold into the pass label that lands in the sidecar, and how the
// label round-trips through the sidecar's extract block. The
// Android codec's speed itself is NOT testable here - its verdict
// is the on-device re-analysis of the 13:04 baseline.
import 'package:dizzy_today/frame_sampling.dart';
import 'package:dizzy_today/iris_capture.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseExtractFramesResponse (build22)', () {
    test('map form: frames and impl are both read', () {
      final r = parseExtractFramesResponse({
        'frames': [
          {'file': '/c/f_0.jpg', 'tMs': 0, 'width': 720, 'height': 1280},
          {'file': '/c/f_1.jpg', 'tMs': 50, 'width': 720, 'height': 1280},
        ],
        'impl': 'mediacodec_seq',
      });
      expect(r.frames.length, 2);
      expect(r.frames[0].file, '/c/f_0.jpg');
      expect(r.frames[1].tMs, 50);
      expect(r.impl, 'mediacodec_seq');
    });

    test('legacy bare-list form still parses, impl unclaimed', () {
      final r = parseExtractFramesResponse([
        {'file': '/c/f_0.jpg', 'tMs': 0},
      ]);
      expect(r.frames.length, 1);
      expect(r.impl, isNull);
    });

    test('malformed entries are skipped, not fatal', () {
      final r = parseExtractFramesResponse({
        'frames': [
          {'file': '/c/f_0.jpg', 'tMs': 0},
          {'tMs': 50}, // no file
          {'file': '/c/f_2.jpg'}, // no tMs
          'junk',
          {'file': '/c/f_3.jpg', 'tMs': 150.0},
        ],
        'impl': 'retriever',
      });
      expect(r.frames.map((f) => f.tMs), [0, 150]);
      expect(r.impl, 'retriever');
    });

    test('null and empty responses give no frames and no impl', () {
      expect(parseExtractFramesResponse(null).frames, isEmpty);
      expect(parseExtractFramesResponse(null).impl, isNull);
      expect(parseExtractFramesResponse(const []).frames, isEmpty);
      expect(parseExtractFramesResponse({'frames': []}).impl, isNull);
    });
  });

  group('combineExtractImpl (build22)', () {
    test('first report wins the empty pass label', () {
      expect(combineExtractImpl(null, 'mediacodec_seq'), 'mediacodec_seq');
      expect(combineExtractImpl(null, 'retriever'), 'retriever');
      expect(combineExtractImpl('mediacodec_seq', null), 'mediacodec_seq');
      expect(combineExtractImpl(null, null), isNull);
    });

    test('a steady implementation stays itself', () {
      expect(combineExtractImpl('mediacodec_seq', 'mediacodec_seq'),
          'mediacodec_seq');
      expect(combineExtractImpl('retriever', 'retriever'), 'retriever');
    });

    test('a reported fallback is sticky in both directions', () {
      expect(combineExtractImpl('mediacodec_seq', 'retriever_fallback'),
          'retriever_fallback');
      // Even if a later chunk were to claim the codec again, the
      // pass DID fall back and the sidecar must keep saying so.
      expect(combineExtractImpl('retriever_fallback', 'mediacodec_seq'),
          'retriever_fallback');
      expect(combineExtractImpl('retriever', 'retriever_fallback'),
          'retriever_fallback');
    });
  });

  group('extract_impl sidecar round-trip (build22)', () {
    test('OfflineIrisResult carries the label, defaulting to null', () {
      const bare = OfflineIrisResult(
          frames: [], extractedCount: 0, durationMs: 0, sampleFps: 0);
      expect(bare.extractImpl, isNull);
      const labelled = OfflineIrisResult(
          frames: [],
          extractedCount: 3,
          durationMs: 1000,
          sampleFps: 3,
          extractImpl: 'retriever_fallback');
      expect(labelled.extractImpl, 'retriever_fallback');
    });

    test('parseWaveExtract reads extract_impl back', () {
      final info = parseWaveExtract({
        'extract': {
          'ok': true,
          'extracted_count': 643,
          'frames_used': 640,
          'extract_impl': 'mediacodec_seq',
        },
      });
      expect(info, isNotNull);
      expect(info!.extractImpl, 'mediacodec_seq');
    });

    test('pre-build22 sidecars read back with a null label', () {
      final info = parseWaveExtract({
        'extract': {'ok': true, 'extracted_count': 10, 'frames_used': 9},
      });
      expect(info, isNotNull);
      expect(info!.extractImpl, isNull);
    });
  });
}
