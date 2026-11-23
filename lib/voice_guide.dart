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
import 'dart:async';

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

  /// The scene reads dark (build29, item 6): completes the
  /// user's short-phrase set ("Too dark").
  tooDark,

  /// The phone is unsteady (build29, item 6): the gyro
  /// steadiness verdict's cue ("Hold still").
  unsteady,
}

/// How framing guidance is delivered (build29, item 6 - the
/// user's ruling: short English phrases by default).
enum PromptMode {
  /// Short en-US phrases, each at most three words, plus
  /// vibration. Since build31 (item 1) these are the BUNDLED
  /// pre-recorded clips (kCueAudioAssets), not the device TTS
  /// engine - the engine route is dead on the user's handset.
  english,

  /// The app's own localized prompt texts, plus vibration.
  /// Spoken by the device TTS engine when its self-check
  /// passes; the bundled clips are the automatic fallback when
  /// it does not (build31, item 1 - never silence).
  chinese,

  /// Vibration only - speech never attempted.
  vibration,

  /// No guidance at all: no speech, no vibration.
  off,
}

/// Storage code for a prompt mode (SharedPreferences
/// 'prompt_mode').
String promptModeCode(PromptMode mode) => switch (mode) {
      PromptMode.english => 'en',
      PromptMode.chinese => 'zh',
      PromptMode.vibration => 'vibration',
      PromptMode.off => 'off',
    };

/// Parse a stored prompt-mode code; anything unknown lands on
/// the default (english) rather than on silence.
PromptMode promptModeFromCode(String? code) => switch (code) {
      'zh' => PromptMode.chinese,
      'vibration' => PromptMode.vibration,
      'off' => PromptMode.off,
      _ => PromptMode.english,
    };

/// One-time migration from the build26 boolean switch
/// ('voice_guide_enabled') to the prompt mode (build29,
/// item 6): a stored mode code always wins; a legacy OFF was a
/// deliberate opt-out and maps to off; a legacy ON (or no
/// stored value at all - the switch defaulted on) maps to the
/// new default, english phrases.
PromptMode migratePromptMode(
    {String? storedCode, bool? legacyVoiceEnabled}) {
  if (storedCode != null) return promptModeFromCode(storedCode);
  if (legacyVoiceEnabled == false) return PromptMode.off;
  return PromptMode.english;
}

/// The English short-phrase table (build29, item 6): one phrase
/// per cue, each at most three words, spoken with an en-US
/// voice in PromptMode.english. Short is the point - the cue
/// must land while the user is still holding the phone up.
const Map<VoiceCue, String> kEnglishCuePhrases = {
  VoiceCue.noFace: 'No face',
  VoiceCue.tooFar: 'Closer',
  VoiceCue.tooClose: 'Move back',
  VoiceCue.eyesNotVisible: 'Open eyes',
  VoiceCue.tooDark: 'Too dark',
  VoiceCue.unsteady: 'Hold still',
  VoiceCue.aligned: 'Good',
  VoiceCue.recStarted: 'Recording',
  VoiceCue.recStopped: 'Stopped',
};

/// The bundled pre-recorded cue clips (build31, item 1), one
/// per cue, keyed exactly like [kEnglishCuePhrases] - the clip
/// speaks that phrase. Values are relative to the assets/
/// root; the full asset key is 'assets/' + value. The files
/// are declared in pubspec.yaml and played by the native side
/// (MediaPlayer over the 'dizzy_today/cue_audio' channel).
/// These clips are why english mode no longer touches the
/// device TTS engine at all: a Chinese-ROM handset without an
/// en-US voice made build29/30's TTS cues permanently silent
/// (the self-check honestly degraded to vibration-only, which
/// the user experienced as "no voice, ever"). A bundled file
/// cannot be missing a voice pack.
const Map<VoiceCue, String> kCueAudioAssets = {
  VoiceCue.noFace: 'cues/cue_no_face.mp3',
  VoiceCue.tooFar: 'cues/cue_too_far.mp3',
  VoiceCue.tooClose: 'cues/cue_too_close.mp3',
  VoiceCue.eyesNotVisible: 'cues/cue_eyes.mp3',
  VoiceCue.tooDark: 'cues/cue_too_dark.mp3',
  VoiceCue.unsteady: 'cues/cue_unsteady.mp3',
  VoiceCue.aligned: 'cues/cue_aligned.mp3',
  VoiceCue.recStarted: 'cues/cue_rec_started.mp3',
  VoiceCue.recStopped: 'cues/cue_rec_stopped.mp3',
};

/// The audible channel one cue takes (build31, item 1). Pure
/// so the mode -> channel mapping is unit-testable without a
/// platform: english is ALWAYS the bundled audio (TTS is not
/// consulted, even if it would work); chinese is TTS when its
/// self-check passed and the bundled audio when it did not -
/// the fallback is what "never silent" means in code;
/// vibration and off have no audible channel by definition.
enum CueChannel { tts, audio, none }

