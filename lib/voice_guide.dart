// Voice + haptic framing guidance (build26, workflow C).
//
// The graded QC verdicts have been text on chips since build23 -
// useless to a user who is holding the phone up to someone else's
// face, or whose own eyes are supposed to be IN the frame rather
// than reading the screen. This layer speaks the same graded
// verdicts through the system TTS engine and backs every cue
// with a distinct vibration pattern, so the haptic channel alone
// carries the guidance when TTS is unavailable, has no voice for
// the current language, or is muted by the system.
//
// Two halves:
//   * VoiceGuideLogic - pure throttle/stability decisions over
//     the published face grades (unit-tested; no platform code).
//   * VoiceGuide - the platform wrapper (flutter_tts + Haptics).
//     Every call is best-effort: a missing plugin, a failed
//     setLanguage or an unavailable voice degrades speech to
//     haptics-only and never throws into the record page.
//
// Announcement discipline (the logic's whole job): a bad grade
// must be CONTINUOUSLY present for stableMs before it is spoken
// (a face passing through the frame edge is not an event); the
// same cue is not repeated within repeatMs; any two cues are at
// least minGapMs apart; the "aligned" cue fires only when a
// previously-announced (or stable) bad grade clears, and is
// throttled harder - it is a confirmation, not a narration.
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'qc_logic.dart';

enum VoiceCue {
  noFace,
  tooClose,
  eyesNotVisible,
  aligned,
  recStarted,
  recStopped,

  /// Face present but too far away (build29, item 5): the
  /// framing tier's cue - "move closer". tooClose doubles as
  /// the tier's near cue (the grade channel announces it when
  /// the face is cropped; the tier channel when the distance
  /// alone says so).
  tooFar,
}

class VoiceGuideLogic {
  VoiceGuideLogic({
    this.stableMs = 700,
    this.repeatMs = 10000,
    this.alignedRepeatMs = 15000,
    this.minGapMs = 1200,
  });

  /// A grade must persist this long before it may be spoken.
  final int stableMs;

  /// The same cue is not spoken again within this window.
  final int repeatMs;

  /// The aligned confirmation is throttled harder than bad news.
  final int alignedRepeatMs;

  /// Minimum spacing between any two spoken cues.
  final int minGapMs;

  FaceGrade? _grade;
  int _gradeSinceMs = 0;
  VoiceCue? _lastCue;
  int _lastCueMs = -1 << 30;
  final Map<VoiceCue, int> _cueLastMs = {};

  static VoiceCue? _cueFor(FaceGrade g) => switch (g) {
        FaceGrade.noFace => VoiceCue.noFace,
        FaceGrade.tooClose => VoiceCue.tooClose,
        FaceGrade.eyesNotVisible => VoiceCue.eyesNotVisible,
        FaceGrade.ok => null,
      };

  bool _repeatBlocked(VoiceCue cue, int nowMs) {
    final last = _cueLastMs[cue];
    final window = cue == VoiceCue.aligned ? alignedRepeatMs : repeatMs;
    return last != null && nowMs - last < window;
  }

  VoiceCue? _emit(VoiceCue cue, int nowMs) {
    if (nowMs - _lastCueMs < minGapMs) return null;
    if (_repeatBlocked(cue, nowMs)) return null;
    _lastCue = cue;
    _lastCueMs = nowMs;
    _cueLastMs[cue] = nowMs;
    return cue;
  }

  /// Feed every published face grade (with the page's clock).
  /// Returns the cue to announce, or null to stay silent.
  VoiceCue? onGrade(FaceGrade grade, int nowMs) {
    if (grade != _grade) {
      _grade = grade;
      _gradeSinceMs = nowMs;
      return null; // stability is judged on later feeds
    }
    if (nowMs - _gradeSinceMs < stableMs) return null;
    final cue = _cueFor(grade);
    if (cue != null) return _emit(cue, nowMs);
    // Grade is ok and stable: confirm alignment only when the
    // user is RECOVERING from a bad state that was actually
    // announced (or at least stable-spoken about) - opening the
    // page already facing the camera is not an event.
    if (_lastCue != null && _lastCue != VoiceCue.aligned) {
      return _emit(VoiceCue.aligned, nowMs);
    }
    return null;
  }

  /// Recording start/stop confirmations: immediate, but the
  /// global min-gap and per-cue repeat rules still apply so a
  /// frantic start/stop toggle cannot machine-gun the speaker.
  VoiceCue? onRecordStart(int nowMs) => _emit(VoiceCue.recStarted, nowMs);
  VoiceCue? onRecordStop(int nowMs) => _emit(VoiceCue.recStopped, nowMs);

  FramingTier? _tier;
  int _tierSinceMs = 0;
  bool _tierBadAnnounced = false;

