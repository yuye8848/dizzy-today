// 3D head-pose replay view (build19, 2026-11-22).
//
// A pseudo-3D head schematic (CustomPainter, no new dependencies)
// driven by the pose track reconstructed in head_pose.dart, plus
// the combined video+pose widget that shares ONE video controller
// clock between the original clip and the head, so play / pause /
// scrub move both together.
//
// Honesty rules carried over from head_pose.dart: the section only
// renders when a real pose track exists (no video or no gyro -> the
// caller gets the plain VideoBox, no placeholder head), and the
// basis note under the title states exactly what the angles are
// relative to (start position, or gravity for pitch/roll when the
// record carries accelerometer data).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'head_pose.dart';
import 'l10n/app_localizations.dart';
import 'record_store.dart';
import 'replay.dart';

/// Head model in head-local coords (x right as seen by the viewer,
/// y up, z out of the face toward the viewer). The outline is an
/// ellipse sampled as a polyline; features sit on the face surface
/// (z > 0) so a turned head fades them by their rotated depth.
class _HeadModel {
  static List<(double, double, double)> outlinePoints() {
    final pts = <(double, double, double)>[];
    for (var i = 0; i < 28; i++) {
      final a = i / 28 * 2 * math.pi;
      pts.add((0.80 * math.cos(a), 1.0 * math.sin(a), 0.0));
    }
    return pts;
  }

  // Polylines drawn as strokes (nose, mouth) and dot features
  // (eyes, ears) with a radius in model units.
  static const nose = <(double, double, double)>[
    (0.0, 0.10, 0.90),
    (0.0, -0.16, 1.02),
    (-0.09, -0.24, 0.94),
    (0.09, -0.24, 0.94),
  ];
  static const mouth = <(double, double, double)>[
    (-0.22, -0.46, 0.80),
    (0.0, -0.52, 0.84),
    (0.22, -0.46, 0.80),
  ];
  static const eyes = <(double, double, double)>[
    (-0.32, 0.14, 0.80),
    (0.32, 0.14, 0.80),
  ];
  static const ears = <(double, double, double)>[
    (-0.82, 0.0, 0.0),
    (0.82, 0.0, 0.0),
  ];
}

/// Paints the reference pose (identity in the track's world frame -
/// the pose the angle labels are decomposed against) as a faint
/// ghost, then the current pose solid, so the offset between the
/// two reads at a glance.
class HeadPosePainter extends CustomPainter {
  final Quat quat;
  final Color headColor;
  final Color ghostColor;
  HeadPosePainter({
    required this.quat,
    required this.headColor,
    required this.ghostColor,
  });

  (double, double) _project(
      (double, double, double) p, Quat q, Size size, double radius) {
    final r = q.rotate(p.$1, p.$2, p.$3);
    const focal = 4.0;
    final s = focal / (focal - r.$3);
    return (
      size.width / 2 + r.$1 * s * radius,
      size.height / 2 - r.$2 * s * radius
    );
  }

  double _depth((double, double, double) p, Quat q) =>
      q.rotate(p.$1, p.$2, p.$3).$3;

  void _drawHead(Canvas canvas, Size size, double radius, Quat q, Color color,
      {required bool ghost}) {
    final outline = _HeadModel.outlinePoints();
    final path = Path();
    for (var i = 0; i <= outline.length; i++) {
      final pt = _project(outline[i % outline.length], q, size, radius);
      if (i == 0) {
        path.moveTo(pt.$1, pt.$2);
      } else {
        path.lineTo(pt.$1, pt.$2);
      }
    }
    final stroke = Paint()
      ..color = color
      ..strokeWidth = ghost ? 1.2 : 2.2
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, stroke);

    void polyline(List<(double, double, double)> pts, double width) {
      // Fade a feature out when it rotates to the back of the head.
      final d = _depth(pts[pts.length ~/ 2], q);
      if (!ghost && d < -0.45) return;
      final alpha = ghost ? 0.5 : (0.35 + 0.65 * ((d + 0.45) / 1.45).clamp(0.0, 1.0));
      final p = Paint()
        ..color = color.withValues(alpha: ghost ? 0.5 : alpha)
        ..strokeWidth = width
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final pp = Path();
      for (var i = 0; i < pts.length; i++) {
        final pt = _project(pts[i], q, size, radius);
        if (i == 0) {
          pp.moveTo(pt.$1, pt.$2);
        } else {
          pp.lineTo(pt.$1, pt.$2);
        }
      }
      canvas.drawPath(pp, p);
    }

