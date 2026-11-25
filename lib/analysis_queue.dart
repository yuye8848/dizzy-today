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
// 'pending' with its video intact. Through build35 the only
// resume was the detail pages' manual re-analysis entry - and
// on device 2026-11-25 a record whose job died with the
// process sat at "analysing" for 29 minutes, because nothing
// ever looked for it again. Build36 closes that hole with
// [recoverPendingAnalyses]: app start, archive entry and
// detail entry all scan the store and re-enqueue every
// still-pending record that has a video, through this same
// serial queue (the coordinator still holds no state across
// launches - the STORE is the queue's memory).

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

/// The honest anchor for analysis ETAs (build36, item D): the
/// ~2 minutes the pending hint has always promised.
const Duration kAnalysisEstimate = Duration(seconds: 120);

/// Estimated time left for a running analysis, or null once
/// the estimate has run out - callers then show the honest
/// still-analysing state instead of a frozen 0:00 (build36,
/// item D). Route-A stage progress calibrates the estimate
/// when available: the two stages (frame extraction, then the
/// frozen analysis) are weighted half each, and the elapsed
/// time over the completed fraction projects the total.
Duration? analysisRemaining({
  required DateTime startedAt,
  required DateTime now,
  AnalysisProgress? progress,
}) {
  final elapsed = now.difference(startedAt);
  if (elapsed.isNegative) return kAnalysisEstimate;
  var fraction = 0.0;
  if (progress != null && progress.total > 0) {
    fraction = (progress.stage == AnalysisStage.analyzing ? 0.5 : 0.0) +
        0.5 * progress.done / progress.total;
  }
  if (fraction > 0.05 && fraction < 1.0) {
    final remainingMs = elapsed.inMilliseconds * (1 - fraction) / fraction;
    if (remainingMs <= 0) return null;
    return Duration(milliseconds: remainingMs.round());
  }
  final remaining = kAnalysisEstimate - elapsed;
  return remaining <= Duration.zero ? null : remaining;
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
  final Map<int, Future<AnalysisOutcome>> _activeJobs = {};
  final StreamController<AnalysisOutcome> _completions =
      StreamController<AnalysisOutcome>.broadcast();
  final Map<int, AnalysisOutcome> _recentOutcomes = {};
  bool _running = false;

  // Build36 (item D): stage progress of running jobs, forwarded
  // from each spec's onProgress, so the completion pages and
  // the analysing cards can show a live stage and a countdown
  // instead of a bare spinner.
  final StreamController<(int, AnalysisProgress)> _progressEvents =
      StreamController<(int, AnalysisProgress)>.broadcast();
  final Map<int, AnalysisProgress> _lastProgress = {};
  final Map<int, DateTime> _jobStartedAt = {};

  /// Stage progress reports of running jobs: (stamp, progress).
  Stream<(int, AnalysisProgress)> get progressEvents =>
      _progressEvents.stream;

  /// Latest stage progress of the job for [stamp], if running.
  AnalysisProgress? lastProgressFor(int stamp) => _lastProgress[stamp];

  /// When the currently running job for [stamp] started; null
  /// while it is still queued behind another job.
  DateTime? jobStartedAt(int stamp) => _jobStartedAt[stamp];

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
  bool isActive(int stamp) => _activeJobs.containsKey(stamp);

  /// Enqueue one stopped take's analysis. The returned future
  /// completes with the job's outcome when ITS turn finishes.
  /// Enqueueing a stamp that is already queued or running is a
  /// no-op returning the live job's future (build36): the
  /// recovery scans race each other (app start vs archive
  /// entry) and must never put two passes over one record on
  /// the queue.
  Future<AnalysisOutcome> enqueue(AnalysisJobSpec spec) {
    final existing = _activeJobs[spec.stamp];
    if (existing != null) return existing;
    final completer = Completer<AnalysisOutcome>();
    _activeJobs[spec.stamp] = completer.future;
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
        // Build36 (item D): stamp the start and tee the spec's
        // progress reports into the coordinator, so waiting
        // surfaces can read stage + start time without the
        // job's owner forwarding anything by hand.
        _jobStartedAt[spec.stamp] = DateTime.now();
        final wired = AnalysisJobSpec(
          stamp: spec.stamp,
          mode: spec.mode,
          videoPath: spec.videoPath,
          liveFrames: spec.liveFrames,
          liveStats: spec.liveStats,
          captureQc: spec.captureQc,
          onProgress: (p) {
            _lastProgress[spec.stamp] = p;
            if (!_progressEvents.isClosed) {
              _progressEvents.add((spec.stamp, p));
            }
            spec.onProgress?.call(p);
          },
        );
        AnalysisOutcome outcome;
        try {
          outcome = await (body ?? runRecordAnalysisJob)(wired);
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
        _activeJobs.remove(spec.stamp);
        _jobStartedAt.remove(spec.stamp);
        _lastProgress.remove(spec.stamp);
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

/// The [AnalysisJobSpec] for a record that already landed
/// (build36): the recovery scan's construction path - the same
/// spec shape the stop path builds, minus the live state that
/// no longer exists. Route A over the saved video is
/// authoritative in the job body, so the live frame list is
/// empty; the recorder stats are preserved from the record's
/// existing wave sidecar when one was written (the manual
/// re-analysis path's rule: a fresh pass must not erase the
/// stats that describe the recording), and the capture QC is
/// the record's own stored code.
Future<AnalysisJobSpec> analysisSpecForStoredRecord(StoredAttack rec) async {
  Map<String, dynamic>? recorderStats;
  try {
    final dir = await mediaProtoDir();
    final f = File('${dir.path}/${rec.stamp}.wave.json');
    if (await f.exists()) {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final r = j['recorder'];
      if (r is Map) recorderStats = r.cast<String, dynamic>();
    }
  } catch (_) {}
  return AnalysisJobSpec(
    stamp: rec.stamp,
    mode: rec.mode,
    videoPath: rec.videoPath,
    liveFrames: const [],
    liveStats: recorderStats,
    captureQc: rec.qcCode,
  );
}

/// Build36: resume every analysis that never ran. Scans the
/// store for records still at analysis_state 'pending' whose
/// video file exists and enqueues each on the serial queue -
/// called at app start and on entering the archive list and
/// the record detail pages, so a job that died with the
/// process (app swiped away, process reclaimed, a crashed job
/// body) is picked up again instead of leaving its record at
/// "analysing" forever. Records without a video keep their
/// existing unfinished-placeholder semantics and are NOT
/// enqueued (there is nothing to analyse); 'recording' drafts
/// are not pending and are likewise left alone. A record whose
/// stamp is already queued or running is skipped - and the
/// coordinator dedupes regardless - so racing scans can never
/// double-enqueue. Returns the stamps this call enqueued.
Future<List<int>> recoverPendingAnalyses({
  AnalysisCoordinator? coordinator,
  Future<List<StoredAttack>> Function()? loadRecords,
  bool Function(String path)? videoPresent,
}) async {
  final coord = coordinator ?? AnalysisCoordinator.instance;
  final List<StoredAttack> records;
  if (loadRecords != null) {
    records = await loadRecords();
  } else {
    records = [...await loadAttacks(), ...await loadBaselines()];
  }
  bool present(String p) {
    if (videoPresent != null) return videoPresent(p);
    try {
      return File(p).existsSync();
    } catch (_) {
      return false;
    }
  }

  final enqueued = <int>[];
  for (final rec in records) {
    if (!rec.isAnalyzing) continue;
    final path = rec.videoPath;
    if (path == null || !present(path)) continue;
    if (coord.isActive(rec.stamp)) continue;
    final spec = await analysisSpecForStoredRecord(rec);
    // Re-check after the await: a scan racing this one (app
    // start vs archive entry) may have enqueued the record
    // meanwhile. The coordinator would dedupe the call anyway;
    // this keeps the returned list truthful.
    if (coord.isActive(rec.stamp)) continue;
    coord.enqueue(spec);
    enqueued.add(rec.stamp);
  }
  return enqueued;
}

/// What a surface may honestly say about a 'pending' record
/// (build36).
enum PendingDisplay {
  /// A job for the record is queued or running: "analysing"
  /// plus the ~2-minute hint - the only state in which the
  /// hint is a true statement.
  active,

  /// No job is running yet (a recovery scan is about to pick
  /// the record up): "analysing" WITHOUT the hint - no pass is
  /// under way to promise a time from.
  waiting,

  /// Pending far beyond any plausible pass with no job
  /// running: the job died with the process. The honest label
  /// is "analysis incomplete"; the manual re-analysis entry is
  /// the way forward.
  incomplete,
}

/// The display state of a pending record, pure so the detail
/// pages' wording switch is unit-testable.
PendingDisplay pendingDisplayFor(StoredAttack rec,
    {required bool jobActive, required DateTime now}) {
  if (jobActive) return PendingDisplay.active;
  if (rec.isStalePending(now)) return PendingDisplay.incomplete;
  return PendingDisplay.waiting;
}