CueChannel cueChannelFor(
        {required PromptMode mode, required bool ttsReady}) =>
    switch (mode) {
      PromptMode.english => CueChannel.audio,
      PromptMode.chinese =>
        ttsReady ? CueChannel.tts : CueChannel.audio,
      PromptMode.vibration => CueChannel.none,
      PromptMode.off => CueChannel.none,
    };

/// Player for the bundled cue clips: a thin Dart front for
/// the native MediaPlayer on the 'dizzy_today/cue_audio'
/// channel (MainActivity.kt). A new play replaces the clip in
/// flight (the native side resets its player per call), and
/// every failure is swallowed - a missing channel (tests, web,
/// iOS before its native side exists) surfaces as an ordinary
/// catchable future error, the haptic channel has already
/// fired by the time audio runs, and a player error must never
/// throw into the record page. [lastPlayed] and [playOverride]
/// are the test seams (the honesty record of which channel a
/// cue took, mirroring VoiceGuide.lastSpokenText for TTS).
class CueAudioPlayer {
  static const MethodChannel _channel =
      MethodChannel('dizzy_today/cue_audio');
  VoiceCue? lastPlayed;
  Future<void> Function(VoiceCue cue)? playOverride;

  Future<void> play(VoiceCue cue) async {
    lastPlayed = cue;
    final override = playOverride;
    if (override != null) {
      await override(cue);
      return;
    }
    try {
      await _channel.invokeMethod<void>(
          'play', {'asset': 'assets/${kCueAudioAssets[cue]!}'});
    } catch (_) {}
  }

  /// Nothing is held on the Dart side (the native player is
  /// owned by the activity); kept so owners can dispose
  /// symmetrically with the TTS side.
  Future<void> dispose() async {}
}

/// The settings preview's player (build31, item 1): one shared
/// instance, so repeated preview taps replace the clip in
/// flight instead of layering voices.
final CueAudioPlayer sharedCueAudio = CueAudioPlayer();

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

  bool _dark = false;
  int _darkSinceMs = 0;
  bool _shaky = false;
  int _shakySinceMs = 0;

  /// Feed the dark verdict (build29, item 6): a sustained dark
  /// scene speaks "Too dark" under the same stability + repeat
  /// discipline as the face cues.
  VoiceCue? onDark(bool dark, int nowMs) {
    if (dark != _dark) {
      _dark = dark;
      _darkSinceMs = nowMs;
      return null;
    }
    if (!dark || nowMs - _darkSinceMs < stableMs) return null;
    return _emit(VoiceCue.tooDark, nowMs);
  }

  /// Feed the steadiness verdict (build29, item 6): sustained
  /// shaking speaks "Hold still".
  VoiceCue? onShaky(bool shaky, int nowMs) {
    if (shaky != _shaky) {
      _shaky = shaky;
      _shakySinceMs = nowMs;
      return null;
    }
    if (!shaky || nowMs - _shakySinceMs < stableMs) return null;
    return _emit(VoiceCue.unsteady, nowMs);
  }

  void reset() {
    _grade = null;
    _lastCue = null;
    _lastCueMs = -1 << 30;
    _cueLastMs.clear();
    _tier = null;
    _tierBadAnnounced = false;
    _dark = false;
    _shaky = false;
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
      // One long platform buzz for too-dark - the odd one out,
      // like the condition.
      VoiceCue.tooDark => [HapticFeedback.vibrate],
      // An escalating pair for unsteady: light, then medium.
      VoiceCue.unsteady => [HapticFeedback.lightImpact, HapticFeedback.mediumImpact],
    };

class VoiceGuide {
  final VoiceGuideLogic logic = VoiceGuideLogic();

  /// Delivery mode, set by the record page from the persisted
  /// setting before [checkSpeech] runs (build29, item 6).
  PromptMode mode = PromptMode.english;

  /// The bundled-clip player (build31, item 1): the audible
  /// channel in english mode, the fallback channel in chinese
  /// mode. Owned here so its lifecycle follows the guide's.
  final CueAudioPlayer cueAudio = CueAudioPlayer();

  FlutterTts? _tts;
  bool _speechReady = false;
  bool _speechDead = false;
  bool? _ttsAvailable;

  /// The last TTS self-check result (chinese mode only): true
  /// when the engine has the app's voice, false when it does
  /// not (cues then take the bundled-audio fallback), null when
  /// no probe applies - english mode never probes, and
  /// vibration/off never speak. The record page writes this
  /// into the sidecar diagnostics as 'tts_available', so a
  /// silent engine stays a recorded fact (build29, item 6),
  /// now alongside the channel that actually spoke.
  bool? get ttsAvailable => _ttsAvailable;