    void dots(List<(double, double, double)> pts, double r) {
      for (final f in pts) {
        final d = _depth(f, q);
        if (!ghost && d < -0.45) continue;
        final alpha =
            ghost ? 0.5 : (0.35 + 0.65 * ((d + 0.45) / 1.45).clamp(0.0, 1.0));
        final pt = _project(f, q, size, radius);
        canvas.drawCircle(
            Offset(pt.$1, pt.$2),
            r * radius,
            Paint()..color = color.withValues(alpha: ghost ? 0.5 : alpha));
      }
    }

    polyline(_HeadModel.nose, ghost ? 1.2 : 2.4);
    polyline(_HeadModel.mouth, ghost ? 1.0 : 1.8);
    dots(_HeadModel.eyes, 0.055);
    dots(_HeadModel.ears, 0.075);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(size.width, size.height) * 0.40;
    _drawHead(canvas, size, radius, Quat.identity, ghostColor, ghost: true);
    _drawHead(canvas, size, radius, quat, headColor, ghost: false);
  }

  @override
  bool shouldRepaint(covariant HeadPosePainter old) =>
      old.quat.w != quat.w ||
      old.quat.x != quat.x ||
      old.quat.y != quat.y ||
      old.quat.z != quat.z;
}

/// Localized dominant-component label for a pose frame.
String headPoseLabel(S s, HeadPoseFrame f) {
  final deg = f.dominantDeg.round();
  return switch (f.dominant) {
    PoseDominant.neutral => s.headPoseNeutral,
    PoseDominant.turnLeft => s.headPoseTurnLeft(deg),
    PoseDominant.turnRight => s.headPoseTurnRight(deg),
    PoseDominant.pitchFwd => s.headPosePitchFwd(deg),
    PoseDominant.pitchBack => s.headPosePitchBack(deg),
    PoseDominant.tiltLeft => s.headPoseTiltLeft(deg),
    PoseDominant.tiltRight => s.headPoseTiltRight(deg),
  };
}

/// Video player + synced head-pose replay for one record. Owns the
/// video controller (same behaviour as VideoBox: tap toggles play,
/// missing file shows the missing box) and, when the record's gyro
/// sidecar reconstructs a pose track, adds a scrub bar and the head
/// section under the video. When no track exists the widget is
/// exactly the plain video box - the head section never renders as
/// a placeholder.
///
/// Build27 (item 1): the transport row under the video adds
/// 0.25x / 0.5x / 1x slow motion and frame stepping (one step =
/// 1/fps of the record's own analysis rate). The head needs no
/// transport logic of its own: its frame is frameAt(position), a
/// pure function of the video position, so slow motion, stepping
/// and waveform-tap seeks (which arrive through [link]) all stay
/// in sync by construction.
/// Widget keys for the fullscreen player (build35, item C) - the
/// widget tests assert on these, and they keep the entry / page /
/// exit trio unambiguous on screen.
const fullscreenButtonKey = ValueKey('videoFullscreenButton');
const fullscreenPageKey = ValueKey('videoFullscreenPage');
const fullscreenExitKey = ValueKey('videoFullscreenExit');

class VideoWithHeadPose extends StatefulWidget {
  final String? path;
  final int? stamp; // media filename stem; null for demo records
  final ReplayLink? link; // waveform-tap seek channel (build27)

  /// Build35 (item B): bumped by the owning detail page whenever
  /// the record's sidecars may have changed under this player -
  /// a re-analysis finishing, or (build35 item A) the background
  /// analysis completing while the page is open. The player
  /// re-reads its sidecars on a change; through build34 the load
  /// was one-shot at init, so a sidecar that landed after the
  /// page opened left the eye zoom latched "unavailable" for the
  /// life of the page.
  final int reloadToken;
  const VideoWithHeadPose(
      {super.key,
      required this.path,
      required this.stamp,
      this.link,
      this.reloadToken = 0});
  @override
  State<VideoWithHeadPose> createState() => _VideoWithHeadPoseState();
}