  /// Feed the framing tier of every completed face check
  /// (build29, item 5), with the check's face grade alongside.
  /// Same announcement discipline as onGrade: a tier must be
  /// stable for stableMs before it speaks, repeats are
  /// throttled, and the aligned confirmation fires only when
  /// an announced bad tier clears. One overlap is arbitrated
  /// here: a tier of tooClose while the GRADE is also tooClose
  /// stays silent - the grade channel already announced the
  /// cropped face, and the same words twice in one breath
  /// would be a bug, not emphasis. A distance-only tooClose
  /// (face in frame, grade ok) announces through this channel.
  VoiceCue? onTier(FramingTier? tier, FaceGrade grade, int nowMs) {
    if (tier != _tier) {
      _tier = tier;
      _tierSinceMs = nowMs;
      return null;
    }
    if (tier == null || nowMs - _tierSinceMs < stableMs) return null;
    switch (tier) {
      case FramingTier.tooFar:
        final cue = _emit(VoiceCue.tooFar, nowMs);
        if (cue != null) _tierBadAnnounced = true;
        return cue;
      case FramingTier.tooClose:
        if (grade == FaceGrade.tooClose) return null;
        final cue = _emit(VoiceCue.tooClose, nowMs);
        if (cue != null) _tierBadAnnounced = true;
        return cue;
      case FramingTier.good:
        if (_tierBadAnnounced && _lastCue != VoiceCue.aligned) {
          final cue = _emit(VoiceCue.aligned, nowMs);
          if (cue != null) _tierBadAnnounced = false;
          return cue;
        }
        return null;
    }
  }

  void reset() {
    _grade = null;
    _lastCue = null;
    _lastCueMs = -1 << 30;
    _cueLastMs.clear();
    _tier = null;
    _tierBadAnnounced = false;
  }
}

/// BCP-47 language tag for the app's locale codes (the 11
/// supported locales). TTS voice availability is a DEVICE
/// property - the tag only asks; VoiceGuide checks availability
/// and falls back to haptics when the engine has no such voice.
String ttsLanguageForCode(String code) => switch (code) {
      'zh' => 'zh-CN',
      'zh_Hant' => 'zh-TW',
      'es' => 'es-ES',
      'pt' => 'pt-PT',
      'ja' => 'ja-JP',
      'fr' => 'fr-FR',
      'de' => 'de-DE',
      'it' => 'it-IT',
      'ko' => 'ko-KR',
      'ru' => 'ru-RU',
      _ => 'en-US',
    };

/// Vibration pattern per cue (the always-available channel).
/// Distinct shapes: two mediums for no-face, three lights for
/// too-close, one heavy for eyes-not-visible, a single selection
/// tick for aligned, one medium for record-start, two heavies
/// for record-stop.
List<Future<void> Function()> hapticPatternFor(VoiceCue cue) =>
    switch (cue) {
      VoiceCue.noFace => [HapticFeedback.mediumImpact, HapticFeedback.mediumImpact],
      VoiceCue.tooClose => [
          HapticFeedback.lightImpact,
          HapticFeedback.lightImpact,
          HapticFeedback.lightImpact
        ],
      VoiceCue.eyesNotVisible => [HapticFeedback.heavyImpact],
      VoiceCue.aligned => [HapticFeedback.selectionClick],
      VoiceCue.recStarted => [HapticFeedback.mediumImpact],
      VoiceCue.recStopped => [HapticFeedback.heavyImpact, HapticFeedback.heavyImpact],
      // Two lights for too-far (too-close is three): the pair
      // reads as "come closer" against its sibling's "back off".
      VoiceCue.tooFar => [HapticFeedback.lightImpact, HapticFeedback.lightImpact],
    };

class VoiceGuide {
  final VoiceGuideLogic logic = VoiceGuideLogic();
  FlutterTts? _tts;
  bool _speechReady = false;
  bool _speechDead = false;

  /// Whether speech is currently usable (engine initialised and
  /// a voice for the requested language reported available).
  /// Haptics do not depend on this.
  bool get speechReady => _speechReady;

  /// Initialise the engine for [localeCode] (an app locale code,
  /// e.g. 'zh_Hant'). Safe to call repeatedly; failures mark
  /// speech dead for this session and guidance continues on
  /// haptics alone.
  Future<void> init(String localeCode) async {
    if (_speechDead) return;
    try {
      _tts ??= FlutterTts();
      final tag = ttsLanguageForCode(localeCode);
      await _tts!.setLanguage(tag);
      bool available = true;
      try {
        available = await _tts!.isLanguageAvailable(tag) == true;
      } catch (_) {
        // Some engines throw instead of answering; a successful
        // setLanguage is evidence enough to try speaking.
        available = true;
      }
      _speechReady = available;
      if (!available) _speechDead = true;
    } catch (_) {
      // Missing plugin (tests, unsupported platform) or a dead
      // engine: speech is off, haptics carry on.
      _speechDead = true;
      _speechReady = false;
    }
  }

  /// Announce [cue] with [text]: vibration always, speech when
  /// ready. Never throws.
  Future<void> announce(VoiceCue cue, String text) async {
    try {
      final pattern = hapticPatternFor(cue);
      for (var i = 0; i < pattern.length; i++) {
        if (i > 0) {
          await Future.delayed(const Duration(milliseconds: 160));
        }
        await pattern[i]();
      }
    } catch (_) {}
    if (_speechReady && !_speechDead) {
      try {
        await _tts?.stop();
        await _tts?.speak(text);
      } catch (_) {
        _speechDead = true;
        _speechReady = false;
      }
    }
  }

  Future<void> dispose() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