  // The inter-impact gap of an in-flight announcement, held as
  // a cancellable timer: dispose() must be able to end an
  // announcement the page no longer exists to hear. A naked
  // Future.delayed here outlived the record page and surfaced
  // as a pending timer in the build24 e2e test (build29 fix).
  Timer? _gapTimer;
  Completer<void>? _gapCompleter;
  bool _disposed = false;

  Future<void> _impactGap() {
    final c = Completer<void>();
    _gapCompleter = c;
    _gapTimer = Timer(const Duration(milliseconds: 160), () {
      if (!c.isCompleted) c.complete();
    });
    return c.future;
  }

  /// Test seam: replaces the engine probe in [checkSpeech].
  Future<bool> Function(String tag)? probeOverride;

  /// The last text actually handed to the speech engine - null
  /// when nothing has been spoken by TTS (the bundled-audio
  /// channel, vibration-only delivery, mode off). Exists so
  /// tests can prove WHICH channel a cue took; the audio
  /// channel's counterpart record is [CueAudioPlayer.lastPlayed]
  /// on [cueAudio]. The honesty record for the user is
  /// [speechReady] / [ttsAvailable], which the record page
  /// writes into the sidecar diagnostics.
  String? lastSpokenText;

  /// Whether an audible channel currently exists: a speech
  /// mode is in force and its channel is live - in english
  /// mode the bundled clips (always live), in chinese mode the
  /// TTS engine OR its bundled-audio fallback (one of the two
  /// always live, build31). Haptics do not depend on this.
  bool get speechReady => _speechReady;

  /// The speech self-check (build29, item 6; build31, item 1),
  /// run when the record page opens. What it decides changed
  /// in build31: it no longer decides WHETHER the user hears
  /// anything - the bundled clips guarantee a channel in both
  /// speech modes - only WHICH channel chinese mode prefers.
  /// English mode does not probe at all: its channel is the
  /// bundled audio by construction, and the engine is never
  /// created. Chinese mode probes the app locale's voice as
  /// before and remembers the result in [ttsAvailable]; a
  /// failed probe routes cues to the clips instead of to
  /// silence. Vibration and off modes need no speech and
  /// report false without probing. Never throws. Returns
  /// whether an audible channel exists.
  Future<bool> checkSpeech(String appLocaleCode) async {
    if (mode == PromptMode.vibration || mode == PromptMode.off) {
      _speechReady = false;
      return false;
    }
    if (mode == PromptMode.english) {
      _speechReady = true;
      return true;
    }
    final tag = ttsLanguageForCode(appLocaleCode);
    final bool ok;
    try {
      ok = probeOverride != null
          ? await probeOverride!(tag)
          : await _probeEngine(tag);
    } catch (_) {
      _ttsAvailable = false;
      _speechDead = true;
      _speechReady = true; // the bundled fallback still speaks
      return true;
    }
    _ttsAvailable = ok;
    _speechDead = !ok;
    _speechReady = true;
    return true;
  }

  Future<bool> _probeEngine(String tag) async {
    try {
      _tts ??= FlutterTts();
      await _tts!.setLanguage(tag);
      try {
        return await _tts!.isLanguageAvailable(tag) == true;
      } catch (_) {
        // Some engines throw instead of answering; a successful
        // setLanguage is evidence enough to try speaking.
        return true;
      }
    } catch (_) {
      // Missing plugin (tests, unsupported platform) or a dead
      // engine: speech is unavailable, haptics carry on.
      return false;
    }
  }

  /// Announce [cue]: vibration in every mode except off, then
  /// the audible channel [cueChannelFor] selects - the bundled
  /// clip in english mode, TTS-or-clip in chinese mode (the
  /// caller's localized text is the TTS text; the clip speaks
  /// the English phrase). An engine that dies mid-session
  /// degrades to the clips from this cue on, never to silence.
  /// Never throws.
  Future<void> announce(VoiceCue cue, String localizedText) async {
    if (mode == PromptMode.off) return;
    try {
      final pattern = hapticPatternFor(cue);
      for (var i = 0; i < pattern.length; i++) {
        if (i > 0) {
          await _impactGap();
          if (_disposed) return;
        }
        await pattern[i]();
      }
    } catch (_) {}
    if (_disposed || mode == PromptMode.vibration) return;
    final channel = cueChannelFor(
        mode: mode, ttsReady: _ttsAvailable == true && !_speechDead);
    switch (channel) {
      case CueChannel.none:
        return;
      case CueChannel.audio:
        await cueAudio.play(cue);
        return;
      case CueChannel.tts:
        try {
          lastSpokenText = localizedText;
          await _tts?.stop();
          await _tts?.speak(localizedText);
        } catch (_) {
          _speechDead = true;
          _ttsAvailable = false;
          await cueAudio.play(cue);
        }
        return;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _gapTimer?.cancel();
    final c = _gapCompleter;
    if (c != null && !c.isCompleted) c.complete();
    await cueAudio.dispose();
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