class _VideoWithHeadPoseState extends State<VideoWithHeadPose> {
  VideoPlayerController? _ctl;
  bool _missing = false;
  HeadPoseTrack? _track;
  bool _poseDone = false;
  Timer? _ticker;
  int _lastPosMs = -1;
  double _rate = 1.0;
  double? _fps; // the record's analysis fps (sidecar), for stepping
  RoiRect? _roi; // fixed eye-area crop (build27 item 2)
  bool _roiDone = false;
  // Build35 (item B): the wave sidecar was ABSENT at the last
  // read - the record's analysis has not landed yet (the record
  // is openable from the archive while its analysis is still
  // pending: the meta and gyro sidecar land at stop, the wave
  // sidecar only when the analysis completes). Absent is NOT
  // "no landmarks stored": the zoom tile then reads "analysing"
  // and a later reload (reloadToken) re-reads. A sidecar that IS
  // present but carries no eye points keeps the honest
  // roiUnavailable reading.
  bool _roiPending = false;
  int _loadGen = 0; // supersedes in-flight sidecar loads
  bool _zoom = false;

  @override
  void initState() {
    super.initState();
    _initVideo();
    _loadPose();
    widget.link?.seekRequestMs.addListener(_onSeekRequest);
    // The platform only pushes position updates a few times a
    // second; a 50 ms ticker keeps the head on the ~20 Hz pose grid
    // while playing (and costs nothing when paused: the tick
    // compares positions and skips unchanged rebuilds).
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final c = _ctl;
      if (c == null || !c.value.isInitialized || _track == null) return;
      final ms = c.value.position.inMilliseconds;
      if (ms != _lastPosMs) {
        _lastPosMs = ms;
        if (mounted) setState(() {});
      }
    });
  }

  void _initVideo() {
    final p = widget.path;
    if (p == null || p.isEmpty) {
      _missing = true;
      return;
    }
    final f = File(p);
    if (!f.existsSync()) {
      _missing = true;
      return;
    }
    final c = VideoPlayerController.file(f);
    _ctl = c;
    c.initialize().then((_) {
      // Publish the real duration: waveform taps convert through
      // it, and before this moment a tap is honestly a no-op.
      final link = widget.link;
      if (link != null && c.value.duration.inMilliseconds > 0) {
        link.durationMs = c.value.duration.inMilliseconds;
      }
      if (mounted) setState(() {});
    }).catchError((_) {
      if (mounted) setState(() => _missing = true);
    });
  }

  /// A waveform tap arrived through the link: seek the video; the
  /// head follows because its frame is a function of position.
  void _onSeekRequest() {
    final ms = widget.link?.seekRequestMs.value;
    final c = _ctl;
    if (ms == null || c == null || !c.value.isInitialized) return;
    c.seekTo(Duration(milliseconds: ms));
    if (mounted) setState(() {});
  }

  void _setRate(double r) {
    final c = _ctl;
    if (c == null) return;
    setState(() => _rate = r);
    c.setPlaybackSpeed(r);
  }

  /// Build35 (item C): push the fullscreen page over the detail
  /// page. The page hosts THIS controller - no second controller
  /// is created - so the playback position and speed are the
  /// inline player's own, and popping the route returns to the
  /// detail page exactly where it was.
  void _openFullscreen() {
    final c = _ctl;
    if (c == null || !c.value.isInitialized) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _FullscreenPlayerPage(
          key: fullscreenPageKey, controller: c),
    ));
  }

  /// Frame stepping only makes sense on a held frame: stepping
  /// pauses first, then moves exactly one analysis frame.
  void _step(int dir) {
    final c = _ctl;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) c.pause();
    final step = frameStepMsForFps(_fps ?? 20);
    final dur = c.value.duration.inMilliseconds;
    var target = c.value.position.inMilliseconds + dir * step;
    if (target < 0) target = 0;
    if (dur > 0 && target > dur) target = dur;
    c.seekTo(Duration(milliseconds: target));
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(VideoWithHeadPose old) {
    super.didUpdateWidget(old);
    // Build35 (item B): the owning detail page bumps the token
    // when this record's analysis lands (a re-analysis finishing,
    // or the background analysis completing under the open page).
    // Re-run the sidecar load so the eye zoom can become
    // available instead of staying latched on the pending-era
    // read.
    if (old.reloadToken != widget.reloadToken && widget.stamp != null) {
      _roiDone = false;
      _poseDone = false;
      _loadPose();
    }
  }

  Future<void> _loadPose() async {
    final gen = ++_loadGen;
    final stamp = widget.stamp;
    if (stamp == null) {
      _poseDone = true;
      return;
    }
    try {
      final dir = await mediaProtoDir();
      final f = File('${dir.path}/$stamp.gyro.json');
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final imu = parseImuSidecar(j);
        final track = reconstructHeadPose(gyro: imu.gyro, accel: imu.accel);
        if (track.available) _track = track;
      }
      // The analysis frame rate lives in the wave sidecar; the
      // frame-step length is defined by it (build27 item 1). A
      // missing sidecar leaves _fps null and stepping falls back
      // to the 20 fps grid. The same sidecar's stored frame series
      // carries the eye landmarks the ROI zoom crop is computed
      // from (build27 item 2) - one fixed median box per record.
      final wf = File('${dir.path}/$stamp.wave.json');
      if (await wf.exists()) {
        final wj = jsonDecode(await wf.readAsString()) as Map<String, dynamic>;
        // One shared reading of the sidecar (build35, item B):
        // fps + median eye crop from the stored series.
        final reading = roiFromWaveSidecar(wj);
        if (reading.fps != null) _fps = reading.fps;
        _roi = reading.roi;
        _roiPending = false;
      } else {
        // No wave sidecar yet: the record's analysis has not
        // landed (its meta and gyro sidecar land at stop, the
        // wave sidecar only when the analysis completes). That
        // is "analysing", NOT "no eye landmarks stored" - the
        // distinction the build34 device evidence turned on
        // (build35, item B).
        _roiPending = true;
      }
    } catch (_) {
      // A broken sidecar means no replay area, not a broken page.
    }
    if (gen != _loadGen) return; // a newer load superseded this one
    _roiDone = true;
    if (mounted) {
      setState(() => _poseDone = true);
    } else {
      _poseDone = true;
    }
  }

  @override
  void dispose() {
    widget.link?.seekRequestMs.removeListener(_onSeekRequest);
    _ticker?.cancel();
    _ctl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = _ctl;
    if (_missing || c == null && widget.path == null) {
      return Container(
        height: 190,
        decoration: BoxDecoration(
            color: const Color(0xFF222831),
            borderRadius: BorderRadius.circular(12)),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(s.videoMissing,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 16)),
          ),
        ),
      );
    }
    if (c == null || !c.value.isInitialized) {
      return Container(
        height: 190,
        decoration: BoxDecoration(
            color: const Color(0xFF222831),
            borderRadius: BorderRadius.circular(12)),
        child: const Center(
            child: CircularProgressIndicator(color: Colors.white70)),
      );
    }
    final track = _track;
    final posMs = c.value.position.inMilliseconds;
    final frame = track?.frameAt(posMs);
    final roi = _roi;
    final zooming = _zoom && roi != null;
    // The video surface: the full frame, or - with the ROI zoom
    // on - a fixed window onto the eye area. The crop is a single
    // median rect for the whole record (see eyeRoiRect): the
    // scaled video is positioned once per size, never tracked.
    //
    // Build29 (item 1): ALL geometry runs in display space. The
    // controller reports the coded (storage) size - 1280x720 for
    // a portrait front-camera clip - and carries the display
    // rotation separately in rotationCorrection; build27 sized
    // both surfaces from value.aspectRatio, the STORAGE aspect,
    // so the platform rendered the upright picture into a
    // transposed box and the eye window landed on the chin/neck
    // (device evidence 2026-11-23). videoDisplaySize /
    // roiZoomLayout (replay.dart) are the single place the
    // storage -> display conversion happens.
    final coded = c.value.size;
    final aspect = coded.width > 0 && coded.height > 0
        ? videoDisplaySize(
                storageWidth: coded.width,
                storageHeight: coded.height,
                rotationCorrection: c.value.rotationCorrection)
            .aspect
        : 3 / 4;
    Widget surface;
    if (zooming) {
      surface = RoiZoomViewport(
        displayAspect: aspect,
        initialWindow: roi,
        resetTooltip: s.roiReset,
        builder: (scaledW, scaledH) => VideoPlayer(c),
      );
    } else {
      surface = AspectRatio(
        aspectRatio: aspect,
        child: VideoPlayer(c),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: GestureDetector(
            onTap: () =>
                setState(() => c.value.isPlaying ? c.pause() : c.play()),
            child: Stack(
              alignment: Alignment.center,
              children: [
                surface,
                if (!c.value.isPlaying)
                  const Icon(Icons.play_circle_fill,
                      color: Colors.white70, size: 64),
                // Fullscreen entry (build35, item C). Through
                // build34 the only top-right button on this player
                // was the ROI viewport's reset-view control, whose
                // tap is invisible when the window is already home
                // - it read as a dead "fullscreen" button on
                // device. This is a real fullscreen: it pushes the
                // page below, which hosts THIS controller, so the
                // position and playback speed carry over by
                // construction.
                Positioned(
                  right: 4,
                  top: 4,
                  child: IconButton(
                    key: fullscreenButtonKey,
                    tooltip: s.replayFullscreen,
                    icon: const Icon(Icons.fullscreen, color: Colors.white),
                    style:
                        IconButton.styleFrom(backgroundColor: Colors.black45),
                    onPressed: _openFullscreen,
                  ),
                ),
              ],
            ),
          ),
        ),
        // Transport row (build27 item 1): frame stepping + slow
        // motion. Present for every initialized video, with or
        // without a pose track - the controls act on the video
        // position, and everything downstream (head, scrub bar)
        // derives from that position.
        Row(
          children: [
            IconButton(
              tooltip: s.replayStepBack,
              icon: const Icon(Icons.skip_previous),
              onPressed: () => _step(-1),
            ),
            const Spacer(),
            for (final r in const [0.25, 0.5, 1.0]) ...[
              ChoiceChip(
                label: Text(r == 1.0 ? '1×' : '$r×'),
                selected: _rate == r,
                onSelected: (_) => _setRate(r),
              ),
              const SizedBox(width: 6),
            ],
            const Spacer(),
            IconButton(
              tooltip: s.replayStepForward,
              icon: const Icon(Icons.skip_next),
              onPressed: () => _step(1),
            ),
          ],
        ),
        // Eye-area zoom toggle (build27 item 2). Shown once the
        // sidecar has been read; a record without stored eye
        // landmarks gets the switch DISABLED with the reason as
        // its subtitle - never a zoom onto an invented region.
        // A record whose wave sidecar has not landed yet (its
        // analysis is still pending) reads "analysing" instead -
        // absent is not landmark-less (build35, item B).
        if (widget.stamp != null && _roiDone)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.roiZoom),
            subtitle: roi == null
                ? Text(_roiPending ? s.stateAnalyzing : s.roiUnavailable)
                : null,
            value: zooming,
            onChanged: roi == null
                ? null
                : (v) => setState(() => _zoom = v),
          ),
        if (track != null && frame != null) ...[
          VideoProgressIndicator(c, allowScrubbing: true),
          const SizedBox(height: 10),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.headPoseTitle,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 2),
                  Text(
                      track.hasAccel
                          ? s.headPoseBasisGravity
                          : s.headPoseBasisRelative,
                      style:
                          const TextStyle(fontSize: 13, color: Colors.grey)),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 190,
                    child: CustomPaint(
                      painter: HeadPosePainter(
                        quat: frame.quat,
                        headColor: const Color(0xFF3C5488),
                        ghostColor: const Color(0xFFB0BEC5),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(headPoseLabel(s, frame),
                      style: const TextStyle(fontSize: 16)),
                ],
              ),
            ),
          ),
        ] else if (!_poseDone)
          // Pose still loading: reserve nothing; the section fades
          // in only if a real track exists.
          const SizedBox.shrink(),
      ],
    );
  }
}

