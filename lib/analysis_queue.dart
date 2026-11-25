// Background analysis queue (build35, item A).
//
// Through build34, _RecordPageState._stopCapture ran the whole
// route-A offline analysis INLINE: the user who had just stopped
// a recording waited on the record page - spinner, elapsed
// counter - for the full pass (up to ~2 minutes on device)
// before any completion page appeared. The record itself already
// landed at stop time with analysis_state 'pending' (build17);
// only the flow held the user hostage.
//
// Build35 splits the two: the stop path lands the take and
// enqueues the analysis HERE; the completion pages open at once
// in a "saved - analysing" state and flip in place when the job
// completes (they listen to [AnalysisCoordinator.completions],
// as do the archive and the detail pages). The queue is SERIAL:
// one analysis at a time, in stop order - a second stop while a
// pass is running queues behind it (its record simply stays
// 'pending' a little longer) instead of racing the first pass
// for the extraction channel.
//
// The job body is the build34 inline pass, moved verbatim in
// behaviour: route A over the saved mp4 when there is one (240 s
// future-timeout backstop over the pass's own 180 s budget), the
// frozen analyzeCapture over the resulting frames, the full
// waveSidecar, and the final meta write. Two build35 guards ride
// on the meta write:
//
//  * DISK RE-READ MERGE: the done summary is merged into the
//    record AS IT STANDS ON DISK when the job finishes, never
//    into the stop-time draft - a backfill save or a remark that
//    landed while the analysis ran must survive it.
//  * DELETION GUARD: if the record's meta is gone when the job
//    finishes (the user deleted the record from the archive
//    mid-analysis, build32), the finisher writes nothing - a
//    deleted record is never resurrected by its own analysis.
//
// If the app is killed mid-pass the record simply stays
// 'pending' with its video intact; the detail pages' existing
// re-analysis entry completes it on a later visit (the
// coordinator holds no state across launches by design).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'frame_sampling.dart';
import 'iris_capture.dart';
import 'iris_waveform.dart';
import 'record_store.dart';
import 'video_frames.dart';

/// Everything the analysis of one stopped take needs, captured
/// at stop time (the record page's live state is gone by the
/// time a queued job runs).
class AnalysisJobSpec {
  final int stamp;
  final String mode; // 'attack' | 'baseline'
  final String? videoPath;
  final List<FrameLandmarks> liveFrames;
  final Map<String, dynamic>? liveStats;
  final String captureQc;
  final AnalysisProgressCallback? onProgress;
  const AnalysisJobSpec({
    required this.stamp,
    required this.mode,
    required this.videoPath,
    required this.liveFrames,
    required this.liveStats,
    required this.captureQc,
    this.onProgress,
  });
}

/// The settled result of one analysis job. [record] is the
/// record as merged on disk (null when the meta was gone at
/// finish time - deleted mid-analysis, or never landed because
/// the store was blocked; in the blocked case [waveSummary]
/// still carries the computed summary so the record page can
/// arm its retry with the finished draft). [analysis] is the
/// pass's own result, for completion pages that render the
/// waveform without re-reading the sidecar.
class AnalysisOutcome {
  final int stamp;
  final StoredAttack? record;
  final Map<String, dynamic>? waveSummary;
  final CaptureAnalysis? analysis;
  final bool saved;
  const AnalysisOutcome({
    required this.stamp,
    required this.record,
    required this.waveSummary,
    required this.analysis,
    required this.saved,
  });
}

typedef AnalysisJobBody = Future<AnalysisOutcome> Function(
    AnalysisJobSpec spec);