/// Pan recognizer for the ROI viewport: identical to
/// [PanGestureRecognizer] except for the acceptance distance.
/// The stock pan recognizer demands the DOUBLED pan slop
/// (computePanSlop) precisely so that an enclosing scrollable
/// wins ordinary drags - which is the opposite of what a video
/// viewport inside a page needs: a drag that starts on the
/// video must pan the video, and the page's vertical drag
/// (plain hit slop) would otherwise claim every vertical drag
/// first (widget-tested). Accepting at the plain hit slop ties
/// the two recognizers, and the gesture arena's member order -
/// deepest widget first - gives the tie to the video. Taps are
/// unaffected: no movement, no acceptance, the page's
/// tap-to-play recognizer still fires.
class _ViewportPanRecognizer extends PanGestureRecognizer {
  @override
  bool hasSufficientGlobalDistanceToAccept(
      PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) {
    return globalDistanceMoved.abs() >
        computeHitSlop(pointerDeviceKind, gestureSettings);
  }
}

/// The pannable eye-zoom surface (build29, item 2).
///
/// Build27's zoom was a fixed window: the eyes, or nothing - a
/// user whose framing put the eyes outside the median crop had
/// no way to look around the frame. This viewport keeps the eye
/// crop as the OPENING window and adds inspection gestures:
///
///  * dragging on the video pans the window over the whole
///    frame (shiftedRoiWindow clamps it inside the frame); the
///    pan recognizer lives on the video child only, so drags
///    that start anywhere else still scroll the page - the two
///    never swallow each other;
///  * the overlay button returns to the eye crop in one tap
///    (a double-tap shortcut was rejected: it would tax the
///    tap-to-play/pause gesture with its ~300 ms disambiguation
///    delay on every tap);
///  * the widget exists only while the zoom switch is on -
///    switching off unmounts it and the plain surface renders
///    with no transform at all, so no pan state can leak into
///    the unzoomed view.
///
/// All geometry is display space via roiZoomLayout (build29
/// item 1); the child is built at the scaled frame size.
///
/// Build31 (item 3): the opening/reset window is the eye crop
/// after zoomDisplayWindow's vertical expansion - the raw
/// median crop is a slit (its landmarks are nearly collinear)
/// and build29/30 faithfully rendered it as a slit a few
/// dozen dp tall, which the user read as the zoom not being
/// on the screen at all. The viewport now adopts the
/// EXPANDED window's aspect (at most 2:1), so the eye region
/// is fully visible with brow-to-chin context; pan clamps
/// against the expanded window as it did against the raw one.
class RoiZoomViewport extends StatefulWidget {
  const RoiZoomViewport({
    super.key,
    required this.displayAspect,
    required this.initialWindow,
    required this.resetTooltip,
    required this.builder,
  });

  /// Display aspect (width / height) of the upright content.
  final double displayAspect;

  /// The window the zoom opens on (the record's eye crop) and
  /// the window the reset button returns to.
  final RoiRect initialWindow;

  final String resetTooltip;

  /// Builds the video surface at the scaled frame size.
  final Widget Function(double scaledWidth, double scaledHeight) builder;

  @override
  State<RoiZoomViewport> createState() => _RoiZoomViewportState();
}

class _RoiZoomViewportState extends State<RoiZoomViewport> {
  // Build31 (item 3): the opening window is the eye crop
  // EXPANDED to a presentable display aspect (zoomDisplay
  // Window) - the raw crop is a slit a few percent tall and
  // rendered as one. Pan and reset work on the expanded
  // window; reset returns here, not to the raw slit.
  late RoiRect _window =
      zoomDisplayWindow(widget.initialWindow, widget.displayAspect);

  RoiRect get _homeWindow =>
      zoomDisplayWindow(widget.initialWindow, widget.displayAspect);

  @override
  void didUpdateWidget(RoiZoomViewport old) {
    super.didUpdateWidget(old);
    // A different record (or a re-read sidecar) re-aims the zoom
    // at ITS eye crop; the same record keeps the user's pan.
    if (old.initialWindow != widget.initialWindow) {
      _window = _homeWindow;
    }
  }