/// The production job body: the build34 inline pass, unchanged
/// in calibre (route A extraction, frozen detector, gate lines),
/// writing its results through the merge + deletion guards
/// described at the top of this file.
Future<AnalysisOutcome> runRecordAnalysisJob(AnalysisJobSpec spec) async {
  // --- Route A: analyse the recorded video file, not the live
  // stream (the stream starves ~1 s into a recording). When route
  // A ran at all (non-null result) its outcome is authoritative:
  // success -> the extracted frames; failure -> an empty frame
  // list whose analysis reads insufficientData, with the reason
  // in the sidecar's extract block. Only where route A is
  // unsupported (null: web, stub) does the legacy live-stream
  // analysis stand.
  var analysisFrames = spec.liveFrames;
  Map<String, dynamic>? extractInfo;
  if (spec.videoPath != null) {
    OfflineIrisResult? off;
    try {
      off = await analyzeRecordedVideo(spec.videoPath!,
              onProgress: spec.onProgress)
          .timeout(const Duration(seconds: 240));
    } catch (e) {
      off = OfflineIrisResult(
          frames: const [],
          extractedCount: 0,
          durationMs: 0,
          sampleFps: 0,
          error: 'exception: $e');
    }
    if (off != null) {
      extractInfo = {
        'ok': off.error == null,
        'error': ?off.error,
        'extracted': off.extractedCount,
        'extracted_count': off.extractedCount,
        'extract_ms': off.extractMs,
        'infer_ms': off.inferMs,
        'extract_impl': ?off.extractImpl,
        'duration_ms': off.durationMs,
        'sample_fps': off.sampleFps,
        'frames_used': off.frames.length,
      };
      analysisFrames = off.frames;
    }
  }
  // Always analyse, even with very few frames: analyzeCapture
  // reports insufficientData and the saved page shows the
  // waveform card saying so.
  final analysis = analyzeCapture(analysisFrames,
      source: extractInfo != null
          ? FrameSource.offlineFrames
          : FrameSource.liveStream,
      captureQc: spec.captureQc);
  final sidecar = waveSidecar(analysisFrames, analysis,
      mode: spec.mode, recorderStats: spec.liveStats, extract: extractInfo);
  final doneSummary = <String, dynamic>{
    'analysis_state': 'done',
    'gate': sidecar['gate'],
    'tri_display': sidecar['tri_display'],
    'dir_h_image': sidecar['dir_h_image'],
    'dir_v_image': sidecar['dir_v_image'],
    'beats_h': sidecar['beats_h'],
    'beats_v': sidecar['beats_v'],
    'fps': sidecar['fps'],
    'fps_basis': sidecar['fps_basis'],
    'sigma_u_h': sidecar['sigma_u_h'],
    'sigma_u_v': sidecar['sigma_u_v'],
    'sigma_gate': sidecar['sigma_gate'],
    'frames': sidecar['frames'],
  };
  // Deletion guard, first check: a record deleted mid-analysis
  // gets NOTHING written - not even the sidecar (the deleter
  // already removed the whole file set; an orphan sidecar would
  // be litter with no record to attach to).
  final existing = await loadRecordByStamp(spec.stamp);
  if (existing == null) {
    return AnalysisOutcome(
        stamp: spec.stamp,
        record: null,
        waveSummary: doneSummary,
        analysis: analysis,
        saved: false);
  }
  // The waveform sidecar is forensic evidence and lands
  // unconditionally once the record is known to exist (audit
  // 5-3's rule, carried over from the inline pass).
  try {
    final dir = await mediaProtoDir();
    await File('${dir.path}/${spec.stamp}.wave.json')
        .writeAsString(jsonEncode(sidecar));
  } catch (_) {}
  // Merge against the record as it stands NOW (it may carry a
  // backfill save or a remark that landed during the pass), and
  // re-check existence at the last moment: a delete that landed
  // during the sidecar write must still win.
  final current = await loadRecordByStamp(spec.stamp);
  if (current == null) {
    return AnalysisOutcome(
        stamp: spec.stamp,
        record: null,
        waveSummary: doneSummary,
        analysis: analysis,
        saved: false);
  }
  final merged = current.copyWith(waveSummary: doneSummary);
  final ok = await saveMeta(merged);
  return AnalysisOutcome(
      stamp: spec.stamp,
      record: merged,
      waveSummary: doneSummary,
      analysis: analysis,
      saved: ok);
}

/// Serial coordinator for background analyses. One instance for
/// the app ([instance]); tests construct their own and inject a
/// fake [body].
class AnalysisCoordinator {
  AnalysisCoordinator();

  static final AnalysisCoordinator instance = AnalysisCoordinator();

  /// The job body. Null in production (the coordinator calls
  /// [runRecordAnalysisJob]); tests inject a fake to control
  /// timing and observe serialisation.
  AnalysisJobBody? body;

  final List<(AnalysisJobSpec, Completer<AnalysisOutcome>)> _queue = [];
  final Set<int> _activeStamps = {};
  final StreamController<AnalysisOutcome> _completions =
      StreamController<AnalysisOutcome>.broadcast();
  final Map<int, AnalysisOutcome> _recentOutcomes = {};
  bool _running = false;

  /// One event per finished job, in finish order. Pages that
  /// show a record subscribe and flip when their stamp lands.
  Stream<AnalysisOutcome> get completions => _completions.stream;

  /// The most recent finished outcome for [stamp], if any. A
  /// completion page pushed AFTER its job already finished (a
  /// fast pass can settle before the page's first frame) reads
  /// its flip from here - a broadcast stream alone would have
  /// dropped the event. Bounded: only the newest few outcomes
  /// are kept.
  AnalysisOutcome? lastOutcomeFor(int stamp) => _recentOutcomes[stamp];

  /// True while [stamp]'s analysis is queued or running - the
  /// state the archive, detail pages and completion pages render
  /// as "analysing", and the state in which the detail pages'
  /// re-analysis entry stands down (no double pass on one
  /// record).
  bool isActive(int stamp) => _activeStamps.contains(stamp);

  /// Enqueue one stopped take's analysis. The returned future
  /// completes with the job's outcome when ITS turn finishes.
  Future<AnalysisOutcome> enqueue(AnalysisJobSpec spec) {
    final completer = Completer<AnalysisOutcome>();
    _activeStamps.add(spec.stamp);
    _queue.add((spec, completer));
    unawaited(_pump());
    return completer.future;
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (_queue.isNotEmpty) {
        final (spec, completer) = _queue.removeAt(0);
        AnalysisOutcome outcome;
        try {
          outcome = await (body ?? runRecordAnalysisJob)(spec);
        } catch (_) {
          // A job body must never wedge the queue: a crashed
          // pass settles as an unsaved outcome and the record
          // stays 'pending', recoverable from its detail page.
          outcome = AnalysisOutcome(
              stamp: spec.stamp,
              record: null,
              waveSummary: null,
              analysis: null,
              saved: false);
        }
        _activeStamps.remove(spec.stamp);
        _recentOutcomes[spec.stamp] = outcome;
        if (_recentOutcomes.length > 16) {
          _recentOutcomes.remove(_recentOutcomes.keys.first);
        }
        if (!completer.isCompleted) completer.complete(outcome);
        _completions.add(outcome);
      }
    } finally {
      _running = false;
    }
  }
}