  void _reset() => setState(() => _window = _homeWindow);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, cons) {
        final layout = roiZoomLayout(
            viewportWidth: cons.maxWidth,
            displayAspect: widget.displayAspect,
            window: _window);
        return SizedBox(
          width: cons.maxWidth,
          height: layout.viewportHeight,
          child: ClipRect(
            child: Stack(
              children: [
                Positioned(
                  left: layout.offsetX,
                  top: layout.offsetY,
                  width: layout.scaledWidth,
                  height: layout.scaledHeight,
                  child: RawGestureDetector(
                    gestures: <Type, GestureRecognizerFactory>{
                      _ViewportPanRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                              _ViewportPanRecognizer>(
                        () => _ViewportPanRecognizer(),
                        (instance) {
                          instance.onUpdate = (d) {
                            setState(() {
                              _window = shiftedRoiWindow(
                                _window,
                                -d.delta.dx / layout.scaledWidth,
                                -d.delta.dy / layout.scaledHeight,
                              );
                            });
                          };
                        },
                      ),
                    },
                    child: widget.builder(
                        layout.scaledWidth, layout.scaledHeight),
                  ),
                ),
                // Build35 (item C): the reset-view button moves
                // to the top-LEFT. It used to sit top-right -
                // exactly where a fullscreen button belongs - and
                // its icon reads as one; the player's real
                // fullscreen entry now owns the top-right corner
                // on the outer player stack.
                Positioned(
                  left: 4,
                  top: 4,
                  child: IconButton(
                    tooltip: widget.resetTooltip,
                    icon: const Icon(Icons.center_focus_strong,
                        color: Colors.white),
                    style: IconButton.styleFrom(
                        backgroundColor: Colors.black45),
                    onPressed: _reset,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}


/// Fullscreen playback page (build35, item C).
///
/// Hosts the detail page's EXISTING [VideoPlayerController] - the
/// route creates no controller of its own - so entering and
/// leaving fullscreen preserves the playback position and speed
/// by construction. Landscape + immersive while up; the previous
/// portrait / edge-to-edge chrome is restored on pop (the system
/// back button pops the route like any other page, and the exit
/// button does the same explicitly). The video fills the screen
/// (cover); a tap toggles play/pause, matching the inline player.
class _FullscreenPlayerPage extends StatefulWidget {
  final VideoPlayerController controller;
  const _FullscreenPlayerPage({super.key, required this.controller});

  @override
  State<_FullscreenPlayerPage> createState() =>
      _FullscreenPlayerPageState();
}

class _FullscreenPlayerPageState extends State<_FullscreenPlayerPage> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    widget.controller.addListener(_onControllerValue);
  }

  void _onControllerValue() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerValue);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = widget.controller;
    final coded = c.value.size;
    final disp = coded.width > 0 && coded.height > 0
        ? videoDisplaySize(
            storageWidth: coded.width,
            storageHeight: coded.height,
            rotationCorrection: c.value.rotationCorrection)
        : (width: 3.0, height: 4.0, aspect: 0.75);
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () =>
            setState(() => c.value.isPlaying ? c.pause() : c.play()),
        child: Stack(
          children: [
            Positioned.fill(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: disp.width,
                  height: disp.height,
                  child: VideoPlayer(c),
                ),
              ),
            ),
            if (!c.value.isPlaying)
              const Center(
                child: Icon(Icons.play_circle_fill,
                    color: Colors.white70, size: 72),
              ),
            Positioned(
              left: 8,
              top: 8,
              child: SafeArea(
                child: IconButton(
                  key: fullscreenExitKey,
                  tooltip: s.replayExitFullscreen,
                  icon: const Icon(Icons.fullscreen_exit,
                      color: Colors.white),
                  style:
                      IconButton.styleFrom(backgroundColor: Colors.black45),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                child: VideoProgressIndicator(c, allowScrubbing: true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
