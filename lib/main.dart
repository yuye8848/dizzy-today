// Dizzy Today? — vertigo attack archive (real local data since
// build10; the demo record list was removed in build24 - empty
// surfaces show real zero counts, never invented records).
// All UI strings come from ARB tables (lib/l10n) via gen-l10n — no hardcoded copy.
// Flow: onboarding -> three-state check-in -> recording (attack / baseline) ->
// back-fill -> archive -> notebook -> doctor view -> real PDF report -> SOS.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PlatformDispatcher, PictureRecorder, ImageByteFormat, Canvas;
import 'dart:math' as math;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:printing/printing.dart';
import 'package:video_player/video_player.dart';
import 'l10n/app_localizations.dart';
import 'analysis_queue.dart';
import 'archive_guard.dart';
import 'content.dart';
import 'report.dart';
import 'iris_capture.dart';
import 'frame_sampling.dart';
import 'iris_recorder.dart';
import 'video_frames.dart';
import 'iris_waveform.dart';
import 'head_pose_view.dart';
import 'replay.dart';
import 'nv21.dart';
import 'qc_logic.dart';
import 'camerax_capture.dart';
import 'voice_guide.dart';
import 'record_store.dart';

/// First-launch language: follow the device system language when it is one
/// of the ten supported locales, otherwise fall back to English. A manual
/// choice in onboarding or Settings overrides this for the session; once a
/// stored preference exists it should win over this default.
Locale systemDefaultLocale() {
  final sys = PlatformDispatcher.instance.locale;
  final lang = sys.languageCode.toLowerCase();
  if (lang == 'zh') {
    // Traditional Chinese system (script Hant, or a TW/HK/MO region) shows
    // Traditional; anything else in Chinese shows Simplified.
    final traditional = sys.scriptCode == 'Hant' ||
        ['TW', 'HK', 'MO'].contains(sys.countryCode?.toUpperCase());
    return traditional
        ? const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')
        : const Locale('zh');
  }
  const supported = {'en', 'es', 'pt', 'ja', 'fr', 'de', 'it', 'ko', 'ru'};
  return Locale(supported.contains(lang) ? lang : 'en');
}

/// Whether the device system language is one we ship. Product rule
/// (user, 2026-11-11): EVERY user's app language is chosen
/// automatically from the system language on entry - onboarding has
/// no language page at all. A system language outside the supported
/// set falls back to English; anyone can override later in Settings.
bool systemLanguageSupported() {
  final lang = PlatformDispatcher.instance.locale.languageCode.toLowerCase();
  return lang == 'zh' ||
      const {'en', 'es', 'pt', 'ja', 'fr', 'de', 'it', 'ko', 'ru'}.contains(lang);
}

/// Language-option codes used by the pickers; 'zh_Hant' is Traditional Chinese.
Locale localeForCode(String code) => code == 'zh_Hant'
    ? const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')
    : Locale(code);

String codeForLocale(Locale l) =>
    (l.languageCode == 'zh' && l.scriptCode == 'Hant') ? 'zh_Hant' : l.languageCode;

final localeNotifier = ValueNotifier<Locale>(systemDefaultLocale());

/// DHI questionnaire results (record-only). This list is the
/// session cache; the durable copy lives in dhi_results.json via
/// record_store (persisted since the step-9 batch).
final dhiResults = <({DateTime at, int total, List<int> answers})>[];

Tip tipOfTheDay() {
  final now = DateTime.now();
  final day = now.difference(DateTime(now.year)).inDays;
  return tips[day % tips.length];
}

/// Persisted first-run state: after onboarding completes once,
/// later launches go straight to the home screen with the saved
/// language (user request 2026-11-11: no language prompt on every
/// open). The role picker was removed 2026-11-12 (user decision) -
/// the app has exactly one user, the patient.
bool onboardingDone = false;

/// Framing-guidance delivery mode (build26's voice + haptic
/// guidance, reshaped by build29 item 6): short English phrases
/// by default, Chinese voice / vibration-only / off as the user
/// chooses in Settings. Persisted as 'prompt_mode'; the
/// build26 boolean 'voice_guide_enabled' is migrated once by
/// migratePromptMode (voice_guide.dart) and then superseded.
PromptMode promptMode = PromptMode.english;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final p = await SharedPreferences.getInstance();
    onboardingDone = p.getBool('onboarding_done') ?? false;
    final storedMode = p.getString('prompt_mode');
    promptMode = migratePromptMode(
        storedCode: storedMode,
        legacyVoiceEnabled: p.getBool('voice_guide_enabled'));
    if (storedMode == null) {
      // Land the migrated value so the choice is explicit from
      // now on (and a later legacy-key edit cannot resurrect).
      await p.setString('prompt_mode', promptModeCode(promptMode));
    }
    final savedLang = p.getString('locale_code');
    if (savedLang != null) localeNotifier.value = localeForCode(savedLang);
  } catch (_) {}
  // Build24 archive guard (items C/D): version-change backup +
  // record-count plunge latch, before any page can render the
  // archive. Internally failure-proof; the extra try here is a
  // belt over its braces - startup must never depend on it.
  try {
    await runArchiveGuard();
  } catch (_) {}
  runApp(const DizzyApp());
}

Future<void> persistPref(String key, Object value) async {
  try {
    final p = await SharedPreferences.getInstance();
    if (value is bool) {
      await p.setBool(key, value);
    } else if (value is String) {
      await p.setString(key, value);
    } else {
      // Was a silent no-op (audit 2-x): a future int/double pref
      // would have vanished without any sign. Fail loudly instead.
      throw ArgumentError('persistPref: unsupported type ${value.runtimeType}');
    }
  } catch (_) {}
}

/// Route observer for the archive page's reload-on-return
/// (build24 item B): ArchivePage subscribes to the root route and
/// re-reads the store whenever a page pushed above it pops.
final archiveRouteObserver = RouteObserver<PageRoute<dynamic>>();

/// Cross-page tab request (build24 item F): completion pages ask
/// the shell to land on the archive tab ("view in archive") without
/// holding a reference to it. HomeShell consumes and clears it.
final homeTabRequest = ValueNotifier<int?>(null);

void goToArchiveTab(BuildContext context) {
  homeTabRequest.value = 1;
  // Pop ONLY the completion page and let the record chain unwind
  // itself: each parent pops itself when its pushed child
  // completes (RecordPage after BaselineDonePage / BackfillPage,
  // BackfillPage after SavedPage). build24 used
  // popUntil((r) => r.isFirst) here, which raced those deferred
  // self-pops: the sweep removed the parents first, then their
  // pending .then/await continuations popped AGAIN and ate the
  // HomeShell root route - empty navigator, black screen (hit on
  // a real device 2026-11-22, minutes after the build24 install).
  // The parents' self-pops are canPop-guarded since build25, so
  // no future sweep-style pop can re-open this hole either.
  Navigator.of(context).pop();
}

class DizzyApp extends StatelessWidget {
  const DizzyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: localeNotifier,
      builder: (context, locale, _) => MaterialApp(
        onGenerateTitle: (c) => S.of(c).appTitle,
        debugShowCheckedModeBanner: false,
        navigatorObservers: [archiveRouteObserver],
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
          textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
        ),
        home: onboardingDone ? const HomeShell() : const Onboarding(),
      ),
    );
  }
}

// ---------- attack view model (demo data below; real records arrive
// via record_store.dart and are converted with attackFromStored) ----------
class Attack {
  final String dateLabel;
  final int severity; // 0 = not rated
  final String triggerKey; // gettingUp | headTurn | poorSleep | stress | diet | none
  final String recorderKey; // self | family
  final String triKey; // suspected | noneSeen | insufficientQuality
  final StoredAttack? stored; // non-null for real recordings
  const Attack(this.dateLabel, this.severity, this.triggerKey, this.recorderKey, this.triKey,
      {this.stored});
}

Attack attackFromStored(StoredAttack r) => Attack(
      r.dateLabel,
      r.severity,
      r.triggerKey.isEmpty ? 'none' : r.triggerKey,
      r.recorderKey,
      r.triKey,
      stored: r,
    );

// The hardcoded demo attack list (kAttacks) was deleted in
// build24 (item G): through build23 it was the archive's and the
// doctor view's empty-state fallback, i.e. invented records were
// the first thing a new user saw. Empty surfaces now show their
// real (zero) counts. AttackDetail's stored==null branches remain
// as labelled defensive rendering, unreachable from the UI.

String triggerLabel(S s, String k) => switch (k) {
      'gettingUp' => s.trigGettingUp,
      'headTurn' => s.trigHeadTurn,
      'poorSleep' => s.trigPoorSleep,
      'stress' => s.trigStress,
      'diet' => s.trigDiet,
      'weather' => s.trigWeather,
      'skippedMeal' => s.trigSkippedMeal,
      'none' => s.trigNone,
      _ => k,
    };

String recorderLabel(S s, String k) => switch (k) {
      'family' => s.recFamily,
      'self' => s.recSelf,
      // Unknown values stay visible as-is instead of being silently
      // beautified into a normal value (audit 2-6).
      _ => k,
    };
String triLabel(S s, String k) => switch (k) {
      'suspected' => s.triSuspected,
      'noneSeen' => s.triNoneSeen,
      // Default MUST lean to "insufficient quality", never to a
      // negative verdict: an unknown/corrupt key displayed as
      // "no nystagmus seen" would fabricate a clinical negative
      // (audit 2-6).
      _ => s.waveInsufficient,
    };

/// One anatomical direction token -> its display word (build29,
/// item 3). Unknown tokens stay visible as-is (audit 2-6 rule,
/// same as the label helpers above).
String directionWord(S s, String token) => switch (token) {
      'left' => s.dirLeft,
      'right' => s.dirRight,
      'up' => s.dirUp,
      'down' => s.dirDown,
      _ => token,
    };

/// The fast-phase direction segment shown for suspected records
/// (build29, item 3): "Fast-phase direction: Left" /
/// 「快相方向：向右 · 向下」. [anatomicalTokens] comes from
/// anatomicalFastPhaseDirections (iris_capture.dart) - the
/// image-frame directions converted by the mapping the mirror
/// audit derived and the 2026-11-23 directed-gaze baseline
/// adjudicated on device.
String fastPhaseDirectionText(S s, List<String> anatomicalTokens) =>
    '${s.fastPhaseDirection}: '
    '${anatomicalTokens.map((t) => directionWord(s, t)).join(' · ')}';

/// One record's waveform line for the PDF report (build29,
/// item 3: factored out of the report page's _strings closure
/// so the composition is unit-testable). The verdict word now
/// resolves through StoredAttack.triKey - the same read-time
/// invariant every other surface uses - instead of the raw
/// stored tri_display: a qc=poor record whose stored verdict
/// says suspected prints as insufficient quality here too
/// (build26's invariant, previously not applied to the PDF).
/// Suspected records gain the anatomical fast-phase direction;
/// every other verdict prints exactly what it printed before.
String reportWaveLine(S s, StoredAttack a) {
  final w = a.waveSummary;
  if (w == null) return '';
  var line = '${triLabel(s, a.triKey)} · ${s.waveBeats}: ${w['beats_h']} · '
      '${s.irisTestFps}: ${(w['fps'] as num?)?.toStringAsFixed(1) ?? '-'} · '
      '${s.irisTestSigma}: ${(w['sigma_u_h'] as num?)?.toStringAsFixed(4) ?? '-'} u';
  if (a.triKey == 'suspected') {
    final dirs = anatomicalFastPhaseDirections(
        dirHImage: w['dir_h_image'] as String?,
        dirVImage: w['dir_v_image'] as String?);
    if (dirs.isNotEmpty) {
      line = '$line · ${fastPhaseDirectionText(s, dirs)}';
    }
  }
  return line;
}

String durationLabel(S s, String k) => switch (k) {
      'dur1' => s.dur1,
      'dur2' => s.dur2,
      'dur3' => s.dur3,
      'dur4' => s.dur4,
      'justStarted' => s.durJustStarted,
      'hour' => s.durHour,
      'halfDay' => s.durHalfDay,
      'allDay' => s.durAllDay,
      '' => s.trigNone,
      _ => k,
    };

String qcLabel(S s, String code) => switch (code) {
      'good' => s.qcGood,
      'poor' => s.qcPoor,
      _ => s.qcMarginal,
    };

String symptomLabel(S s, String k) => switch (k) {
      'tinnitus' => s.symTinnitus,
      'earFullness' => s.symEarFullness,
      'hearingChange' => s.symHearingChange,
      'nausea' => s.symNausea,
      'headache' => s.symHeadache,
      _ => k,
    };

// ---------- onboarding ----------
class Onboarding extends StatefulWidget {
  const Onboarding({super.key});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int step = 0;
  // Single-role product (user decision 2026-11-12): the role picker
  // is gone - the app is used by the patient themself, recordings are
  // always labelled "self", and family members can still hold the
  // phone during capture (the record UI is unchanged).
  // The language in effect is always the auto system-matched one at
  // this point (or a Settings choice from a previous run); onboarding
  // records it as-is and never asks.
  String langCode = codeForLocale(localeNotifier.value);

  static const langOptions = [
    ('en', 'English'),
    ('zh', '简体中文'),
    ('zh_Hant', '繁體中文'),
    ('es', 'Español'),
    ('pt', 'Português'),
    ('ja', '日本語'),
    ('fr', 'Français'),
    ('de', 'Deutsch'),
    ('it', 'Italiano'),
    ('ko', '한국어'),
    ('ru', 'Русский'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final pages = <Widget>[_guidePage(s), _noticesPage(s), setupPageContent(s)];
    return Scaffold(
      appBar: AppBar(title: Text(s.welcome)),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(value: (step + 1) / pages.length),
            const SizedBox(height: 16),
            // Scrollable: the notices page overflowed the fixed
            // column by 44 px on the user's phone (screenshot
            // 2026-11-12) - tall CJK copy + large font scale.
            Expanded(child: SingleChildScrollView(child: pages[step])),
            if (step < pages.length - 1)
              FilledButton(
                onPressed: () => setState(() => step++),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(s.continueBtn, style: const TextStyle(fontSize: 20)),
                ),
              )
            else
              FilledButton(
                onPressed: () async {
                  await persistPref('onboarding_done', true);
                  await persistPref('locale_code', langCode);
                  onboardingDone = true;
                  if (context.mounted) {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(builder: (_) => const HomeShell()),
                    );
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(s.startUsing, style: const TextStyle(fontSize: 20)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _guidePage(S s) {
    final items = [('1', s.guideP1Title, s.guideP1Sub), ('2', s.guideP2Title, s.guideP2Sub), ('3', s.guideP3Title, s.guideP3Sub)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.howItWorksPatient,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        ...items.map((it) => ListTile(
              leading: CircleAvatar(child: Text(it.$1)),
              title: Text(it.$2, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              subtitle: Text(it.$3),
            )),
      ],
    );
  }

  Widget _noticesPage(S s) => noticesBody(s);
}

/// The notices content, shared by onboarding and the Learn page's
/// Notices entry (which was a dead row through build14, audit 2-3).
/// Static emergency red-flag card (build27 item 6): ONE shared
/// component for the first-generation warning copy, mounted at
/// the first-entry notices, on the SOS (safety) page, and beside
/// the attack recording flow. The text is the settled first-entry
/// warning verbatim (seekCareTitle/seekCareBody, or the short
/// recordSeekCare in compact form) - no new medical content is
/// written here, and the wording discipline of the first
/// generation applies unchanged.
class RedFlagCard extends StatelessWidget {
  final bool compact;
  const RedFlagCard({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    if (compact) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFFDECEA),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [
          const Icon(Icons.warning_amber, color: Color(0xFFE64B35)),
          const SizedBox(width: 8),
          Expanded(
              child: Text(s.recordSeekCare,
                  style: const TextStyle(fontSize: 14))),
        ]),
      );
    }
    return Card(
      color: const Color(0xFFFDECEA),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.warning_amber, color: Color(0xFFE64B35), size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.seekCareTitle,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(s.seekCareBody, style: const TextStyle(fontSize: 16)),
                ]),
          ),
        ]),
      ),
    );
  }
}

Widget noticesBody(S s) {
    final lines = [s.notice1, s.notice2, s.notice3, s.notice4];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.pleaseNote, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        const RedFlagCard(),
        const SizedBox(height: 16),
        ...lines.map((t) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.info_outline),
                const SizedBox(width: 10),
                Expanded(child: Text(t, style: const TextStyle(fontSize: 18))),
              ]),
            )),
      ],
    );
  }

/// The onboarding setup page content (top-level like noticesBody;
/// it used to list three "setup" items - emergency contacts, quick
/// trigger, reminder time - that the app never actually set up, two
/// subtitles even admitted "(prototype: skipped)". It now lists
/// only what IS in effect from the first launch, audit 2-3.)
Widget setupPageContent(S s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.oneTimeSetup, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        ListTile(leading: const Icon(Icons.storage, size: 32),
            title: Text(s.setStorage, style: const TextStyle(fontSize: 20)),
            subtitle: Text(s.setStorageSub)),
        ListTile(leading: const Icon(Icons.language, size: 32),
            title: Text(s.setLanguage, style: const TextStyle(fontSize: 20)),
            subtitle: Text(s.setLanguageSub)),
        ListTile(leading: const Icon(Icons.sos, size: 32),
            title: Text(s.sosTitle, style: const TextStyle(fontSize: 20)),
            subtitle: Text(s.sosHint)),
      ],
    );
}

// ---------- home shell ----------
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;

  @override
  void initState() {
    super.initState();
    homeTabRequest.addListener(_onTabRequest);
    // Build36: app start is a recovery point - analyses whose
    // jobs died with a previous process are re-enqueued here
    // (see recoverPendingAnalyses in analysis_queue.dart).
    unawaited(recoverPendingAnalyses());
  }

  @override
  void dispose() {
    homeTabRequest.removeListener(_onTabRequest);
    super.dispose();
  }

  void _onTabRequest() {
    final t = homeTabRequest.value;
    if (t == null) return;
    homeTabRequest.value = null;
    if (mounted) setState(() => tab = t);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final pages = [const HomePage(), const ArchivePage(), const NotesPage(), const LearnPage(), const SettingsPage()];
    return Scaffold(
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home), label: s.tabHome),
          NavigationDestination(icon: const Icon(Icons.folder_open), label: s.tabArchive),
          NavigationDestination(icon: const Icon(Icons.note_alt), label: s.tabNotes),
          NavigationDestination(icon: const Icon(Icons.school), label: s.tabLearn),
          NavigationDestination(icon: const Icon(Icons.settings), label: s.tabSettings),
        ],
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

/// One row of the build30 home timeline: a check-in event
/// ([checkin] non-null) or an attack record ([attack] non-null).
typedef _DayEntry = ({
  DateTime at,
  Map<String, dynamic>? checkin,
  StoredAttack? attack
});

class _HomePageState extends State<HomePage> {
  // Persisted check-ins (record_store). Through build11 todayState
  // was memory-only, the streak was hardcoded 12 and the header date
  // was a fixed string. Through build29 the day held ONE check-in
  // entry and the first tap replaced the three state buttons with
  // a status card - a noon attack after a calm-morning check-in
  // sat behind a "modify" tap, and a three-attack day kept only
  // one label. Build30: the day is an EVENT LIST (storage v2) and
  // attack recordings merge in at read time.
  Map<String, dynamic> checkins = {};
  // All stored attack-mode records (newest first). Today's are
  // merged into the timeline below; their day keys also join the
  // streak's active-day set - a recorded attack used to write an
  // 'attack' check-in, which is what kept such days on the
  // streak, and the read-time merge keeps that semantics without
  // a second write (single source of truth: record_store).
  List<StoredAttack> attackRecords = const [];
  bool ciLoaded = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final all = await loadCheckins();
    final records = await loadAttacks();
    if (!mounted) return;
    setState(() {
      checkins = all;
      attackRecords = records;
      ciLoaded = true;
    });
  }

  /// Today's check-in events, oldest first (a v1 day reads as one
  /// event via checkinEventsForDay).
  List<Map<String, dynamic>> get _todayEvents =>
      checkinEventsForDay(checkins, DateTime.now());

  /// Today's attack records, oldest first for the timeline.
  List<StoredAttack> get _todayAttacks {
    final now = DateTime.now();
    return [
      for (final r in attackRecords)
        if (r.startedAt.year == now.year &&
            r.startedAt.month == now.month &&
            r.startedAt.day == now.day)
          r,
    ]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  }

  /// Active days for the streak: check-in days (>= 1 event)
  /// merged with attack-record days.
  Set<String> get _activeDayKeys => {
        for (final e in checkins.entries)
          if (checkinEventsOf(e.value).isNotEmpty) e.key,
        for (final r in attackRecords) checkinDayKey(r.startedAt),
      };

  Future<void> _appendCheckin(Map<String, dynamic> entry) async {
    final now = DateTime.now();
    final key = checkinDayKey(now);
    final full = {...entry, 'ts': now.millisecondsSinceEpoch};
    final prev = checkins[key];
    setState(() {
      checkins[key] = [...checkinEventsOf(prev), full];
    });
    // The optimistic UI must not survive a failed write (audit 3-1):
    // roll back and say so instead of showing a phantom check-in.
    final ok = await appendCheckin(now, full);
    if (!ok && mounted) {
      setState(() {
        if (prev == null) {
          checkins.remove(key);
        } else {
          checkins[key] = prev;
        }
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(S.of(context).saveFailed)));
    }
  }

  /// Per-event undo (build30): removes exactly the tapped event,
  /// replacing the old whole-day reset. Attack rows are NOT
  /// removable here - records are managed from the archive.
  Future<void> _removeCheckinEvent(Map<String, dynamic> event) async {
    final now = DateTime.now();
    final key = checkinDayKey(now);
    final ts = (event['ts'] as num?)?.toInt();
    final prev = checkins[key];
    setState(() {
      final kept = [...checkinEventsOf(prev)];
      final i = kept.indexWhere((e) => (e['ts'] as num?)?.toInt() == ts);
      if (i >= 0) kept.removeAt(i);
      if (kept.isEmpty) {
        checkins.remove(key);
      } else {
        checkins[key] = kept;
      }
    });
    final ok = await removeCheckinEvent(now, ts);
    if (!ok && mounted) {
      setState(() {
        if (prev == null) {
          checkins.remove(key);
        } else {
          checkins[key] = prev;
        }
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(S.of(context).saveFailed)));
    }
  }

  /// Today's merged timeline: check-in events and attack records
  /// interleaved by time, oldest first. Attack entries come from
  /// the record store only - they are never copied into checkins
  /// (build30 item 3, single source of truth).
  List<_DayEntry> get _mergedToday {
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    return <_DayEntry>[
      for (final e in _todayEvents)
        (
          at: ((e['ts'] as num?)?.toInt() ?? 0) > 0
              ? DateTime.fromMillisecondsSinceEpoch((e['ts'] as num).toInt())
              : dayStart,
          checkin: e,
          attack: null,
        ),
      for (final r in _todayAttacks)
        (at: r.startedAt, checkin: null, attack: r),
    ]..sort((a, b) => a.at.compareTo(b.at));
  }

  String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _stateLabel(S s, String? state) => switch (state) {
        'none' => s.notDizzy,
        'mild' => s.aBitDizzy,
        'attack' => s.attack,
        // Unknown values stay visible as-is (audit 2-6).
        _ => state ?? '',
      };

  /// The one-line day summary: attacks today (from records), the
  /// latest attack's time, and the current state = the latest
  /// timeline entry of either kind.
  String _summaryText(S s) {
    final attacks = _todayAttacks;
    final parts = <String>[s.todaySummaryAttacks(attacks.length)];
    if (attacks.isNotEmpty) {
      parts.add(s.todaySummaryLast(_hhmm(attacks.last.startedAt)));
    }
    final merged = _mergedToday;
    if (merged.isNotEmpty) {
      final last = merged.last;
      parts.add(s.todaySummaryCurrent(last.checkin != null
          ? _stateLabel(s, last.checkin!['state'] as String?)
          : s.attack));
    }
    return parts.join(' · ');
  }

  /// The mild event's detail fields, shown on its timeline row
  /// (through build29 these rendered on the status card; the
  /// fields must never be write-only - audit 3-4).
  String _mildDetail(S s, Map<String, dynamic> e) {
    final parts = <String>[
      if (e['severity'] is num)
        '${s.severityLabel}: ${(e['severity'] as num).toInt()}/5',
      if ((e['trigger'] as String? ?? '').isNotEmpty)
        '${s.triggerLabel}: ${triggerLabel(s, e['trigger'] as String)}',
      if ((e['duration'] as String? ?? '').isNotEmpty)
        '${s.howLongLast}: ${durationLabel(s, e['duration'] as String)}',
    ];
    return parts.join(' · ');
  }

  Widget _stateButton(String label, Color color, VoidCallback onTap) {
    return FilledButton(
      style: FilledButton.styleFrom(
          backgroundColor: color,
          padding: const EdgeInsets.symmetric(vertical: 16)),
      onPressed: onTap,
      child: Text(label,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
    );
  }

  Widget _timelineRow(S s, _DayEntry entry) {
    final checkin = entry.checkin;
    if (checkin != null) {
      final detail =
          checkin['state'] == 'mild' ? _mildDetail(s, checkin) : '';
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_hhmm(entry.at),
                style: const TextStyle(fontSize: 15, color: Colors.black54)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_stateLabel(s, checkin['state'] as String?),
                      style: const TextStyle(fontSize: 16)),
                  if (detail.isNotEmpty)
                    Text(detail,
                        style: const TextStyle(
                            fontSize: 14, color: Colors.black54)),
                ],
              ),
            ),
            // Per-event undo (build30 item 4). Attack rows have no
            // undo here - records are managed from the archive.
            TextButton(
              onPressed: () => _removeCheckinEvent(checkin),
              child: Text(s.undoCheckin),
            ),
          ],
        ),
      );
    }
    final r = entry.attack!;
    // A still-analysing or unfinished record shows its lifecycle
    // state, never a verdict chip (build24 item A rule, same as
    // the archive cards).
    final Widget trailing = r.isAnalyzing
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.stateAnalyzing,
                  style:
                      const TextStyle(fontSize: 13, color: Colors.black54)),
              // Build36 (item D): countdown beside the state
              // while the job is queued or running.
              AnalysisCountdownLine(
                  stamp: r.stamp, fallbackAnchor: r.landedAt),
            ],
          )
        : r.isUnfinished
            ? Text(s.stateUnfinished,
                style: const TextStyle(fontSize: 13, color: Colors.black54))
            : Chip(
                label: Text(triLabel(s, r.triKey),
                    style: const TextStyle(fontSize: 13)),
                visualDensity: VisualDensity.compact,
              );
    return InkWell(
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(
              builder: (_) => AttackDetail(attack: attackFromStored(r))))
          .then((_) => _reload()),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          // Build39: centre, not start - the verdict Chip is
          // taller than the text line, so top alignment left the
          // chip's centre ~8.5 px below the label's centre.
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(_hhmm(entry.at),
                style: const TextStyle(fontSize: 15, color: Colors.black54)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(s.timelineAttackRecord,
                  style: const TextStyle(fontSize: 16)),
            ),
            trailing,
          ],
        ),
      ),
    );
  }

  String _todayLabel(BuildContext context) {
    final n = DateTime.now();
    final loc = Localizations.localeOf(context);
    try {
      final wd = DateFormat('EEEE', loc.toString()).format(n);
      if (loc.languageCode == 'zh') return '${n.month} 月 ${n.day} 日，$wd';
      return '$wd, ${DateFormat('MMMM d', loc.toString()).format(n)}';
    } catch (_) {
      return '${n.year}-${n.month}-${n.day}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.appTitle)),
      // Build17: the home column (header + state buttons + tip
      // card + baseline/note buttons + SOS pinned by a Spacer)
      // overflowed by 69 px on the user's phone viewport - in a
      // release build that is silent clipping of the SOS row. The
      // body now scrolls: the column keeps a minimum height equal
      // to the viewport (so the Spacer still pins SOS to the
      // bottom when everything fits) and grows past it when it
      // does not, instead of overflowing. Build30 keeps this exact
      // structure - only the column's children changed (attack
      // button + state buttons + summary + timeline card).
      // Build20: ConstrainedBox(minHeight:) alone passes an
      // UNBOUNDED maxHeight through to the column, and a Column
      // holding a Spacer (flex child) cannot lay out in unbounded
      // height - debug builds throw "RenderFlex children have
      // non-zero flex but incoming height constraints are
      // unbounded", release builds paint nothing at all (user
      // report 2026-11-22: home body completely blank). The
      // IntrinsicHeight gives the column a finite height - the
      // larger of the viewport minimum and its intrinsic content
      // height - so the Spacer takes only the real leftover and
      // collapses to zero when the content outgrows the viewport.
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            Text(_todayLabel(context), style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 6),
            Text(s.dizzyTodayQ, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(ciLoaded ? s.streak(streakFromDayKeys(_activeDayKeys, DateTime.now())) : ''),
            const SizedBox(height: 24),
            // Build30: the attack button is ALWAYS on the home
            // page at full size, whatever today's check-ins say.
            // Through build29 the first check-in of the day
            // replaced the state buttons with a status card, so
            // recording an attack first meant undoing the
            // morning's check-in - one tap too many at the worst
            // moment.
            _bigStateButton(s.attackRecordStart, const Color(0xFFE64B35), () => _startRecording(context)),
            // The two state buttons stay available all day:
            // every tap appends one timestamped event to today's
            // timeline below.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _stateButton(s.notDizzy, const Color(0xFF4DBBD5), () => _appendCheckin({'state': 'none'}))),
                const SizedBox(width: 12),
                Expanded(child: _stateButton(s.aBitDizzy, const Color(0xFFE8A13A), () => _mildLog(context))),
              ],
            ),
            const SizedBox(height: 16),
            if (ciLoaded) ...[
              Text(_summaryText(s), style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.todayTimeline, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      if (_mergedToday.isEmpty)
                        Text(s.todayNoEvents, style: const TextStyle(color: Colors.grey, fontSize: 15))
                      else
                        for (final entry in _mergedToday) _timelineRow(s, entry),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Card(
                color: const Color(0xFFF3F6FB),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.lightbulb_outline, color: Color(0xFF3C5488)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.dailyTip, style: const TextStyle(color: Colors.grey, fontSize: 13)),
                        Text(tipOfTheDay().title.pick(codeForLocale(localeNotifier.value)),
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(tipOfTheDay().body.pick(codeForLocale(localeNotifier.value)),
                            style: const TextStyle(fontSize: 15)),
                      ]),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const RecordPage(mode: 'baseline'))),
                icon: const Icon(Icons.videocam),
                label: Text(s.recordBaseline, style: const TextStyle(fontSize: 17)),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 4),
                child: Text(s.baselineHint, style: const TextStyle(color: Colors.grey, fontSize: 14)),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const NoteEditorPage())),
                icon: const Icon(Icons.note_alt),
                label: Text(s.writeNote, style: const TextStyle(fontSize: 17)),
              ),
            ],
            const Spacer(),
            OutlinedButton.icon(
              onLongPress: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SosPage())),
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(s.sosSnack))),
              icon: const Icon(Icons.sos, color: Color(0xFFE64B35)),
              label: Text(s.sosHint, style: const TextStyle(fontSize: 17, color: Color(0xFFE64B35))),
            ),
                ],
              ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bigStateButton(String label, Color color, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: FilledButton(
        style: FilledButton.styleFrom(
            backgroundColor: color, padding: const EdgeInsets.symmetric(vertical: 22)),
        onPressed: onTap,
        child: Text(label, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      ),
    );
  }

  void _mildLog(BuildContext context) {
    final s = S.of(context);
    var sev = 2.0;
    var trig = '';
    var dur = '';
    showModalBottomSheet(
      context: context,
      // Scrollable: at 1.5x font scale the fixed column overflowed
      // by 150 px and pushed Save off-screen (audit 4-3).
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheet) => SingleChildScrollView(
          child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.mildTitle, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text(s.howStrong),
              // Through build11 this slider was wired to a no-op and
              // the chips were inert - the mild log recorded nothing.
              Slider(
                  value: sev,
                  min: 1,
                  max: 5,
                  divisions: 4,
                  label: '${sev.round()}',
                  onChanged: (v) => setSheet(() => sev = v)),
              Text(s.possibleTrigger),
              Wrap(spacing: 8, children: [
                for (final (key, label) in [
                  ('poorSleep', s.trigPoorSleep),
                  ('stress', s.trigStress),
                  ('skippedMeal', s.trigSkippedMeal),
                  ('weather', s.trigWeather),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: trig == key,
                    onSelected: (_) =>
                        setSheet(() => trig = trig == key ? '' : key),
                  ),
              ]),
              const SizedBox(height: 8),
              Text(s.howLong),
              Wrap(spacing: 8, children: [
                for (final (key, label) in [
                  ('justStarted', s.durJustStarted),
                  ('hour', s.durHour),
                  ('halfDay', s.durHalfDay),
                  ('allDay', s.durAllDay),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: dur == key,
                    onSelected: (_) =>
                        setSheet(() => dur = dur == key ? '' : key),
                  ),
              ]),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _appendCheckin({
                    'state': 'mild',
                    'severity': sev.round(),
                    'trigger': trig,
                    'duration': dur,
                  });
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const RecordPage(mode: 'baseline')));
                },
                icon: const Icon(Icons.videocam),
                label: Text(s.alsoRecordEyes),
              ),
              const SizedBox(height: 4),
              FilledButton(
                onPressed: () {
                  Navigator.pop(context);
                  _appendCheckin({
                    'state': 'mild',
                    'severity': sev.round(),
                    'trigger': trig,
                    'duration': dur,
                  });
                },
                child: Text(s.save, style: const TextStyle(fontSize: 19)),
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  void _startRecording(BuildContext context) {
    // Build30: no 'attack' check-in is written on return - the
    // record itself is the day's attack event, and the reload
    // merges it into the timeline from the record store.
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const RecordPage()))
        .then((_) => _reload());
  }
}

// ---------- recording (real camera + gyroscope sidecar) ----------
class GyroSample {
  final int tMs;
  final double x, y, z;
  const GyroSample(this.tMs, this.x, this.y, this.z);
  Map<String, dynamic> toJson() => {'t': tMs, 'x': x, 'y': y, 'z': z};
}

/// Localized name of one voice cue (build26, moved top-level
/// in build31): the record page's spoken texts and the settings
/// cue-preview rows share this one vocabulary.
String cueLabel(S s, VoiceCue cue) => switch (cue) {
      VoiceCue.noFace => s.qcNoFace,
      VoiceCue.tooClose => s.qcTooClose,
      VoiceCue.eyesNotVisible => s.qcEyesClosed,
      VoiceCue.aligned => s.voiceAligned,
      VoiceCue.recStarted => s.voiceRecStarted,
      VoiceCue.recStopped => s.voiceRecStopped,
      VoiceCue.tooFar => s.qcTooFar,
      VoiceCue.tooDark => s.qcDark,
      VoiceCue.unsteady => s.qcShaky,
    };

class RecordPage extends StatefulWidget {
  final String mode; // 'attack' | 'baseline'
  const RecordPage({super.key, this.mode = 'attack'});
  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> {
  bool recording = false;
  int seconds = 0;
  Timer? timer;
  CameraController? cam;
  bool camReady = false;
  final List<GyroSample> gyro = [];
  StreamSubscription<GyroscopeEvent>? gyroSub;
  // Build19: accelerometer alongside the gyroscope, same {t,x,y,z}
  // shape, landed in the same sidecar under 'accel'. The accel
  // series is what lets the head-pose replay anchor pitch/roll to
  // gravity (head_pose.dart); pre-build19 records have gyro only.
  final List<GyroSample> accel = [];
  StreamSubscription<AccelerometerEvent>? accelSub;
  DateTime? recStart;

  // --- L0 quality control state (roadmap step 5) ---
  bool dark = false;      // scene too dark (hysteresis state, build23)
  bool blurry = false;    // Laplacian variance too low
  bool shaky = false;     // gyroscope RMS above steadiness threshold
  // Build23: the face chip is graded, not binary. Pre-build23 it
  // showed ML Kit's faces.isNotEmpty under the label "eyes not
  // found", so an over-close face cropped by the frame edges - the
  // actual blocker - was misreported. gradeFace (qc_logic.dart)
  // names the real blocker: noFace / tooClose / eyesNotVisible / ok.
  // Build26 (workflow A): the chip showed the tracker's
  // EFFECTIVE grade, which is noFace until the first check
  // completes and again whenever the last completed check ages
  // past the tracker's stale limit. Through build25 this field
  // started at FaceGrade.ok - the chip claimed "eyes in frame"
  // before a single frame had been graded, and any stall in
  // the async grading path froze it there (device evidence
  // 2026-11-23: all-green chips over a ceiling-only preview).
  // Build31 (item 2): the tracker is out of the display path.
  // What the chip claims is now a (kind, grade) pair owned by
  // LiveFaceDisplay: [faceGrade] is the stabilised grade (the
  // build29 hysteresis, fed only real completions), and
  // [faceKind] is the presentation state - a stall shows
  // DETECTING with the last grade kept, never a noFace claim
  // fabricated from silence (the build30 failure: the face
  // stayed in frame, the recorded frames analysed clean, and
  // the live chip still cried "no face" once completions
  // gapped past the freshness window under recording load).
  FaceGrade faceGrade = FaceGrade.noFace;
  FaceDisplayKind faceKind = FaceDisplayKind.detecting;
  final LatestCallGate _faceGate = LatestCallGate();
  final LiveFaceDisplay _liveFace = LiveFaceDisplay();
  final QcDiagnostics _qcDiag = QcDiagnostics();
  // Build29 (item 5): live framing distance. The latest
  // completed check's estimate (centimetres, always labelled
  // approximate in the UI) and its tier; the camera's physical
  // focal data when the platform reported it (null -> the
  // nominal-FOV estimate inside estimateDistanceCm).
  double? _distanceCm;
  FramingTier? _framingTier;
  double? _focalMm;
  double? _sensorWidthMm;
  Timer? _qcExpiryTimer;
  // Build26 (workflow C): voice + haptic framing guidance, fed
  // from the same published grades the chips show.
  final VoiceGuide _voice = VoiceGuide();
  bool qcActive = false;  // frame analysis running (mobile only)
  int nFrames = 0, nDark = 0, nBlur = 0, nNoFace = 0, nFaceChecks = 0;
  // Build23 QC plumbing, restructured in build26: one sampled
  // stream frame produces ALL verdicts (luma + blur synchronously,
  // face grade asynchronously on the same frame). Through build25
  // they were published together under a sequence number; build26
  // publishes luma at once and the face grade on completion under
  // a freshness rule, because the joint publish let a slow face
  // check freeze every chip (see qc_logic.dart,
  // FaceVerdictTracker). The dark state runs through hysteresis so
  // the fill light it drives cannot oscillate at the sampler rate.
  final DarkHysteresis _darkHyst = DarkHysteresis();
  // Build23 exposure stabilisation: during preview the sampled
  // means feed an ExposureStabilizer; once auto-exposure has
  // converged it is LOCKED (with focus) so the preview stops
  // hunting and the record tap inherits a stable lock instead of
  // whatever transient the hunting AE held at that instant. The
  // stabiliser is never fed while recording, and the fill state is
  // frozen for the whole clip: a recording's illumination and
  // exposure must not change mid-take (both would be baked into
  // the mp4 the offline chain analyses).
  final ExposureStabilizer _exposure = ExposureStabilizer();
  bool exposureLocked = false;
  bool focusLocked = false;
  // Lock/fill state captured at THIS recording's start, written to
  // the gyro sidecar at stop so a clip's capture conditions stay
  // auditable after the fact.
  bool _recExposureLocked = false;
  bool _recFocusLocked = false;
  bool _recFillOn = false;
  // Build28 (item 7): the frozen fill LEVEL at record start rides
  // beside the legacy bool ('fill_on' = level > 0) in the sidecar.
  int _recFillLevel = 0;
  DateTime lastFrameCheck = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime lastHaptic = DateTime.fromMillisecondsSinceEpoch(0);
  FaceDetector? faceDetector;
  bool faceCheckBusy = false;
  DateTime _faceBusySince = DateTime.fromMillisecondsSinceEpoch(0);
  // ML Kit needs the sensor-compensated rotation; the old code hardcoded
  // rotation90deg, which for most front cameras (sensor 270) feeds the
  // detector an upside-down frame -> "eyes not found" forever (user report
  // 2026-11-11, first-package test). We start from the computed value and,
  // until a face is seen once, self-calibrate through the candidates.
  InputImageRotation faceRotation = InputImageRotation.rotation270deg;
  final Set<InputImageRotation> triedRotations = {};
  int emptyFaceStreak = 0;
  bool faceEverSeen = false;
  String? savedVideoPath;
  // Capture-session token (audit 5-1): _startCapture awaits the iris
  // pipeline and an exposure settle before it starts the video; a
  // stop tap inside that window used to let the start continue
  // behind the already-open next page. Every start/stop/retake bumps
  // the token and the start path re-checks it after each await.
  int _captureToken = 0;
  // Build34 (item 3): the in-flight start sequence, kept so
  // the stop path can let it settle before judging the take
  // (see _settleStartThenStop); [_stopping] latches the stop
  // branch for the duration of that settle, so a second stop
  // tap inside the window cannot run the stop sequence twice.
  Future<void>? _startFuture;
  bool _stopping = false;
  bool videoLive = false; // startVideoRecording actually succeeded

  // --- Build32 (item A): the native CameraX capture session.
  // On Android the page first tries the hand-rolled session
  // (CxSession.kt): Preview + VideoCapture + ImageAnalysis in
  // ONE camera session, so analysis frames keep flowing while
  // the video records - the plugin's image stream starves
  // under recording on the user's handset (build31 evidence).
  // The plugin path below remains complete and takes over
  // wholesale on any failure (and owns iOS entirely): a
  // recording must never be unavailable because the new path
  // failed. [_capturePath] is written to every recording's
  // qc_diag, with the recording-window frame/inference counts
  // that settle which chain actually delivered.
  // Build34 (item 1): the attempt is back ON, but the
  // session is qualified by LIVENESS, never by the bind
  // result: after a successful bind the page counts real
  // frames off the session's own EventChannel, and only
  // >= kCxQualifyFrames inside kCxQualifyWindowMs lights
  // [_cxReady] (see _cxNoteQualifyingFrame). A session that
  // binds and then stays silent - build32's failure exactly -
  // is torn down by the qualification timer and the plugin
  // path takes the page, invisibly to the user. The hard
  // switch (kCxSessionEnabled) remains only as a fuse.
  // Build34 (item 4): the attempt's vital signs are kept for
  // qc_diag - whether the bind returned ok, when the first
  // frame landed relative to the bind, and (filled in by the
  // capture/stop paths) the recording start/finalize/camera-
  // state outcomes - so a session that fails again names its
  // own failure in the sidecar instead of going silent.
  CameraXCapture? _cx;
  bool _cxWanted = false; // platform view mounted (Android attempt)
  bool _cxReady = false; // session QUALIFIED (frames flowing)
  bool _cxFailed = false; // attempt over -> plugin path owns the page
  Timer? _cxWatchdog;
  Timer? _cxQualifyTimer;
  bool? _cxBindOk; // the bind's own report (not readiness)
  int? _cxQualifyAnchorMs; // bind-success moment, gate epoch
  int _cxFramesSinceBind = 0; // frames seen since the bind
  int? _cxFirstFrameMs; // first frame's offset from the bind
  bool? _cxStartOk; // the take's Cx recording-start result
  bool _cxStartFailed = false; // the take had to flip chains
  String? _cxFinalizeError; // the Recorder's Finalize error
  int? _cxCameraStateError; // async camera-open error code
  StreamSubscription<CxFrame>? _cxSub;
  String? _cxVideoPath; // the take's own media file (records in place)
  int _cxRotationDeg = 270; // latest frame's platform-reported rotation
  CapturePath _capturePath = CapturePath.pluginFallback;
  // Recording-window delivery counters for qc_diag: analysis
  // frames received while recording, and the face-check
  // completion count at capture start (the delta at stop is
  // the recording's completed inferences).
  int _recAnalysisFrames = 0;
  int _recFaceChecksAtStart = 0;

  /// A live preview exists on either chain.
  bool get _previewReady => camReady || _cxReady;

  // --- Iris capture (roadmap step 7 wiring): frames collected during
  // recording, analysed on stop, saved as a .wave.json sidecar. ---
  IrisRecorder? irisRec;
  CaptureAnalysis? waveAnalysis;
  StoredAttack? lastDraft; // real record built at stop, indexed via record_store
  // Build24 (item F): the stamp is minted at capture START, not at
  // stop, so the draft meta written when recording begins and the
  // pending/final metas written at stop are one and the same file.
  int? _recStamp;
  // Route A: while the saved mp4 is being frame-extracted and run
  // through the iris pipeline, the page shows an "analysing" state
  // instead of sitting silent (extraction can take seconds to tens
  // of seconds on a long clip).
  bool analyzing = false;
  // Build17: live progress of the offline pass - stage + frames
  // done/total, fed by analyzeRecordedVideo's onProgress callback
  // (build16 showed a bare spinner for minutes with no numbers).
  AnalysisStage? analysisStage;
  int analysisDone = 0;
  int analysisTotal = 0;
  // Elapsed clock for the analyzing UI (build17, user request):
  // ticks once a second while the pass runs so the user can SEE
  // time passing alongside the stage counter - and judge for
  // themselves that the pass is moving, against the 180 s budget.
  Timer? _analysisTimer;
  int analysisElapsedSec = 0;

  /// Estimated seconds left (shared helper etaSecondsFor).
  int? _analysisEtaSec() => etaSecondsFor(
        elapsedSec: analysisElapsedSec,
        stage: analysisStage,
        done: analysisDone,
        total: analysisTotal,
      );

  void _onAnalysisProgress(AnalysisProgress p) {
    if (!mounted) return;
    // Throttle: chunk ticks (<=30-frame steps) and every 5th
    // inference frame are plenty for a readable counter.
    if (p.stage == analysisStage &&
        p.done != p.total &&
        p.done % 5 != 0 &&
        p.done <= analysisDone) {
      return;
    }
    setState(() {
      analysisStage = p.stage;
      analysisDone = p.done;
      analysisTotal = p.total;
    });
  }

  // --- Graded fill light (build11 origin, graded in build28
  // item 7): the screen is the front camera's only light source -
  // no front LED flash exists on phones. Through build27 the fill
  // was binary: the dark verdict switched the application
  // brightness between system and maximum and turned the whole
  // surround bright. Build28 grades it: a FillLightPolicy maps
  // each sampled frame's measured darkness to one of four levels
  // (off / 0.55 / 0.80 / 1.00), and a FillBrightnessRamp walks the
  // applied brightness to the level's target in bounded steps, so
  // a level change is a swell, never a flash. The build23
  // disciplines all stand: the policy is fed only in preview (the
  // sampler's recording early-return keeps it unfed mid-clip),
  // and at record start the level freezes - the ramp snaps to the
  // frozen target before the first video frame, and nothing may
  // move it again until the take ends.
  final FillLightPolicy _fillPolicy = FillLightPolicy();
  FillBrightnessRamp? _fillRamp;
  Timer? _fillTimer;
  bool _fillFrozen = false;
  // The system brightness the fill returns to at level 0, read
  // once at page init (0.5 until the read lands or if it fails;
  // the settle path still calls resetApplicationScreenBrightness,
  // which restores the true system value exactly).
  double _systemBrightness = 0.5;

  /// The ramp, created on first use with the then-known system
  /// brightness as its rest value.
  FillBrightnessRamp _ramp() =>
      _fillRamp ??= FillBrightnessRamp(restValue: _systemBrightness);

  /// Point the ramp at the policy's current level and make sure
  /// the tick timer is running while it has ground to cover.
  void _driveFill() {
    if (_fillFrozen || kIsWeb || !mounted) return;
    final lvl = _fillPolicy.level;
    final target =
        lvl == 0 ? _systemBrightness : FillLightPolicy.brightnessFor(lvl)!;
    final ramp = _ramp();
    ramp.target = target.clamp(0.05, 1.0);
    if (ramp.settled) {
      _settleFill();
      return;
    }
    _fillTimer ??= Timer.periodic(const Duration(milliseconds: 50), (_) {
      final r = _fillRamp;
      if (r == null) return;
      final v = r.step();
      if (v != null) {
        try {
          ScreenBrightness.instance
              .setApplicationScreenBrightness(v)
              .catchError((_) {});
        } catch (_) {}
        if (mounted) setState(() {});
      }
      if (r.settled) _settleFill();
    });
  }

  /// The ramp has arrived: stop ticking, and when the level is 0
  /// hand the brightness back to the system (the ramp's rest value
  /// IS the system value, so the reset is not a step).
  void _settleFill() {
    _fillTimer?.cancel();
    _fillTimer = null;
    if (_fillPolicy.level == 0 && !_fillFrozen) {
      try {
        ScreenBrightness.instance
            .resetApplicationScreenBrightness()
            .catchError((_) {});
      } catch (_) {}
    }
  }

  /// Record-start freeze (build28): the level in force at the tap
  /// is the take's level. The ramp snaps to its target NOW -
  /// _startCapture's settle delay runs before the first video
  /// frame, so the snap is never baked into the clip - and the
  /// frozen flag bars _driveFill for the whole take.
  void _freezeFill() {
    _fillFrozen = true;
    _fillTimer?.cancel();
    _fillTimer = null;
    final ramp = _ramp();
    ramp.snap();
    _recFillLevel = _fillPolicy.level;
    _recFillOn = _recFillLevel > 0;
    if (kIsWeb) return;
    try {
      if (_recFillLevel == 0) {
        ScreenBrightness.instance
            .resetApplicationScreenBrightness()
            .catchError((_) {});
      } else {
        ScreenBrightness.instance
            .setApplicationScreenBrightness(ramp.value)
            .catchError((_) {});
      }
    } catch (_) {}
  }

  /// The take is over: the preview policy resumes from the frozen
  /// level, and the next sampled frame steers it again.
  void _unfreezeFill() {
    _fillFrozen = false;
    _driveFill();
  }

  @override
  void initState() {
    super.initState();
    // Build26: the face-grade expiry tick - re-evaluates the
    // chip as time passes even if no new completion ever
    // arrives to trigger a repaint. Build31 (item 2): what the
    // tick now flips an aged-out grade to is DETECTING (the
    // honest "no fresh data" state), not "no face".
    _qcExpiryTimer =
        Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) _refreshFaceGrade();
    });
    // Build29 (item 4b): diagnostics accounting starts with the
    // page (preview framing included - that is where the
    // guidance does its work) at the honest initial state.
    final initNow = DateTime.now().millisecondsSinceEpoch;
    _qcDiag.reset(initNow);
    _qcDiag.onDisplayKind(faceKind, faceGrade, initNow);
    if (promptMode != PromptMode.off && !kIsWeb) {
      // Build29 (item 6): hand the guide its mode and run the
      // speech self-check for this visit - the result settles
      // long before any recording stops, and the sidecar's
      // qc_diag reports it rather than letting a dead engine
      // pass as a spoken cue. Build31 (item 1): in english
      // mode the check is structural (bundled clips, no probe);
      // in chinese mode the probe picks TTS vs the clip
      // fallback, and qc_diag records the probe as
      // 'tts_available'.
      _voice.mode = promptMode;
      _voice.checkSpeech(codeForLocale(localeNotifier.value));
    }
    // Build28: learn the system brightness once - it is the fill
    // ramp's rest value (where level 0 returns to). If the read
    // lands after the ramp already exists at level 0, re-drive so
    // the rest target tracks the true value.
    if (!kIsWeb) {
      try {
        ScreenBrightness.instance.system.then((v) {
          if (v > 0 && v <= 1) {
            _systemBrightness = v;
            if (_fillRamp != null && _fillPolicy.level == 0) {
              _driveFill();
            }
          }
        }).catchError((_) {});
      } catch (_) {}
    }
    _initCam();
  }

  // Spoken text per cue (build26): the bad-state cues speak the
  // SAME graded strings the chips show - one vocabulary, two
  // channels - and the confirmations have their own short keys.
  // Build31 (item 1): the switch lives in the top-level
  // [cueLabel] so the settings cue-preview page names the cues
  // with the same words.
  String _cueText(S s, VoiceCue cue) => cueLabel(s, cue);

  void _announceCue(VoiceCue? cue) {
    if (cue == null || promptMode == PromptMode.off || !qcActive || !mounted) {
      return;
    }
    _voice.announce(cue, _cueText(S.of(context), cue));
  }

  Future<void> _initCam() async {
    // Build32 (item A): on Android, attempt the native CameraX
    // session first. Mounting the platform view (build() shows
    // it while [_cxWanted]) triggers _onCxViewCreated, which
    // binds the session; a watchdog falls the page back to the
    // plugin path if the view never reports or the bind fails.
    // Build34 (item 1): the attempt is live again, but the
    // bind no longer qualifies the session - the liveness
    // gate in _onCxViewCreated/_cxNoteQualifyingFrame does,
    // on real frames. With the fuse shut
    // (cxSessionAttemptAllowed false) this method is exactly
    // build31's: straight to the plugin init, _cxWanted never
    // set, the platform view never mounted.
    if (!kIsWeb &&
        !_cxFailed &&
        cxSessionAttemptAllowed(isAndroid: Platform.isAndroid)) {
      _cxWanted = true;
      if (mounted) setState(() {});
      _cxWatchdog = Timer(const Duration(seconds: 6), () {
        if (!_cxReady && !_cxFailed) _fallbackToPlugin();
      });
      return;
    }
    await _initCamPlugin();
  }

  /// The platform view exists: create the side channels (face
  /// detector + iris recorder - shared with the plugin path),
  /// bind the session, subscribe to its frames. Any failure is
  /// the plugin path's cue, never a dead page.
  Future<void> _onCxViewCreated(int viewId) async {
    if (_cxFailed || _cxReady) return;
    if (!kCxSessionEnabled) {
      // The fuse: if the hard switch is ever pinned shut
      // again, a stale view report falls back to the plugin
      // path instead of binding. (The view is only mounted
      // while _cxWanted, which the attempt gate keeps false
      // whenever the switch is off - this is the second lock
      // on the same door.)
      _fallbackToPlugin();
      return;
    }
    final cx = CameraXCapture();
    _cx = cx;
    _initQcSideChannels();
    final ok = await cx.startSession();
    // Build34 (item 4): the bind's own report is evidence,
    // kept for qc_diag whatever happens next.
    _cxBindOk = ok;
    if (_cxFailed) {
      // The watchdog fell back while the bind was in flight;
      // the plugin path owns the page now.
      cx.dispose();
      return;
    }
    if (!mounted) {
      cx.dispose();
      return;
    }
    if (!ok) {
      _fallbackToPlugin();
      return;
    }
    // Build34 (item 1): a successful bind is NOT readiness -
    // build32's session bound "successfully" and delivered
    // nothing at all. The session qualifies only when real
    // frames arrive: subscribe now, count them in
    // _cxNoteQualifyingFrame, and let the qualification
    // timer tear the session down if the count never comes.
    // Until then _cxReady stays false, so the page cannot
    // record on an unproven chain.
    _cxQualifyAnchorMs = DateTime.now().millisecondsSinceEpoch;
    _cxFramesSinceBind = 0;
    _cxFirstFrameMs = null;
    _cxSub = cx.frames.listen(_onCxFrame);
    _cxQualifyTimer =
        Timer(const Duration(milliseconds: kCxQualifyWindowMs), () {
      if (!_cxReady && !_cxFailed) _fallbackToPlugin();
    });
  }

  /// Build34 (item 1): one frame's evidence toward the
  /// liveness gate. Runs on every session frame until the
  /// session qualifies; the verdict itself is the pure
  /// [cxGateVerdict], so the boundary cases live in tests,
  /// not in this wiring.
  void _cxNoteQualifyingFrame() {
    final anchor = _cxQualifyAnchorMs;
    if (anchor == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _cxFramesSinceBind++;
    _cxFirstFrameMs ??= now - anchor;
    if (cxGateVerdict(
            framesReceived: _cxFramesSinceBind, elapsedMs: now - anchor) ==
        CxGateState.qualified) {
      _qualifyCx();
    }
  }

  /// The session proved it is alive: it owns the page. This
  /// is the ONLY place _cxReady is set - frame flow lights
  /// it, never the bind.
  void _qualifyCx() {
    _cxQualifyTimer?.cancel();
    _cxWatchdog?.cancel();
    _capturePath = capturePathFor(isAndroid: true, sessionStarted: true);
    qcActive = true;
    if (mounted) setState(() => _cxReady = true);
    _fetchFocal();
  }

  /// The CameraX attempt is over: tear it down and run the
  /// plugin init exactly as builds up to 31 did.
  void _fallbackToPlugin() {
    _cxWatchdog?.cancel();
    _cxQualifyTimer?.cancel();
    if (_cxFailed) return;
    _cxFailed = true;
    _cxWanted = false;
    _cxSub?.cancel();
    _cxSub = null;
    _cx?.dispose();
    _cx = null;
    _capturePath = CapturePath.pluginFallback;
    if (mounted) setState(() {});
    _initCamPlugin();
  }

  /// One CameraX analysis frame: the iris recorder takes every
  /// frame while recording (it self-throttles); the QC sampler
  /// throttles itself. The rotation is the platform-reported
  /// per-frame value - no self-calibration on this chain (the
  /// plugin path's calibration exists because the plugin's
  /// sensor orientation needed second-guessing).
  void _onCxFrame(CxFrame f) {
    // Build34 (item 1): until the session qualifies, every
    // frame is first of all liveness evidence.
    if (!_cxReady && !_cxFailed) _cxNoteQualifyingFrame();
    _cxRotationDeg = f.rotationDegrees;
    if (recording) {
      _recAnalysisFrames++;
      irisRec?.onNv21Frame(f.nv21, f.width, f.height, f.rotationDegrees);
    }
    _onNv21Sample(f.nv21, f.width, f.height, calibrate: false);
  }

  /// ML Kit rotation for the CameraX chain's latest frame.
  InputImageRotation get _cxInputRotation => switch (_cxRotationDeg % 360) {
        90 => InputImageRotation.rotation90deg,
        180 => InputImageRotation.rotation180deg,
        270 => InputImageRotation.rotation270deg,
        _ => InputImageRotation.rotation0deg,
      };

  /// The QC side channels both capture chains share: the ML
  /// Kit face detector (graded verdicts) and the iris recorder
  /// (live frames, best-effort alongside route A).
  void _initQcSideChannels() {
    if (kIsWeb) return;
    faceDetector ??= FaceDetector(
        options: FaceDetectorOptions(
            performanceMode: FaceDetectorMode.fast,
            // Build23: eye-open probabilities feed the graded
            // face verdict (eyesNotVisible); without
            // classification ML Kit reports neither probability.
            enableClassification: true));
    if (irisRec == null) {
      irisRec = IrisRecorder();
      irisRec!.init();
    }
  }

  /// Build29 (item 5): the front camera's physical focal data
  /// for the framing distance estimate. Best-effort and kept
  /// OUT of every startup sequence (see the build29 regression
  /// note in git history): the values are only read when a
  /// face check completes.
  Future<void> _fetchFocal() async {
    try {
      final phys = await cameraFocalPhysical();
      if (phys != null) {
        _focalMm = phys.$1;
        _sensorWidthMm = phys.$2;
      }
    } catch (_) {}
  }

  Future<void> _initCamPlugin() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) return;
      final front = cams.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.front,
          orElse: () => cams.first);
      cam = CameraController(front, ResolutionPreset.medium, enableAudio: false);
      await cam!.initialize();
      try {
        await cam!.lockCaptureOrientation(DeviceOrientation.portraitUp);
      } catch (_) {}
      faceRotation = _computedFaceRotation();
      if (mounted) setState(() => camReady = true);
      // Focus/exposure are NOT locked at page init: locking here
      // metered the unlit scene in the dark (build9). Since build23
      // the lock happens in preview once auto-exposure has CONVERGED
      // on the lit face (the QC sampler feeds an ExposureStabilizer,
      // see _publishLuma), with the capture-start lock in _startCapture
      // kept as the backstop for a fast record tap.
      if (!kIsWeb) {
        _initQcSideChannels();
        try {
          await cam!.startImageStream(_onStreamFrame);
          qcActive = true;
        } catch (_) {}
      }
      // Build29 (item 5): the focal fetch stays after the whole
      // camera sequence (an await between initialize() and
      // startImageStream() raced page dispose ahead of the
      // stream start in build29's regression).
      await _fetchFocal();
    } catch (_) {
      // No camera / permission denied: the mock preview stays.
    }
  }

  // Stream entry point: the iris recorder receives every frame while
  // recording (it self-throttles while the pipeline is busy); the QC
  // sampler below throttles itself to ~2 Hz.
  void _onStreamFrame(CameraImage img) {
    if (recording) {
      _recAnalysisFrames++;
      irisRec?.onFrame(img, cam?.description.sensorOrientation ?? 270);
    }
    if (img.format.group != ImageFormatGroup.yuv420) return;
    // The NV21 conversion is O(frame) - only pay it for frames
    // the sampler will actually take (its own check inside
    // _onNv21Sample stays as the single source of the rule).
    if (DateTime.now().difference(lastFrameCheck).inMilliseconds <
        kQcSamplePeriodMs) {
      return;
    }
    _onNv21Sample(nv21FromYuv420(img), img.width, img.height,
        calibrate: true);
  }

  // Sampled frame analysis at the QC sampler's period
  // (kQcSamplePeriodMs; build26, workflow A): the luminance +
  // blur verdicts are computed synchronously from the Y plane
  // and published IMMEDIATELY; the face grade runs async on
  // the same frame and publishes when it completes, under the
  // LatestCallGate (only the most recently started check may
  // publish). Build31 (item 2): freshness is judged by
  // LiveFaceDisplay on the completion stream itself - a gap
  // in completions presents as DETECTING, never as a verdict.
  // Through build25 all verdicts were hostage to the face
  // check: they published together only when it completed
  // while still the newest sample started, so slow or hung
  // detection froze every chip at its initial value - the
  // 2026-11-23 all-green ceiling.
  // Build32 (item A): the sampler consumes NV21 from EITHER
  // capture chain - the plugin's CameraImage (converted by
  // _onStreamFrame) or the CameraX session's analysis frames
  // (_onCxFrame). [calibrate] is the plugin chain's rotation
  // self-calibration; the CameraX chain reports its rotation
  // per frame and does not need it.
  void _onNv21Sample(Uint8List nv21, int width, int height,
      {required bool calibrate}) {
    final now = DateTime.now();
    if (now.difference(lastFrameCheck).inMilliseconds <
        kQcSamplePeriodMs) {
      return;
    }
    lastFrameCheck = now;
    try {
      final stats = lumaStatsFromYPlane(nv21, width, height, width);
      _publishLuma(stats);
      _runFaceCheck(nv21, width, height, calibrate: calibrate).then((res) {
        if (!mounted || res == null) return;
        final (seq, grade, latencyMs, reading) = res;
        if (!_faceGate.accept(seq)) return; // a newer check owns the chip
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        // Build29 (item 4) + build31 (item 2): the completion
        // feeds LiveFaceDisplay (the hysteresis inside it sees
        // ONLY real results) and the diagnostics (latency +
        // stall accounting); the DISPLAYED state, recomputed
        // in _refreshFaceGrade, is all the chips and the voice
        // guide ever see.
        _liveFace.onCompleted(grade, nowMs);
        _qcDiag.onCheckCompleted(latencyMs, nowMs: nowMs);
        nFaceChecks++;
        if (grade != FaceGrade.ok) nNoFace++;
        _refreshFaceGrade();
        // Build29 (item 5): the same completion carries the
        // framing reading - distance estimate + tier for the
        // chip, and the tier channel of the voice guide.
        if (reading != null) {
          final dist = estimateDistanceCm(
              faceWidthPx: reading.faceWidthPx,
              frameWidthPx: reading.frameWidthPx,
              focalPx: _focalPxFor(reading.frameWidthPx));
          final tier = framingTierFor(
              faceWidthFraction: reading.faceWidthFraction,
              edgeTouch: reading.edgeTouch,
              distanceCm: dist);
          if (dist != _distanceCm || tier != _framingTier) {
            _distanceCm = dist;
            _framingTier = tier;
            if (mounted) setState(() {});
          }
          _announceCue(_voice.logic.onTier(tier, grade, nowMs));
        } else {
          if (_distanceCm != null || _framingTier != null) {
            _distanceCm = null;
            _framingTier = null;
            if (mounted) setState(() {});
          }
          _voice.logic.onTier(null, grade, nowMs);
        }
      });
    } catch (_) {}
  }

  // Publish one sampled frame's synchronous verdicts: counters,
  // dark/blur chip states, fill light and the exposure stabiliser.
  void _publishLuma(LumaStats stats) {
    final frameDark = isDarkFrame(stats.mean, stats.blackFraction);
    final newDark = _darkHyst.update(
        frameDark: frameDark,
        mean: stats.mean,
        blackFraction: stats.blackFraction);
    final isBlur = stats.laplacianVariance < 60;
    nFrames++;
    if (newDark) nDark++;
    if (isBlur) nBlur++;
    if (mounted && (newDark != dark || isBlur != blurry)) {
      setState(() {
        dark = newDark;
        blurry = isBlur;
      });
    } else {
      dark = newDark;
      blurry = isBlur;
    }
    // Build29 (item 6): the dark state feeds the guide's dark
    // channel ("Too dark") under its stability discipline.
    _announceCue(_voice.logic.onDark(
        newDark, DateTime.now().millisecondsSinceEpoch));
    if (recording) {
      // Mid-clip freeze: the fill state and the exposure lock taken
      // at record start hold for the whole take. The sampler keeps
      // publishing chip states and counters, but nothing it sees may
      // change the illumination or the camera's exposure now - both
      // would be baked into the mp4.
      return;
    }
    // Build28 (item 7): the graded fill policy consumes the same
    // per-sample values and steers the brightness ramp. Preview
    // only - the recording early-return above keeps the policy
    // unfed for the whole take, and _freezeFill has additionally
    // barred the drive since the record tap.
    _fillPolicy.update(stats.mean, stats.blackFraction);
    _driveFill();
    final action = _exposure.onSample(stats.mean);
    if (action == ExposureAction.lock) {
      _applyExposureLock(true);
    } else if (action == ExposureAction.unlock) {
      _applyExposureLock(false);
    }
  }

  // Recompute the chip's displayed face state and repaint on
  // change. Called when a check completes and, from a 500 ms
  // timer, as time passes. Build31 (item 2): the state is
  // LiveFaceDisplay's (kind, grade) pair - the kind is a pure
  // function of the completion stream's freshness, so the
  // timer path can only ever move the presentation INTO
  // detecting as data ages, never into a verdict. (Through
  // build30 this path ran the tracker's gradeAt, whose expiry
  // fabricated noFace, through the hysteresis' clock
  // confirmation - silence became a "no face" claim within
  // ~3 s of the completions gapping, which is the build30
  // recording failure.) The voice guide is fed the displayed
  // grade only while the data behind it is fresh: a stall
  // pauses its stability clock instead of feeding it grades
  // nobody measured.
  void _refreshFaceGrade() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final kind = _liveFace.kindAt(nowMs);
    final display = _liveFace.grade;
    if (kind != faceKind || display != faceGrade) {
      faceKind = kind;
      faceGrade = display;
      _qcDiag.onDisplayKind(kind, display, nowMs);
      if (mounted) setState(() {});
    }
    if (kind != FaceDisplayKind.detecting) {
      _announceCue(_voice.logic.onGrade(display, nowMs));
    }
  }

  // Apply (or release) the preview exposure+focus lock and remember
  // the outcome. Order matters with the CameraX plugin: exposure
  // first when locking (its setFocusMode(locked) re-applies the
  // CURRENT exposure mode when that mode is auto - locking focus
  // first would silently clear a just-set AE lock).
  Future<void> _applyExposureLock(bool on) async {
    // Build32: on the CameraX chain the hold is the native
    // metering lock; the flags take its outcome as one unit.
    if (_cxReady && _cx != null) {
      final ok = await _cx!.lockCapture(on);
      if (ok) {
        exposureLocked = on;
        focusLocked = on;
      }
      return;
    }
    if (cam == null || !camReady) return;
    try {
      if (on) {
        await cam!.setExposureMode(ExposureMode.locked);
        exposureLocked = true;
        await cam!.setFocusMode(FocusMode.locked);
        focusLocked = true;
      } else {
        await cam!.setExposureMode(ExposureMode.auto);
        exposureLocked = false;
        await cam!.setFocusMode(FocusMode.auto);
        focusLocked = false;
      }
    } catch (_) {
      // Best-effort: the flags keep whatever the last successful
      // call set, and the sidecar reports those flags.
    }
  }

  InputImageRotation _computedFaceRotation() {
    final so = cam!.description.sensorOrientation;
    final frontCam = cam!.description.lensDirection == CameraLensDirection.front;
    // Portrait-locked capture: device orientation contribution is 0.
    final deg = frontCam ? (so % 360) : ((so - 0) % 360 + 360) % 360;
    return switch (deg) {
      90 => InputImageRotation.rotation90deg,
      180 => InputImageRotation.rotation180deg,
      270 => InputImageRotation.rotation270deg,
      _ => InputImageRotation.rotation0deg,
    };
  }

  // Run one face check under the busy guard and the publish
  // gate's sequence. Returns the (seq, grade) pair for a check
  // that actually ran and produced a grade; null when no check
  // ran (no detector / busy) or grading itself failed. The
  // sequence number is taken only when a check really starts:
  // samples skipped by the busy guard must not advance it, or
  // they would disown the in-flight check's completion.
  /// Focal length in pixels for a frame of [frameWidthPx], from
  /// the camera's physical data when _initCam obtained it
  /// (build29, item 5); null -> estimateDistanceCm's nominal.
  double? _focalPxFor(double frameWidthPx) {
    final f = _focalMm, w = _sensorWidthMm;
    if (f == null || w == null) return null;
    return focalPxFromPhysical(
        focalMm: f, sensorWidthMm: w, frameWidthPx: frameWidthPx);
  }

  Future<(int, FaceGrade, int, FramingReading?)?> _runFaceCheck(
      Uint8List nv21, int width, int height,
      {required bool calibrate}) async {
    if (faceDetector == null) return null;
    // Busy guard with a wedge escape (build26): a processImage
    // call that never returns used to hold this flag forever,
    // silently ending all face grading for the page's lifetime.
    // After 3 s the call is presumed wedged and a new attempt is
    // allowed; the wedged call's late completion is then rejected
    // by the LatestCallGate in _onFrame (a newer check has begun),
    // and the presentation has shown DETECTING (build31) in the
    // meantime - no data, no verdict, honestly labelled.
    if (faceCheckBusy &&
        DateTime.now().difference(_faceBusySince).inMilliseconds < 3000) {
      return null;
    }
    faceCheckBusy = true;
    _faceBusySince = DateTime.now();
    final busyStamp = _faceBusySince;
    final seq = _faceGate.begin();
    // Build29 (item 4b): the check's wall-clock latency rides
    // back with the grade - the sidecar diagnostics are how the
    // next "inference is slow on this handset" report gets
    // numbers instead of impressions.
    final t0 = DateTime.now().millisecondsSinceEpoch;
    try {
      final graded = await _gradeFaceFrame(nv21, width, height,
          calibrate: calibrate);
      return graded == null
          ? null
          : (
              seq,
              graded.$1,
              DateTime.now().millisecondsSinceEpoch - t0,
              graded.$2
            );
    } finally {
      // Clear the busy flag only if this call still owns it: a
      // wedged call that returns after the 3 s escape must not
      // clear the flag of the call that replaced it.
      if (_faceBusySince == busyStamp) faceCheckBusy = false;
    }
  }

  // Grade the face in THIS frame (build23): presence, framing and
  // eye visibility as separate verdicts via gradeFace. Returns null
  // when detection itself could not run (detector error) - the
  // caller then publishes nothing, and the presentation ages into
  // DETECTING under LiveFaceDisplay's freshness rule (build31).
  // The rotation self-calibration is unchanged from the binary era
  // and runs only on the plugin chain ([calibrate]): the CameraX
  // chain's per-frame platform rotation is used as reported.
  Future<(FaceGrade, FramingReading?)?> _gradeFaceFrame(
      Uint8List full, int width, int height,
      {required bool calibrate}) async {
    try {
      // Build31 (item 2): detection runs on a downsampled copy
      // (larger dimension <= 480) - the full 720p conversion +
      // detection every sample was the load half of the live
      // chain's sparsity under recording. Everything below
      // works in the reduced frame's pixel space; gradeFace's
      // tests and the framing fraction are relative, so the
      // reduction changes no verdict's meaning. Build32: the
      // input arrives as NV21 from either capture chain.
      final rotation = calibrate ? faceRotation : _cxInputRotation;
      final ds = downsampleNv21(full, width, height,
          nv21DownsampleFactor(width, height));
      final input = InputImage.fromBytes(
        bytes: ds.bytes,
        metadata: InputImageMetadata(
          size: Size(ds.width.toDouble(), ds.height.toDouble()),
          rotation: rotation,
          format: InputImageFormat.nv21,
          bytesPerRow: ds.width,
        ),
      );
      final faces = await faceDetector!.processImage(input);
      if (faces.isEmpty) {
        emptyFaceStreak++;
        // Self-calibration (plugin chain only): if no face has EVER
        // been seen and this rotation keeps coming back empty, the
        // compensation is wrong for this device - try the next
        // candidate instead of nagging the user.
        if (calibrate && !faceEverSeen && emptyFaceStreak >= 4) {
          triedRotations.add(faceRotation);
          const candidates = [
            InputImageRotation.rotation270deg,
            InputImageRotation.rotation90deg,
            InputImageRotation.rotation0deg,
            InputImageRotation.rotation180deg,
          ];
          for (final r in candidates) {
            if (!triedRotations.contains(r)) {
              faceRotation = r;
              break;
            }
          }
          emptyFaceStreak = 0;
        }
        return (FaceGrade.noFace, null);
      }
      faceEverSeen = true;
      emptyFaceStreak = 0;
      final f = faces.first;
      final bb = f.boundingBox;
      final grade = gradeFace(
        facePresent: true,
        left: bb.left,
        top: bb.top,
        right: bb.right,
        bottom: bb.bottom,
        frameWidth: ds.width.toDouble(),
        frameHeight: ds.height.toDouble(),
        leftEyeOpen: f.leftEyeOpenProbability,
        rightEyeOpen: f.rightEyeOpenProbability,
      );
      // Build29 (item 5): the framing reading rides with the
      // grade - box width in the same (now reduced, build31)
      // frame space gradeFace just used; edgeTouch is exactly
      // the box evidence the tooClose grade fired on.
      return (
        grade,
        FramingReading(
          faceWidthPx: bb.width,
          frameWidthPx: ds.width.toDouble(),
          edgeTouch: grade == FaceGrade.tooClose,
        )
      );
    } catch (_) {
      // Face QC is best-effort: a failed check publishes nothing,
      // and the presentation ages into DETECTING rather than
      // standing on a stale success - or falling to a fabricated
      // "no face" (build31; through build30 the comment here
      // described the tracker expiry that did exactly that).
      return null;
    }
  }

  void _updateSteadiness() {
    if (recStart == null || gyro.isEmpty) return;
    final cutoff = DateTime.now().difference(recStart!).inMilliseconds - 1000;
    double acc = 0;
    int n = 0;
    for (final g in gyro.reversed) {
      if (g.tMs < cutoff) break;
      acc += g.x * g.x + g.y * g.y + g.z * g.z;
      n++;
    }
    if (n == 0) return;
    final rms = math.sqrt(acc / n);
    final isShaky = rms > 0.35;
    if (isShaky != shaky && mounted) setState(() => shaky = isShaky);
    // Build29 (item 6): the steadiness verdict feeds the
    // guide's unsteady channel ("Hold still").
    _announceCue(_voice.logic.onShaky(
        isShaky, DateTime.now().millisecondsSinceEpoch));
    if (isShaky && recording &&
        DateTime.now().difference(lastHaptic).inSeconds >= 2) {
      lastHaptic = DateTime.now();
      HapticFeedback.mediumImpact();
    }
  }

  // QC verdict as a stable code (stored in the record meta); the
  // localized text is derived at display time.
  String _qcCode() {
    if (nFrames == 0) return 'marginal';
    // Build23: the face fraction's denominator is the number of
    // face checks that actually completed (pre-build23 it guessed
    // nFrames ~/ 2 from the old async busy-guard drop rate).
    final fDark = nDark / nFrames, fBlur = nBlur / nFrames, fFace = nNoFace / math.max(1, nFaceChecks);
    if (fDark > 0.5 || fBlur > 0.5 || fFace > 0.5) return 'poor';
    if (fDark > 0.2 || fBlur > 0.2 || fFace > 0.2) return 'marginal';
    return 'good';
  }

  String _qcVerdict(S s) => switch (_qcCode()) {
        'poor' => s.qcPoor,
        'good' => s.qcGood,
        _ => s.qcMarginal,
      };

  /// The framing chip's text (build29, item 5): the approximate
  /// distance - the value itself carries the "approx" marker in
  /// every locale - plus the tier word.
  String _framingText(S s) {
    final tierWord = switch (_framingTier!) {
      FramingTier.tooFar => s.distFar,
      FramingTier.tooClose => s.distClose,
      FramingTier.good => s.distGood,
    };
    return '${s.distApprox(_distanceCm!.round())} · $tierWord';
  }

  @override
  void dispose() {
    timer?.cancel();
    _qcExpiryTimer?.cancel();
    _cxWatchdog?.cancel();
    _cxQualifyTimer?.cancel();
    _cxSub?.cancel();
    _cx?.dispose();
    _voice.dispose();
    _analysisTimer?.cancel();
    gyroSub?.cancel();
    accelSub?.cancel();
    _fillTimer?.cancel();
    // Hand the brightness back if the fill ever lifted it (or a
    // take froze it): resetting when nothing was overridden is a
    // no-op, so the condition errs on the safe side.
    if (_fillRamp != null &&
        (_fillFrozen ||
            _fillPolicy.level > 0 ||
            _fillRamp!.value > _fillRamp!.restValue + 1e-9)) {
      try {
        ScreenBrightness.instance
            .resetApplicationScreenBrightness()
            .catchError((_) {});
      } catch (_) {}
    }
    if (exposureLocked || focusLocked) {
      // Best-effort: never leave the shared camera locked for the
      // next page/session (the controller is disposed right after,
      // so this is belt-and-braces for plugin implementations that
      // keep the lock at camera level).
      if (_cxReady && _cx != null) {
        _cx!.lockCapture(false).catchError((_) => false);
      }
      try {
        cam?.setExposureMode(ExposureMode.auto).catchError((_) {});
        cam?.setFocusMode(FocusMode.auto).catchError((_) {});
      } catch (_) {}
    }
    // Build34 (item 3): stop the image stream only while the
    // controller says it is streaming. startVideoRecording
    // (called without an image callback, as this app does)
    // clears isStreamingImages, so after any real take the
    // unconditional call this used to be threw a
    // CameraException - asynchronously, past the old
    // try/catch, as an unhandled error in dispose. The settle
    // change in _settleStartThenStop is what first made takes
    // actually reach the recording state in the page-level
    // tests and exposed it; on device it was latent noise on
    // every recorded take's page exit.
    try {
      if (cam?.value.isStreamingImages ?? false) {
        cam?.stopImageStream().catchError((_) {});
      }
    } catch (_) {}
    // Same unhandled-async-error shape as stopImageStream above:
    // close() is unawaited, and where the plugin has no host
    // implementation (the page-level tests) its future completes
    // with a MissingPluginException that lands in whatever test
    // happens to be running when it is delivered. Build35's
    // instant stop made the timing land mid-test; the guard is
    // the same one the stream call already carries.
    try {
      faceDetector?.close().catchError((_) {});
    } catch (_) {}
    irisRec?.dispose();
    cam?.dispose();
    super.dispose();
  }

  Future<void> _startCapture() async {
    final token = ++_captureToken;
    gyro.clear();
    accel.clear();
    nFrames = 0; nDark = 0; nBlur = 0; nNoFace = 0; nFaceChecks = 0;
    // Build32: recording-window delivery counters for qc_diag.
    _recAnalysisFrames = 0;
    _recFaceChecksAtStart = nFaceChecks;
    // Build34 (item 4): per-take Cx telemetry starts clean -
    // a previous take's start/finalize outcome must never be
    // credited to this one. (Bind/first-frame/camera-state
    // are session-level and intentionally kept.)
    _cxStartOk = null;
    _cxStartFailed = false;
    _cxFinalizeError = null;
    waveAnalysis = null;
    lastDraft = null;
    // Build24 (item F): write the 'recording'-state draft meta NOW.
    // Through build23 a record existed only once the stop sequence
    // ran - leaving the page mid-take, or the app being killed,
    // left no trace the take had ever happened (the 2026-11-22
    // "baseline didn't save" incident's most likely mechanism).
    // The draft makes the take visible in the archive as
    // "unfinished" from its first second; the stop sequence
    // overwrites the same file with pending, then final, state.
    _recStamp = DateTime.now().millisecondsSinceEpoch;
    await saveMeta(StoredAttack(
      stamp: _recStamp!,
      startedAt: DateTime.now(),
      recordedSeconds: 0,
      mode: widget.mode,
      recorderKey: 'self',
      qcCode: 'marginal',
      waveSummary: const {'analysis_state': 'recording'},
    ));
    if (token != _captureToken) return; // stopped during the write
    // Never inherit the previous clip's path (audit 3-3): it is set
    // only after THIS recording's file has been copied into place.
    savedVideoPath = null;
    videoLive = false;
    // Wait for the iris pipeline spawn to settle before collecting:
    // starting earlier silently collected zero frames in build9
    // (spawn is async; a fast record tap beat it).
    try {
      await irisRec?.ready.timeout(const Duration(seconds: 4));
    } catch (_) {}
    if (token != _captureToken) return; // stopped during the wait
    irisRec?.begin();
    recStart = DateTime.now();
    try {
      gyroSub = gyroscopeEventStream(samplingPeriod: const Duration(milliseconds: 20))
          .listen((e) {
        if (recStart != null) {
          gyro.add(GyroSample(
              DateTime.now().difference(recStart!).inMilliseconds, e.x, e.y, e.z));
          _updateSteadiness();
        }
      }, onError: (_) {});
    } catch (_) {}
    try {
      accelSub = accelerometerEventStream(samplingPeriod: const Duration(milliseconds: 20))
          .listen((e) {
        if (recStart != null) {
          accel.add(GyroSample(
              DateTime.now().difference(recStart!).inMilliseconds, e.x, e.y, e.z));
        }
      }, onError: (_) {});
    } catch (_) {}
    // Build28 (item 7): freeze the fill at the level in force at
    // the tap, snapped to its target before the settle below, so
    // the take's illumination is constant from its first frame.
    _freezeFill();
    // Lock focus/exposure for the take. Build23: the preview
    // stabiliser has normally locked both already, on a CONVERGED
    // exposure; only a record tap that beat the convergence still
    // needs the old settle-and-lock here (if the fill light is on,
    // give auto-exposure a beat to adapt to the lit face first).
    // Either way the state that actually holds at video start is
    // captured into _rec* for the sidecar.
    if (!(exposureLocked && focusLocked)) {
      if (_cxReady && _cx != null) {
        // Build32: the CameraX hold - same settle courtesy for
        // the fill light, then the native metering lock.
        try {
          await Future.delayed(Duration(milliseconds: dark ? 700 : 200));
          if (await _cx!.lockCapture(true)) {
            exposureLocked = true;
            focusLocked = true;
          }
        } catch (_) {}
      } else if (camReady && cam != null) {
        try {
          await Future.delayed(Duration(milliseconds: dark ? 700 : 200));
          await cam!.setExposureMode(ExposureMode.locked);
          exposureLocked = true;
          await cam!.setFocusMode(FocusMode.locked);
          focusLocked = true;
        } catch (_) {}
      }
    }
    _recExposureLocked = exposureLocked;
    _recFocusLocked = focusLocked;
    if (token != _captureToken) return; // stopped during settle/lock
    if (_cxReady && _cx != null) {
      // Build32: the CameraX session records straight into the
      // record's own media file - the stop side needs no temp
      // copy, and route A reads the same path as always.
      var started = false;
      try {
        final dir = await getApplicationDocumentsDirectory();
        final md = Directory('${dir.path}/media/proto');
        await md.create(recursive: true);
        _cxVideoPath = '${md.path}/${_recStamp!}.mp4';
        started = await _cx!.startRecording(_cxVideoPath!);
      } catch (_) {
        started = false;
      }
      // Build34 (item 4): the start's own report is evidence,
      // kept for qc_diag whatever happens next.
      _cxStartOk = started;
      if (started) {
        videoLive = true;
        if (token != _captureToken) {
          // Stop raced the video start: discard the clip
          // nobody owns.
          try {
            await _cx!.stopRecording();
            final p = _cxVideoPath;
            if (p != null) await File(p).delete();
          } catch (_) {}
          videoLive = false;
          _cxVideoPath = null;
        }
      } else {
        // Build34 (item 2): the start HARD GATE. Build32 let
        // a failed start slide - videoLive false, path
        // nulled - and the take ran on regardless, producing
        // a phantom record with no video behind it. A failed
        // Cx start now flips THIS take to the plugin chain on
        // the spot: the session is torn down, the plugin
        // camera initialised and started, and qc_diag names
        // the flip (capture_path plugin_fallback +
        // cx_start_failed). The take's timing and guidance
        // are owned by _toggle and never notice.
        _cxStartFailed = true;
        _cxVideoPath = null;
        _capturePath = takeChainAfterCxStart(cxStartOk: false);
        await _flipCxToPluginForTake();
        if (token == _captureToken) {
          await _startPluginRecording(token);
        }
      }
    } else if (camReady && cam != null) {
      await _startPluginRecording(token);
    }
    // Build34 (item 2): a take whose video never started on
    // EITHER chain is a failed take, declared now - not a
    // "recording" the user performs a gaze protocol for, and
    // not a phantom the stop path files away. (Web keeps its
    // mock flow: no chain exists there by design. A take the
    // user already stopped mid-start belongs to the stop
    // path, not to this gate.)
    if (!kIsWeb && token == _captureToken && !videoLive) {
      await _abortTakeStartFailure();
    }
  }

  /// Build34 (item 2): tear the CameraX session down
  /// mid-start and initialise the plugin camera, so a take
  /// whose native recording start failed can still record -
  /// through the plugin chain. The page-level
  /// [_fallbackToPlugin] is the fire-and-forget cousin used
  /// before any take begins; this one is awaited, because
  /// the take records through the camera it initialises.
  /// Capture-condition honesty: the native metering hold
  /// does not transfer to the fresh plugin camera, so the
  /// lock flags reset - the sidecar must not credit this
  /// take with a lock it never had.
  Future<void> _flipCxToPluginForTake() async {
    // Build34 (item 4): harvest the camera-state error BEFORE
    // teardown - once the session is disposed, its evidence
    // is gone, and the flipped take's qc_diag is exactly
    // where the failure must describe itself.
    try {
      _cxCameraStateError =
          await _cx?.cameraStateError() ?? _cxCameraStateError;
    } catch (_) {}
    _cxWatchdog?.cancel();
    _cxQualifyTimer?.cancel();
    _cxFailed = true;
    _cxReady = false;
    _cxWanted = false;
    _cxSub?.cancel();
    _cxSub = null;
    _cx?.dispose();
    _cx = null;
    exposureLocked = false;
    focusLocked = false;
    _recExposureLocked = false;
    _recFocusLocked = false;
    if (mounted) setState(() {});
    await _initCamPlugin();
  }

  /// Start the plugin chain's video recording, with the
  /// stop-raced-the-start discard the inline branch used to
  /// carry. Leaves [videoLive] false when the start failed -
  /// the hard gate in [_startCapture] decides what a
  /// video-less take means; this helper never hides it.
  Future<void> _startPluginRecording(int token) async {
    if (!(camReady && cam != null)) return;
    try {
      await cam!.startVideoRecording();
      videoLive = true;
    } catch (_) {
      videoLive = false;
    }
    if (token != _captureToken && videoLive) {
      // Stop raced the video start: discard the clip nobody owns.
      try {
        final f = await cam!.stopVideoRecording();
        await File(f.path).delete();
      } catch (_) {}
      videoLive = false;
    }
  }

  /// Build34 (item 2): declare a take whose video never
  /// started. The draft meta goes (the take produced nothing
  /// the archive may hold), the page leaves the recording
  /// state, the fill unfreezes, and a blocking dialog says
  /// plainly that nothing was recorded - the user must not
  /// discover the failure from an empty record afterwards,
  /// and must not keep performing a protocol for a dead
  /// take.
  Future<void> _abortTakeStartFailure() async {
    await gyroSub?.cancel();
    gyroSub = null;
    await accelSub?.cancel();
    accelSub = null;
    irisRec?.end(); // frames dropped with the take
    final stamp = _recStamp;
    _recStamp = null;
    if (stamp != null) await deleteMetaByStamp(stamp);
    timer?.cancel();
    _unfreezeFill();
    if (!mounted) return;
    setState(() {
      recording = false;
      seconds = 0;
    });
    final s = S.of(context);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(s.recordFailedTitle),
        content: Text(s.recordFailedBody),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.done),
          ),
        ],
      ),
    );
  }

  /// Runs the stop sequence. Returns the user-facing summary,
  /// whether the final meta actually reached disk (build24 item
  /// E), and whether the take itself failed (build34 item 3: no
  /// usable video on a healthy store - a failed take, not a save
  /// failure). Through build23 the save outcome travelled inside
  /// the summary string as a trailing clause under a green "saved"
  /// title, where it was effectively invisible. Callers now branch
  /// on [saved]/[takeFailed] structurally.
  Future<({String summary, bool saved, bool takeFailed, int stamp, Future<AnalysisOutcome>? job})> _stopCapture() async {
    await gyroSub?.cancel();
    await accelSub?.cancel();
    // Live-stream frames: through build15 these were the analysis
    // input, but the stream starves ~1 s into every recording
    // (17-20 frames per clip on the user's phone), so route A
    // (2026-11-12) analyses the saved mp4 instead - see below. The
    // live frames remain only as the fallback for platforms where
    // route A does not exist; their recorder counters still land in
    // the sidecar either way.
    final liveFrames = irisRec?.end() ?? const <FrameLandmarks>[];
    final liveStats = irisRec?.stats;
    final s = S.of(context);
    String videoNote = '';
    // Same stamp as the start-of-take draft (item F): the pending
    // meta below overwrites the draft file, it does not add a
    // second record.
    final stamp = _recStamp ?? DateTime.now().millisecondsSinceEpoch;
    Directory? mediaDir;
    if (!kIsWeb) {
      try {
        final dir = await getApplicationDocumentsDirectory();
        mediaDir = Directory('${dir.path}/media/proto');
        await mediaDir.create(recursive: true);
      } catch (_) {}
    }
    // Build32: on the CameraX chain the take already lives at
    // its final path (the session recorded in place); stopping
    // waits for the Recorder's Finalize, so a confirmed stop
    // means a complete mp4 - the mirror of the plugin branch
    // below, minus its temp-file copy.
    var cxStopped = false;
    if (_cxReady && _cx != null && videoLive) {
      final stopRes = await _cx!.stopRecording();
      // Build34 (item 4): the Finalize error is evidence -
      // keep it for qc_diag instead of reading only the bool
      // (build32 threw it away, one reason its failure could
      // not describe itself).
      _cxFinalizeError = stopRes.error;
      final ok = stopRes.ok;
      videoLive = false;
      cxStopped = true;
      if (ok && _cxVideoPath != null) {
        savedVideoPath = _cxVideoPath;
        videoNote = 'video';
      }
      _cxVideoPath = null;
      try {
        await _cx!.lockCapture(false);
      } catch (_) {}
      exposureLocked = false;
      focusLocked = false;
      _exposure.reset();
    }
    if (!cxStopped && camReady && cam != null && cam!.value.isRecordingVideo) {
      try {
        final file = await cam!.stopVideoRecording();
        videoLive = false;
        if (mediaDir != null) {
          final p = '${mediaDir.path}/$stamp.mp4';
          // Assign the path only after the copy is on disk (audit
          // 3-3: the meta used to point at a file that might not
          // exist, and at the PREVIOUS recording's file on retries).
          await File(file.path).copy(p);
          savedVideoPath = p;
        }
        videoNote = 'video';
      } catch (_) {}
      // Release the exposure/focus lock so the next visit to this
      // page meters the scene afresh.
      try {
        await cam!.setExposureMode(ExposureMode.auto);
        exposureLocked = false;
        await cam!.setFocusMode(FocusMode.auto);
        focusLocked = false;
      } catch (_) {}
      _exposure.reset();
    }
    // Build34 (item 4): read the session's camera-state
    // error while the session is still alive - after the
    // page tears it down, the evidence is gone. (The flip
    // path harvests the same value before its teardown.)
    if (_cx != null) {
      try {
        _cxCameraStateError =
            await _cx!.cameraStateError() ?? _cxCameraStateError;
      } catch (_) {}
    }
    // Build34 (item 3): probe the take's video BEFORE anything
    // lands. A path in savedVideoPath is a claim, not a fact -
    // the file must exist and hold bytes. (The Cx chain records
    // in place, so its file can be absent or empty even when
    // the stop reported ok; the plugin chain's copy can have
    // failed silently into the catch above.)
    var videoIntact = false;
    if (savedVideoPath != null) {
      try {
        final vf = File(savedVideoPath!);
        if (await vf.exists()) {
          videoIntact = await vf.length() > 0;
        }
      } catch (_) {}
    }
    // --- Build17: the RECORD lands before the offline analysis.
    // The video file was copied into mediaDir above; index the
    // meta NOW, with the wave summary explicitly marked
    // analysis_state 'pending', and land the gyro sidecar with it.
    // Through build16 the meta was only written after the analysis
    // finished, so leaving the page (or the app being killed)
    // during a multi-minute pass orphaned a video nobody could
    // find in the archive. Build35: the background finisher
    // (analysis_queue.dart) overwrites this entry with the real
    // summary ('done') when the pass completes.
    lastDraft = StoredAttack(
      stamp: stamp,
      startedAt: recStart ?? DateTime.now(),
      recordedSeconds: seconds,
      mode: widget.mode,
      // Single-role product (user decision 2026-11-12): the role
      // picker was removed; every recording is the patient's own.
      // Records saved by earlier builds keep their stored label.
      recorderKey: 'self',
      qcCode: _qcCode(),
      videoPath: savedVideoPath,
      waveSummary: const {'analysis_state': 'pending'},
    );
    // Build34 (item 3): the pending write's result is kept -
    // it is the store-health witness for the integrity
    // verdict below. (Through build33 it was fire-and-forget;
    // only the final write's result travelled.)
    final pendingOk = await saveMeta(lastDraft!);
    if (mediaDir != null) {
      try {
        await File('${mediaDir.path}/$stamp.gyro.json').writeAsString(jsonEncode({
          'mode': widget.mode,
          'samples': gyro.map((g) => g.toJson()).toList(),
          // Build19: accel series rides in the same sidecar. Old
          // readers only look at 'samples' and are unaffected.
          'accel': accel.map((g) => g.toJson()).toList(),
          // Build23: capture conditions at record start - whether
          // exposure/focus were locked for the take and whether the
          // fill light was on. Old readers ignore the extra keys.
          'exposure_locked': _recExposureLocked,
          'focus_locked': _recFocusLocked,
          'fill_on': _recFillOn,
          // Build28 (item 7): the graded fill level frozen for
          // this take (0-3); 'fill_on' above stays as level > 0
          // for older readers.
          'fill_level': _recFillLevel,
          // Build29 (item 4b): live-QC diagnostics for the page
          // session that produced this recording - inference
          // latency distribution, displayed-grade transitions
          // and dwell, and the prompt channel's state. Build31
          // (item 1): 'tts_available' now carries the TTS probe
          // result proper (chinese mode; null in english mode,
          // where the bundled clips speak and no engine is ever
          // probed - the key is then omitted, not faked). Old
          // readers ignore it.
          'qc_diag': _qcDiag.toJson(
              DateTime.now().millisecondsSinceEpoch,
              ttsAvailable: _voice.ttsAvailable,
              promptMode: promptModeCode(promptMode),
              // Build32 (item A): the chain that produced this
              // recording and what it delivered DURING the take -
              // the two numbers the next live-QC report is
              // settled by (the plugin chain's build31 take read
              // frames ~0 / completions ~0 across the recording).
              capturePath: capturePathCode(_capturePath),
              recAnalysisFrames: _recAnalysisFrames,
              recInferencesCompleted: nFaceChecks - _recFaceChecksAtStart,
              // Build34 (item 4): the CameraX attempt's vital
              // signs - bind report, first-frame offset, start
              // result/flip flag, Finalize error, camera-state
              // error. On the plugin chain most stay null and
              // are omitted; after a flip, the harvested values
              // still land, so the failure describes itself.
              cxBindOk: _cxBindOk,
              cxFirstFrameMs: _cxFirstFrameMs,
              cxStartOk: _cxStartOk,
              cxStartFailed: _cxStartFailed,
              cxFinalizeError: _cxFinalizeError,
              cxCameraStateError: _cxCameraStateError),
        }));
      } catch (_) {}
    }
    // Build34 (item 3): the save-integrity verdict. Web has
    // no video by design (mock flow) and keeps the historical
    // path; on device, a healthy store + no intact video is a
    // FAILED TAKE (the chain produced nothing - build32's
    // phantom), while a store that did not answer keeps the
    // build24 reading (the copy may have failed for the same
    // storage reason; the draft stays retryable). The sidecars
    // above and below still land either way - they are the
    // forensic record of the failure, qc_diag included.
    final saveVerdict = kIsWeb
        ? TakeSaveVerdict.intact
        : takeSaveVerdict(videoIntact: videoIntact, storeHealthy: pendingOk);
    final takeFailed = saveVerdict == TakeSaveVerdict.takeFailed;
    final base = videoNote == 'video' ? s.recSummary(seconds, gyro.length) : s.cameraOff;
    final withQc = qcActive ? '$base · ${s.qcVerdict(_qcVerdict(s))}' : base;
    if (!takeFailed) {
      // Build35 (item A): the take has landed (the pending meta
      // above) - the analysis no longer runs inline. It is
      // enqueued on the serial background queue and this method
      // returns NOW: the completion pages open in their
      // "saved - analysing" state and flip in place when the job
      // lands (AnalysisCoordinator.completions), the archive and
      // detail pages refresh from the same event, and the user
      // is free to navigate - or leave the app entirely; a
      // killed app leaves the record 'pending' with its video
      // intact, completable from its detail page.
      final job = AnalysisCoordinator.instance.enqueue(AnalysisJobSpec(
        stamp: stamp,
        mode: widget.mode,
        videoPath: savedVideoPath,
        liveFrames: liveFrames,
        liveStats: liveStats,
        captureQc: _qcCode(),
        onProgress: _onAnalysisProgress,
      ));
      return (
        summary: withQc,
        saved: pendingOk,
        takeFailed: false,
        stamp: stamp,
        job: job
      );
    }
    // A FAILED take (build34 item 3) keeps its build34 flow
    // verbatim below: there is no video to background-analyse,
    // so the failure settles synchronously - the live frames are
    // still analysed for the forensic sidecar, the sidecar still
    // lands, and the pending meta is removed so the record does
    // NOT land.
    // --- Route A: analyse the recorded video file, not the live
    // stream. The mp4 is complete even though the stream starved.
    // When route A ran at all (non-null result), its outcome is
    // authoritative: success -> the extracted frames; failure -> an
    // empty frame list, whose analysis reads insufficientData, with
    // the reason recorded in the sidecar's extract block. The
    // starved live frames are NOT silently substituted (that would
    // dress a ~1 s pre-record window up as the analysis of a 30 s
    // clip). Only where route A is unsupported (null: web, stub)
    // does the legacy live-stream analysis stand.
    // Build17: progress ticks drive the on-screen counter, and the
    // pass carries its own 180 s budget inside analyzeRecordedVideo
    // (it returns a timeout failure VALUE); the 240 s future
    // timeout here is only a backstop for a pass that hangs below
    // the Dart layer entirely.
    var analysisFrames = liveFrames;
    Map<String, dynamic>? extractInfo;
    if (savedVideoPath != null) {
      OfflineIrisResult? off;
      try {
        off = await analyzeRecordedVideo(savedVideoPath!,
                onProgress: _onAnalysisProgress)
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
          // Build17 stage timings + the extracted count under its
          // own name, so a slow pass is diagnosable from the record.
          'extracted_count': off.extractedCount,
          'extract_ms': off.extractMs,
          'infer_ms': off.inferMs,
          // Build22: which native implementation served the pass
          // (sequential codec / fell back / retriever only), so a
          // slow or failed pass is auditable from the record.
          'extract_impl': ?off.extractImpl,
          'duration_ms': off.durationMs,
          'sample_fps': off.sampleFps,
          'frames_used': off.frames.length,
        };
        analysisFrames = off.frames;
      }
    }
    // Always analyse, even with very few frames: analyzeCapture
    // reports insufficientData and the saved page shows the waveform
    // card saying so. Build9 silently dropped the whole card below
    // 10 frames, which read as "the waveform is gone".
    // Build18: the gate's sigma line follows the chain that produced
    // the frames - route A ran (extractInfo set) means offline frames,
    // otherwise the legacy live-stream frames.
    waveAnalysis = analyzeCapture(analysisFrames,
        source: extractInfo != null
            ? FrameSource.offlineFrames
            : FrameSource.liveStream,
        // Build26: the capture's own live-QC code gates the
        // display verdict (qc=poor -> abstention).
        captureQc: _qcCode());
    final sidecar = waveSidecar(analysisFrames, waveAnalysis!,
        mode: widget.mode, recorderStats: liveStats, extract: extractInfo);
    // The waveform sidecar is forensic evidence and lands
    // UNCONDITIONALLY (audit 5-3): through build14 it was nested
    // inside the video-success branch, so a failed video start
    // silently took the iris frames and recorder counters with it.
    if (mediaDir != null) {
      try {
        await File('${mediaDir.path}/$stamp.wave.json')
            .writeAsString(jsonEncode(sidecar));
      } catch (_) {}
    }
    // Build34 (item 3): the failed take must NOT land. Remove
    // the pending meta written above (a single file - it
    // overwrote the start-of-take draft), and drop the
    // in-memory draft so the retry channel has nothing to
    // resurrect: there is no take to retry-save, only a take
    // to re-record. The sidecars stay - they are the failure's
    // forensic record.
    await deleteMetaByStamp(stamp);
    lastDraft = null;
    // The summary no longer carries a save-failure tail (item E):
    // failure is reported by the completion page's blocking state,
    // driven by the structural flag, not by fine print.
    return (
      summary: s.recordFailedBody,
      saved: false,
      takeFailed: true,
      stamp: stamp,
      job: null
    );
  }

  /// Retry for the completion page's blocking failure state
  /// (item E): the final draft is still in memory, so a transient
  /// write failure can be retried without re-recording.
  Future<bool> _retrySaveDraft() async {
    final d = lastDraft;
    if (d == null) return false;
    return saveMeta(d);
  }

  void _toggle() {
    if (!recording) {
      // No camera, no recording: through build14 the flow ran on a
      // mock preview and produced a full backfill/save journey for a
      // video that does not exist (audit block-3 medium).
      if (!kIsWeb && !_previewReady) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(S.of(context).cameraOff)));
        return;
      }
      setState(() {
        recording = true;
        seconds = 0;
      });
      _stopping = false;
      _startFuture = _startCapture();
      _announceCue(_voice.logic
          .onRecordStart(DateTime.now().millisecondsSinceEpoch));
      timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => seconds++));
    } else {
      if (_stopping) return; // a stop is already settling
      _stopping = true;
      _announceCue(_voice.logic
          .onRecordStop(DateTime.now().millisecondsSinceEpoch));
      timer?.cancel();
      _settleStartThenStop();
    }
  }

  /// Build34 (item 3): stop, but only once the start sequence
  /// has settled. A stop tap inside the start window (the
  /// settle/lock awaits) used to bump the capture token at
  /// once, making the start abandon the take mid-flight - and
  /// the stop path then filed a record with no video behind
  /// it. Now the token stays put until the start finishes:
  /// a fast-stopped take still gets its (short) real video
  /// and lands normally, and the integrity verdict in
  /// _stopCapture judges a take that actually ran. If the
  /// start sequence aborted the take itself (item 2's hard
  /// gate - it deleted the draft, left the recording state
  /// and told the user), there is nothing left to stop.
  Future<void> _settleStartThenStop() async {
    try {
      await _startFuture?.timeout(const Duration(seconds: 6));
    } catch (_) {}
    if (!mounted) return;
    if (_recStamp == null) {
      // The start sequence already declared this take over.
      _stopping = false;
      return;
    }
    _captureToken++;
    // The recording flag was never reset anywhere (audit 5-1).
    setState(() {
      recording = false;
      analyzing = true; // build35: covers the landing only - the
      // analysis itself continues in the background queue
      analysisStage = null;
      analysisDone = 0;
      analysisTotal = 0;
      analysisElapsedSec = 0;
    });
    _analysisTimer?.cancel();
    _analysisTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => analysisElapsedSec++);
    });
    _stopCapture().then((res) {
        _analysisTimer?.cancel();
        // Build35 (item A): when the background analysis lands,
        // keep this page's in-memory draft current - if the
        // store blocked the pending write, the completion page's
        // retry must save the FINISHED record, not the stale
        // pending draft it was handed at stop time.
        res.job?.then((outcome) {
          if (outcome.waveSummary != null &&
              lastDraft != null &&
              lastDraft!.stamp == outcome.stamp) {
            lastDraft = outcome.record ??
                lastDraft!.copyWith(waveSummary: outcome.waveSummary);
          }
          if (outcome.analysis != null) waveAnalysis = outcome.analysis;
        });
        // Build28: the take has ended - the fill unfreezes and
        // the preview policy steers it again.
        _unfreezeFill();
        if (!mounted) return;
        setState(() {
          analyzing = false;
          analysisStage = null;
        });
        if (res.takeFailed) {
          // Build34 (item 3): the take produced no video, so
          // there is nothing to backfill and nothing to
          // retry-save - in BOTH modes the blocking failure
          // page is the whole outcome, carrying the
          // take-failure strings (not the save-failure ones:
          // the store is healthy; the take is what failed).
          final fs = S.of(context);
          Navigator.of(context)
              .push(MaterialPageRoute(
                  builder: (_) => BaselineDonePage(
                      summary: null,
                      saved: false,
                      failureTitle: fs.recordFailedTitle,
                      failureBody: fs.recordFailedBody,
                      onRetrySave: null)))
              .then((_) {
            // Same canPop guard as the branches below.
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop(true);
            }
          });
        } else if (widget.mode == 'baseline') {
          Navigator.of(context)
              .push(MaterialPageRoute(
                  builder: (_) => BaselineDonePage(
                      summary: res.summary,
                      saved: res.saved,
                      onRetrySave: _retrySaveDraft,
                      pendingStamp: res.saved ? res.stamp : null)))
              .then((_) {
            // The completion page closed, so this page pops itself
            // to finish the chain - but only while it is still on
            // the stack above the shell. If a sweep already
            // removed this route, canPop() is false by the time
            // this continuation runs, and one more pop would eat
            // the shell's root route (build24 black screen: its
            // popUntil removed this page first, then this very
            // callback popped the root). The mounted check alone
            // cannot see that - the state is disposed a frame
            // later than the continuation runs.
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop(true);
            }
          });
        } else {
          Navigator.of(context)
              .push(MaterialPageRoute(
                  builder: (_) => BackfillPage(
                      summary: res.summary,
                      videoPath: savedVideoPath,
                      wave: null,
                      pendingStamp: res.stamp,
                      draft: lastDraft ??
                          StoredAttack(
                              stamp: DateTime.now().millisecondsSinceEpoch,
                              startedAt: DateTime.now(),
                              recordedSeconds: seconds,
                              mode: widget.mode,
                              recorderKey: 'self'))))
              .then((saved) {
            // Same canPop guard as the baseline branch above:
            // never pop a stack this page no longer sits on.
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop(saved);
            }
          });
        }
      });
  }

  /// "Re-record" used to call the same _toggle as Stop, i.e. it
  /// SAVED the take it promised to discard (audit 2-1). A real
  /// retake throws the current capture away - video file, gyro and
  /// iris frames - and returns the page to its pre-record state.
  Future<void> _retake() async {
    if (!recording) return;
    _captureToken++;
    timer?.cancel();
    await gyroSub?.cancel();
    await accelSub?.cancel();
    irisRec?.end(); // frames dropped with the take
    if (_cxReady && _cx != null && videoLive) {
      // Build32: discard on the CameraX chain - stop the
      // in-place recording and delete its file.
      try {
        await _cx!.stopRecording();
        final p = _cxVideoPath;
        if (p != null) await File(p).delete();
      } catch (_) {}
      _cxVideoPath = null;
      try {
        await _cx!.lockCapture(false);
      } catch (_) {}
      exposureLocked = false;
      focusLocked = false;
      _exposure.reset();
    } else if (camReady && cam != null && cam!.value.isRecordingVideo) {
      try {
        final f = await cam!.stopVideoRecording();
        await File(f.path).delete();
      } catch (_) {}
      try {
        await cam!.setExposureMode(ExposureMode.auto);
        exposureLocked = false;
        await cam!.setFocusMode(FocusMode.auto);
        focusLocked = false;
      } catch (_) {}
      _exposure.reset();
    }
    videoLive = false;
    gyro.clear();
    accel.clear();
    // Item F: an explicit retake discards the take, so its
    // start-of-take draft goes with it - the "unfinished" trace is
    // only for takes the user did NOT deliberately throw away.
    final draftStamp = _recStamp;
    _recStamp = null;
    if (draftStamp != null) await deleteMetaByStamp(draftStamp);
    if (!mounted) return;
    setState(() {
      recording = false;
      seconds = 0;
      nFrames = 0; nDark = 0; nBlur = 0; nNoFace = 0; nFaceChecks = 0;
    });
    // Build28: the discarded take releases the fill freeze too.
    _unfreezeFill();
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).retakeDone)));
  }

  Widget _qcChip(S s, String okLabel, String badLabel, bool bad) {
    return Chip(
      avatar: Icon(bad ? Icons.warning_amber : Icons.check_circle,
          color: bad ? const Color(0xFFE8A13A) : Colors.green),
      label: Text(bad ? badLabel : okLabel),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final mmss =
        '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Scaffold(
      appBar: AppBar(title: Text(widget.mode == 'baseline' ? s.baselineRecording : s.recordingCaregiver)),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.mode != 'baseline') ...[
              const RedFlagCard(compact: true),
              const SizedBox(height: 10),
            ],
            Expanded(
              // Low-light fill surround (build28, graded): the
              // frame around the preview swells toward bright warm
              // white WITH the brightness ramp's fraction - at
              // fraction 0 it is exactly the old dark surround, at
              // 1 exactly the old full fill surround, and it fades
              // between them on the ramp's curve instead of
              // snapping with the level.
              child: Container(
                padding:
                    EdgeInsets.all(16 * (_fillRamp?.fraction ?? 0.0)),
                decoration: BoxDecoration(
                  color: Color.lerp(
                      const Color(0xFF222831),
                      const Color(0xFFFFFDE7),
                      _fillRamp?.fraction ?? 0.0),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF222831),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: _cxWanted
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          // Build32: the CameraX session's own
                          // preview surface (PreviewView,
                          // FILL_CENTER - the cover semantics the
                          // plugin preview had). The fill surround
                          // and every overlay around it are
                          // unchanged; only the surface differs.
                          child: AndroidView(
                            viewType: 'dizzy_today/camerax_preview',
                            onPlatformViewCreated: _onCxViewCreated,
                          ),
                        )
                      : camReady && cam != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: cam!.value.previewSize?.height ?? 480,
                              height: cam!.value.previewSize?.width ?? 640,
                              child: CameraPreview(cam!),
                            ),
                          ),
                        )
                      : Center(
                          child: Text(s.cameraMock,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white70, fontSize: 18)),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                // Build23: graded face chip - the bad label names
                // the actual blocker (no face / too close / eyes
                // not visible), never a blanket "eyes not found".
                // Build31 (item 2): while the completion stream
                // has no fresh result the chip claims DETECTING -
                // a neutral third presentation, neither the green
                // ok nor the amber bad of _qcChip: the last grade
                // is kept in state but not claimed.
                if (qcActive && faceKind == FaceDisplayKind.detecting)
                  Chip(
                    avatar: const Icon(Icons.hourglass_top,
                        color: Colors.grey),
                    label: Text(s.qcDetecting),
                  )
                else
                  _qcChip(
                      s,
                      s.qcEyes,
                      switch (faceGrade) {
                        FaceGrade.tooClose => s.qcTooClose,
                        FaceGrade.eyesNotVisible => s.qcEyesClosed,
                        _ => s.qcNoFace,
                      },
                      qcActive && faceGrade != FaceGrade.ok),
                // Build29 (item 5): approximate distance + framing
                // tier from the latest completed check. Shown only
                // while fresh data says a face is being seen
                // (build31: the face kind, not merely a non-noFace
                // grade - a stale distance next to a DETECTING
                // chip would contradict it).
                if (qcActive &&
                    faceKind == FaceDisplayKind.face &&
                    _framingTier != null &&
                    _distanceCm != null)
                  _qcChip(s, _framingText(s), _framingText(s),
                      _framingTier != FramingTier.good),
                _qcChip(s, s.qcLight, s.qcDark, qcActive && dark),
                _qcChip(s, s.qcSteady, s.qcShaky, shaky),
                if (qcActive && blurry) _qcChip(s, '', s.qcBlurry, true),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              analyzing
                  ? (analysisTotal > 0
                      ? (analysisStage == AnalysisStage.extracting
                          ? s.analyzingExtract(analysisDone, analysisTotal)
                          : s.analyzingFrames(analysisDone, analysisTotal))
                      : s.analyzingVideo)
                  : recording
                      ? s.recordingEllipsis(mmss)
                      : widget.mode == 'baseline'
                          ? s.baselineIntro
                          : s.guidanceNote,
              textAlign: TextAlign.center,
            ),
            if (analyzing) ...[
              const SizedBox(height: 8),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 8),
              // One merged status display (build17): stage counter
              // above, elapsed clock here, rough ETA only when the
              // estimate helper stands behind it.
              Text(
                _analysisEtaSec() == null
                    ? s.analyzingElapsed(analysisElapsedSec)
                    : '${s.analyzingElapsed(analysisElapsedSec)} · ${s.analyzingEta(_analysisEtaSec()!)}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey, fontSize: 14),
              ),
            ],
            if (dark)
              Text(s.lowLightOn, textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFE8A13A), fontSize: 14)),
            if (!_previewReady)
              Text(s.cameraOff, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 13)),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: recording ? Colors.grey : const Color(0xFFE64B35),
                  padding: const EdgeInsets.symmetric(vertical: 20)),
              onPressed: analyzing ? null : _toggle,
              child: Text(
                  analyzing
                      ? s.analyzingVideo
                      : recording
                          ? s.stop
                          : s.start,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            ),
            TextButton(onPressed: recording ? _retake : null, child: Text(s.reRecord)),
          ],
        ),
      ),
    );
  }
}

/// Baseline completion page. Build24 (items E + F): when the
/// final meta did not reach disk this page is a BLOCKING failure
/// state - error icon, failure title, retry button - and the green
/// "saved" presentation is unreachable. Through build23 a failed
/// save still landed here under the green check with the failure
/// demoted to a trailing clause in the summary fine print (the
/// audit's one unconditional defect). On success the page also
/// offers a straight jump to the archive entry.
class BaselineDonePage extends StatefulWidget {
  final String? summary;
  final bool saved;
  final Future<bool> Function()? onRetrySave;
  // Build34 (item 3): a take that FAILED (no video produced)
  // is not a save failure - the store may be perfectly
  // healthy and there is nothing to retry. The failure state
  // then carries the take-failure strings instead of the
  // save-failure ones, and [onRetrySave] is null, which hides
  // the retry button entirely.
  final String? failureTitle;
  final String? failureBody;
  // Build35 (item A): the stamp whose background analysis this
  // page waits on, when the take landed as 'pending'. The page
  // shows its analysing state and flips in place to the verdict
  // when the job completes; null on every pre-build35 path.
  final int? pendingStamp;
  const BaselineDonePage(
      {super.key,
      this.summary,
      this.saved = true,
      this.onRetrySave,
      this.failureTitle,
      this.failureBody,
      this.pendingStamp});
  @override
  State<BaselineDonePage> createState() => _BaselineDonePageState();
}

class _BaselineDonePageState extends State<BaselineDonePage> {
  late bool saved = widget.saved;
  bool retrying = false;
  // Build35 (item A): the analysing state + the settled record
  // the flip lands on.
  bool _analyzing = false;
  StoredAttack? _doneRecord;
  StreamSubscription<AnalysisOutcome>? _analysisSub;
  // Build36 (item D): countdown anchor fallback for a job that
  // has not started yet when the page opens (page-open is
  // within a breath of the stop that queued it).
  final DateTime _openedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    final stamp = widget.pendingStamp;
    if (stamp != null && widget.saved) {
      final settled = AnalysisCoordinator.instance.lastOutcomeFor(stamp);
      if (settled != null) {
        _doneRecord = settled.record;
      } else if (AnalysisCoordinator.instance.isActive(stamp)) {
        _analyzing = true;
        _analysisSub =
            AnalysisCoordinator.instance.completions.listen((o) {
          if (o.stamp != stamp || !mounted) return;
          setState(() {
            _analyzing = false;
            _doneRecord = o.record;
          });
        });
      }
    }
  }

  @override
  void dispose() {
    _analysisSub?.cancel();
    super.dispose();
  }

  Future<void> _retry() async {
    if (retrying) return;
    setState(() => retrying = true);
    var ok = false;
    try {
      ok = await widget.onRetrySave?.call() ?? false;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      retrying = false;
      saved = ok;
    });
    if (!ok) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(S.of(context).saveFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    if (!saved) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.failureTitle ?? s.saveFailedTitle)),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.error, color: Color(0xFFE64B35), size: 72),
              const SizedBox(height: 16),
              Text(widget.failureTitle ?? s.saveFailedTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 21, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(widget.failureBody ?? s.saveFailedBody,
                  textAlign: TextAlign.center),
              if (widget.summary != null) ...[
                const SizedBox(height: 10),
                Text(widget.summary!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.grey, fontSize: 14)),
              ],
              const Spacer(),
              if (widget.onRetrySave != null) ...[
                FilledButton(
                  onPressed: retrying ? null : _retry,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child:
                        Text(s.retrySave, style: const TextStyle(fontSize: 20)),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(s.done, style: const TextStyle(fontSize: 19)),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(s.baselineSaved)),
      // Build36 (item D fix): the wait panel made the fixed
      // column overflow short screens by a few pixels - the
      // body now scrolls when it must and fills (Spacer and
      // all) when it fits, via the min-height constraint.
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.check_circle, color: Color(0xFF2E7D32), size: 72),
            const SizedBox(height: 16),
            Text(s.baselineSavedTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(s.baselineSavedBody, textAlign: TextAlign.center),
            if (widget.summary != null) ...[
              const SizedBox(height: 10),
              Text(widget.summary!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 14)),
            ],
            // Build35 (item A): the analysis is still running in
            // the background - say so, with the ~2-minute hint,
            // and flip to the verdict in place when it lands.
            if (_analyzing) ...[
              const SizedBox(height: 10),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 8),
              Text(s.savedAnalyzingTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(s.analysisPendingHint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.grey, fontSize: 14)),
              // Build36 (item D): the explicit wait-or-background
              // choice, with the live countdown, inside the
              // analysing block. The generic archive/done pair
              // below stays put at all times (settled build24
              // behaviour: the archive entry is present while
              // analysing too).
              if (widget.pendingStamp != null) ...[
                const SizedBox(height: 12),
                AnalysisWaitPanel(
                    stamp: widget.pendingStamp!,
                    fallbackAnchor: _openedAt),
              ],
            ] else if (_doneRecord != null) ...[
              const SizedBox(height: 10),
              Text(triLabel(s, _doneRecord!.triKey),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w600)),
            ],
            const Spacer(),
            OutlinedButton(
              onPressed: () => goToArchiveTab(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(s.viewInArchive, style: const TextStyle(fontSize: 19)),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(s.done, style: const TextStyle(fontSize: 20)),
              ),
            ),
          ],
              ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class BackfillPage extends StatefulWidget {
  final String? summary;
  final String? videoPath;
  final CaptureAnalysis? wave;
  final StoredAttack draft;
  // Build35 (item A): the stamp whose background analysis is
  // running for this record. While it runs, the page shows the
  // analysing hint under the summary; the save below merges
  // against the on-disk record so a done summary that landed
  // meanwhile is never clobbered by this page's pending draft.
  final int? pendingStamp;
  const BackfillPage(
      {super.key,
      this.summary,
      this.videoPath,
      this.wave,
      required this.draft,
      this.pendingStamp});
  @override
  State<BackfillPage> createState() => _BackfillPageState();
}

class _BackfillPageState extends State<BackfillPage> {
  // Through build9 this page was stateless and its chips recorded
  // NOTHING (audit 2026-11-12). Every choice below is written into
  // the record's meta file when the user saves.
  String durationKey = '';
  String triggerKey = '';
  final Set<String> symptomKeys = {};
  int severity = 0; // 0 = not rated

  // Build35 (item A): the background analysis state for this
  // record, and its result when it lands while the form is open.
  bool _analyzing = false;
  CaptureAnalysis? _doneWave;
  StreamSubscription<AnalysisOutcome>? _analysisSub;

  @override
  void initState() {
    super.initState();
    final stamp = widget.pendingStamp;
    if (stamp != null) {
      final settled = AnalysisCoordinator.instance.lastOutcomeFor(stamp);
      if (settled != null) {
        _doneWave = settled.analysis;
      } else if (AnalysisCoordinator.instance.isActive(stamp)) {
        _analyzing = true;
        _analysisSub =
            AnalysisCoordinator.instance.completions.listen((o) {
          if (o.stamp != stamp || !mounted) return;
          setState(() {
            _analyzing = false;
            _doneWave = o.analysis;
          });
        });
      }
    }
  }

  @override
  void dispose() {
    _analysisSub?.cancel();
    super.dispose();
  }

  Widget _choice(String key, String label, String current, void Function(String) set) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 16)),
      selected: current == key,
      onSelected: (_) => setState(() => set(current == key ? '' : key)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.backfillTitle)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (widget.summary != null) ...[
            Text(widget.summary!, style: const TextStyle(color: Colors.grey, fontSize: 14)),
            const SizedBox(height: 12),
          ],
          // Build35 (item A): the analysis runs in the
          // background; the form is not blocked by it, and the
          // saved page flips when the result lands.
          if (_analyzing) ...[
            Row(children: [
              const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 8),
              Text(s.stateAnalyzing,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 4),
            Text(s.analysisPendingHint,
                style: const TextStyle(fontSize: 13, color: Colors.grey)),
            const SizedBox(height: 12),
          ],
          Text(s.howLongLast, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            _choice('dur1', s.dur1, durationKey, (v) => durationKey = v),
            _choice('dur2', s.dur2, durationKey, (v) => durationKey = v),
            _choice('dur3', s.dur3, durationKey, (v) => durationKey = v),
            _choice('dur4', s.dur4, durationKey, (v) => durationKey = v),
          ]),
          const SizedBox(height: 16),
          Text(s.whatTrigger, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            _choice('gettingUp', s.trigGettingUp, triggerKey, (v) => triggerKey = v),
            _choice('headTurn', s.trigHeadTurn, triggerKey, (v) => triggerKey = v),
            _choice('stress', s.trigStress, triggerKey, (v) => triggerKey = v),
            _choice('poorSleep', s.trigPoorSleep, triggerKey, (v) => triggerKey = v),
            _choice('diet', s.trigDiet, triggerKey, (v) => triggerKey = v),
          ]),
          const SizedBox(height: 16),
          Text(s.otherSymptoms, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final (key, label) in [
              ('tinnitus', s.symTinnitus),
              ('earFullness', s.symEarFullness),
              ('hearingChange', s.symHearingChange),
              ('nausea', s.symNausea),
              ('headache', s.symHeadache),
            ])
              FilterChip(
                label: Text(label, style: const TextStyle(fontSize: 16)),
                selected: symptomKeys.contains(key),
                onSelected: (on) => setState(
                    () => on ? symptomKeys.add(key) : symptomKeys.remove(key)),
              ),
          ]),
          const SizedBox(height: 16),
          Text(s.severityLabel, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Row(children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                onPressed: () => setState(() => severity = severity == i ? 0 : i),
                icon: Icon(Icons.circle,
                    size: 30,
                    color: i <= severity
                        ? const Color(0xFFE64B35)
                        : const Color(0xFFD8DCE6)),
              ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(severity == 0 ? s.trigNone : '$severity/5',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, color: Colors.black54)),
            ),
          ]),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () async {
              // Build35 (item A): merge against the record as it
              // stands on disk NOW - if the background analysis
              // finished while this form was open, its done
              // summary must survive the save (the draft this
              // page was built with still says 'pending').
              final current =
                  await loadRecordByStamp(widget.draft.stamp);
              var record = (current ?? widget.draft).copyWith(
                durationKey: durationKey,
                triggerKey: triggerKey,
                symptomKeys: symptomKeys.toList(),
                severity: severity,
              );
              // Only claim "saved" when the meta is on disk (audit
              // 3-1): on failure stay here and say so.
              var ok = await saveMeta(record);
              if (ok && record.analysisState != 'done') {
                // Race closure (build35): if the background job
                // landed its 'done' INSIDE this save's read->write
                // gap, the write above just overwrote it with the
                // pending basis it read a moment earlier - and
                // the job will never run again to flip it back.
                // The coordinator still holds the job's outcome:
                // rewrite once, the backfill fields on top of the
                // job's settled record. (If the job lands after
                // this check instead, its own merge reads the
                // record saved here and preserves the fields -
                // the two orders converge.)
                final outcome = AnalysisCoordinator.instance
                    .lastOutcomeFor(widget.draft.stamp);
                if (outcome != null &&
                    outcome.record != null &&
                    outcome.record!.analysisState == 'done') {
                  record = outcome.record!.copyWith(
                    durationKey: durationKey,
                    triggerKey: triggerKey,
                    symptomKeys: symptomKeys.toList(),
                    severity: severity,
                  );
                  ok = await saveMeta(record);
                }
              }
              if (!context.mounted) return;
              if (!ok) {
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(s.saveFailed)));
                return;
              }
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SavedPage(
                      summary: widget.summary,
                      videoPath: widget.videoPath,
                      wave: _doneWave ?? widget.wave,
                      record: record,
                      pendingStamp: _analyzing ? widget.pendingStamp : null)));
              // SavedPage closed: pop this page to finish the
              // chain - canPop-guarded like the other deferred
              // self-pops (see _RecordPageState._toggle): if a
              // sweep already removed this route, popping again
              // would eat the shell's root route.
              if (context.mounted && Navigator.of(context).canPop()) {
                Navigator.of(context).pop(true);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(s.saveToArchive, style: const TextStyle(fontSize: 20)),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- shared archive presentation ----------
Widget severityDots(int sev) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: List.generate(
        5,
        (i) => Padding(
              padding: const EdgeInsets.only(right: 3),
              child: Icon(Icons.circle,
                  size: 11,
                  color: i < sev ? const Color(0xFFE64B35) : const Color(0xFFD8DCE6)),
            )),
  );
}

/// Build32 (item B): the remark editor dialog. Owns its text
/// controller; pops with ('save', text) or ('clear', ''), or
/// null on cancel. A remark is one free-text field on the
/// record's meta - it never enters the doctor report (the
/// hint says so, in every locale).
class _RemarkEditorDialog extends StatefulWidget {
  final S s;
  final String initial;
  const _RemarkEditorDialog({required this.s, required this.initial});
  @override
  State<_RemarkEditorDialog> createState() => _RemarkEditorDialogState();
}

class _RemarkEditorDialogState extends State<_RemarkEditorDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return AlertDialog(
      title: Text(s.recordRemarkTitle),
      content: TextField(
        controller: _controller,
        maxLines: 4,
        autofocus: true,
        decoration: InputDecoration(hintText: s.recordRemarkHint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(('clear', '')),
          child: Text(s.recordRemarkClear),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.recordCancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(('save', _controller.text)),
          child: Text(s.save),
        ),
      ],
    );
  }
}

/// Confirm and delete one record's whole file set (build32,
/// item B). The confirmation names the permanence plainly -
/// video AND data, no undo. On success the archive guard is
/// told (noteUserRecordDeletion): a deletion the user chose
/// must never latch the data-loss plunge alarm at the next
/// launch. Returns true when the record is gone; a failed
/// deletion is surfaced, never reported as done.
Future<bool> confirmDeleteRecord(
    BuildContext context, S s, StoredAttack r) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.recordDeleteTitle),
      content: Text(s.recordDeleteBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(s.recordCancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE64B35)),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(s.recordDeleteConfirm),
        ),
      ],
    ),
  );
  if (go != true) return false;
  final ok = await deleteRecordFiles(r.stamp);
  if (ok) await noteUserRecordDeletion();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok ? s.recordDeleted : s.recordDeleteFailed)));
  }
  return ok;
}

/// Edit one record's remark (build32, item B): dialog, then a
/// whole-meta rewrite via saveMeta with the remark applied.
/// Returns the saved record, or null when cancelled or the
/// save failed (failure shows saveFailed, like every other
/// save in the app - audit 3-1).
Future<StoredAttack?> editRecordRemark(
    BuildContext context, S s, StoredAttack r) async {
  final res = await showDialog<(String, String)>(
    context: context,
    builder: (_) => _RemarkEditorDialog(s: s, initial: r.remark),
  );
  if (res == null) return null;
  final updated = r.copyWith(remark: res.$1 == 'clear' ? '' : res.$2.trim());
  final ok = await saveMeta(updated);
  if (!ok) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.saveFailed)));
    }
    return null;
  }
  return updated;
}

/// The per-record actions menu (build32, item B): remark +
/// delete, shared by the archive rows and both detail pages,
/// so the affordance - and its confirmations - are identical
/// everywhere a record appears.
class RecordActionsMenu extends StatelessWidget {
  final S s;
  final StoredAttack record;
  final VoidCallback onDeleted;
  final ValueChanged<StoredAttack> onRemarkSaved;
  const RecordActionsMenu({
    super.key,
    required this.s,
    required this.record,
    required this.onDeleted,
    required this.onRemarkSaved,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (v) async {
        if (v == 'remark') {
          final updated = await editRecordRemark(context, s, record);
          if (updated != null) onRemarkSaved(updated);
        } else if (v == 'delete') {
          if (await confirmDeleteRecord(context, s, record)) {
            onDeleted();
          }
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'remark',
          child: Text(
              record.remark.isEmpty ? s.recordRemarkAdd : s.recordRemarkEdit),
        ),
        PopupMenuItem(value: 'delete', child: Text(s.recordDelete)),
      ],
    );
  }
}

/// The record's remark as a labelled card (detail pages): the
/// label uses the remark's own name, the body is the user's
/// text verbatim.
Widget remarkCard(S s, String remark) {
  return Card(
    color: const Color(0xFFFFF8E1),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.recordRemarkTitle,
              style:
                  const TextStyle(fontSize: 13, color: Colors.black54)),
          const SizedBox(height: 4),
          Text(remark, style: const TextStyle(fontSize: 16, height: 1.45)),
        ],
      ),
    ),
  );
}

Widget attackCard(BuildContext context, S s, Attack a,
    {bool newest = false, VoidCallback? onReturn}) {
  final day = a.dateLabel.split(',').first; // e.g. "Oct 28"
  final time = a.dateLabel.contains(',') ? a.dateLabel.split(',').last.trim() : '';
  return Card(
    elevation: 1,
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => AttackDetail(attack: a)))
          .then((_) => onReturn?.call()),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 58,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF1F7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(children: [
                Text(day,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF3C5488))),
                if (time.isNotEmpty)
                  Text(time, style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Severity row carries ONLY dots + n/5: sharing
                  // the row with the newest badge overflowed by
                  // 28-36 px at 1.5x font scale even after the
                  // compact fix (audit 4-2). The badge moved to the
                  // tri-chip row below.
                  Row(children: [
                    if (a.severity > 0) ...[
                      severityDots(a.severity),
                      const SizedBox(width: 8),
                      Text('${a.severity}/5',
                          style: const TextStyle(fontSize: 13, color: Colors.black54)),
                    ],
                  ]),
                  const SizedBox(height: 6),
                  Text('${s.triggerLabel}: ${triggerLabel(s, a.triggerKey)} · ${s.recorderLabel}: ${recorderLabel(s, a.recorderKey)}',
                      style: const TextStyle(fontSize: 14)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: (a.triKey == 'suspected' && a.stored?.analysisState == 'done') ? const Color(0xFFFDECEA) : const Color(0xFFEEF1F7),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        // Build24 (item A): a record whose analysis
                        // is still running - or whose take never
                        // finished - says so, instead of wearing the
                        // "insufficient quality" verdict its empty
                        // wave summary would otherwise map to.
                        child: Text(
                            (a.stored?.isAnalyzing ?? false)
                                ? s.stateAnalyzing
                                : (a.stored?.isUnfinished ?? false)
                                    ? s.stateUnfinished
                                    : triLabel(s, a.triKey),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: (a.triKey == 'suspected' && a.stored?.analysisState == 'done') ? const Color(0xFFB3261E) : Colors.black54)),
                      ),
                    ),
                    if (newest) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: const Color(0xFFE64B35), borderRadius: BorderRadius.circular(20)),
                        child: Text(s.mostRecent, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ]),
                  // Build35 (item A): under a pending record's
                  // state chip, the same ~2-minute hint the
                  // completion pages carry.
                  if (a.stored?.isAnalyzing ?? false) ...[
                    const SizedBox(height: 6),
                    Text(s.analysisPendingHint,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.grey)),
                    // Build36 (item D): the countdown under the
                    // hint while the job is queued or running
                    // (the line self-hides otherwise).
                    AnalysisCountdownLine(
                        stamp: a.stored!.stamp,
                        fallbackAnchor: a.stored!.landedAt),
                  ],
                  // Build32 (item B): a record with a remark
                  // previews its first line on the row - a
                  // remark nobody can see from the archive
                  // would be write-only, the audit 3-4 failure
                  // this app has already had once.
                  if ((a.stored?.remark ?? '').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(a.stored!.remark,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, color: Colors.black54)),
                  ],
                ],
              ),
            ),
            // Build32 (item B): real records carry the actions
            // menu (remark / delete) in place of the chevron -
            // the card itself still taps through to the detail.
            if (a.stored != null)
              RecordActionsMenu(
                s: s,
                record: a.stored!,
                onDeleted: () => onReturn?.call(),
                onRemarkSaved: (_) => onReturn?.call(),
              )
            else
              const Icon(Icons.chevron_right, color: Colors.black38),
          ],
        ),
      ),
    ),
  );
}

Future<void> shareAttackRecord(BuildContext context, S s, Attack a,
    {String? videoPath}) async {
  // The summary must describe the SAME record as the attached video:
  // build9 paired the real video with the demo record's date,
  // severity and trigger (audit 2026-11-12).
  final text = a.severity > 0
      ? s.shareMsg(a.dateLabel, a.severity, triggerLabel(s, a.triggerKey))
      : s.shareMsgNoSev(a.dateLabel, triggerLabel(s, a.triggerKey));
  try {
    await SharePlus.instance.share(ShareParams(
      text: text,
      files: (videoPath != null && File(videoPath).existsSync())
          ? [XFile(videoPath)]
          : const [],
    ));
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.shareSnack)));
    }
  }
}

class SavedPage extends StatefulWidget {
  final String? summary;
  final String? videoPath;
  final CaptureAnalysis? wave;
  final StoredAttack record;
  // Build35 (item A): the stamp whose background analysis is
  // still running for this record. The page then shows the
  // analysing block where the waveform card will appear, and
  // flips in place when the job lands.
  final int? pendingStamp;
  const SavedPage(
      {super.key,
      this.summary,
      this.videoPath,
      this.wave,
      required this.record,
      this.pendingStamp});
  @override
  State<SavedPage> createState() => _SavedPageState();
}

class _SavedPageState extends State<SavedPage> {
  late StoredAttack _record = widget.record;
  late CaptureAnalysis? _wave = widget.wave;
  bool _analyzing = false;
  StreamSubscription<AnalysisOutcome>? _analysisSub;

  @override
  void initState() {
    super.initState();
    final stamp = widget.pendingStamp;
    if (stamp != null) {
      final settled = AnalysisCoordinator.instance.lastOutcomeFor(stamp);
      if (settled != null) {
        _wave = settled.analysis ?? _wave;
        if (settled.record != null) _record = settled.record!;
      } else if (AnalysisCoordinator.instance.isActive(stamp)) {
        _analyzing = true;
        _analysisSub =
            AnalysisCoordinator.instance.completions.listen((o) {
          if (o.stamp != stamp || !mounted) return;
          setState(() {
            _analyzing = false;
            _wave = o.analysis ?? _wave;
            if (o.record != null) _record = o.record!;
          });
        });
      }
    }
  }

  @override
  void dispose() {
    _analysisSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    // The record just made - through build9 this page rendered
    // kAttacks.first (a demo entry) as if it were that record.
    final a = attackFromStored(_record);
    return Scaffold(
      appBar: AppBar(title: Text(s.savedTitle)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.check_circle, color: Color(0xFF2E7D32), size: 64),
          const SizedBox(height: 12),
          Text(s.savedTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(s.savedBody, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
          if (widget.summary != null) ...[
            const SizedBox(height: 8),
            Text(widget.summary!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 14)),
          ],
          const SizedBox(height: 20),
          attackCard(context, s, a, newest: true),
          if (_analyzing) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 10),
                  Text(s.savedAnalyzingTitle,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(s.analysisPendingHint,
                      textAlign: TextAlign.center,
                      style:
                          const TextStyle(fontSize: 13, color: Colors.grey)),
                  // Build36 (item D): the explicit
                  // wait-or-background choice, with the live
                  // countdown, inside the analysing card.
                  if (widget.pendingStamp != null) ...[
                    const SizedBox(height: 12),
                    AnalysisWaitPanel(
                        stamp: widget.pendingStamp!,
                        fallbackAnchor: _record.landedAt),
                  ],
                ]),
              ),
            ),
          ] else if (_wave != null) ...[
            const SizedBox(height: 16),
            WaveCard(wave: _wave!),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => shareAttackRecord(context, s, a, videoPath: widget.videoPath),
            icon: const Icon(Icons.share),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(s.sendToDoctor, style: const TextStyle(fontSize: 20)),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => AttackDetail(attack: a))),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(s.viewRecord, style: const TextStyle(fontSize: 20)),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => goToArchiveTab(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(s.viewInArchive, style: const TextStyle(fontSize: 19)),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(s.done, style: const TextStyle(fontSize: 19)),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- iris waveform card (roadmap step 7 wiring) ----------
// Shows the fused horizontal eye-position trace from THIS recording and
// its gated tri-state. The tri-state text appears only when the
// recording's own fps / noise fell inside the detector's validated
// envelope; otherwise a quality note replaces the verdict (the raw
// analysis is in the .wave.json sidecar either way).
class WaveCard extends StatelessWidget {
  final CaptureAnalysis wave;

  /// Route-A extract outcome from the record's sidecar (build17).
  /// Null for in-memory cards (just-saved page) and live-stream /
  /// pre-route-A records - the card then renders exactly as before.
  /// When present and the analysis FAILED, the card shows the
  /// failure and its reason instead of a quality verdict over
  /// all-zero statistics (build16 swallowed extract.error: a
  /// killed/failed analysis read as "quality too low, 0 frames").
  final WaveExtractInfo? extract;

  /// Waveform-tap seek (build27 item 1): when set, tapping the
  /// waveform reports the tap position as a fraction of the card
  /// width; the detail page routes it to its video/head-pose
  /// player through a ReplayLink. Null everywhere no synced video
  /// exists (saved page, PDF preview) - the card is then inert,
  /// exactly as before.
  final ValueChanged<double>? onSeekFraction;

  /// Build36 (item E): a y range imposed from outside, for the
  /// baseline-comparison pair - both cards then render on ONE
  /// scale (report.dart's sharedWaveRange over the two series),
  /// the same discipline the PDF comparison has had since
  /// build27. Null everywhere else: the card scales to its own
  /// series, exactly as before.
  final (double, double)? sharedRange;

  const WaveCard(
      {super.key,
      required this.wave,
      this.extract,
      this.onSeekFraction,
      this.sharedRange});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final tri = wave.displayTri;
    final failed = extract?.failed ?? false;
    final noFace = extract?.noFaceFrames ?? false;
    // Build29 (item 3): anatomical fast-phase direction for
    // suspected records - the adjudicated mirror conversion of
    // the detector's image-frame directions (iris_capture.dart).
    // Other verdicts carry no direction line: an abstention or
    // a negative has no fast phase to point anywhere. A gated
    // card never reaches here with a suspected display verdict
    // (displayTri IS the gated verdict), so qc=poor records -
    // whose read-time triKey is insufficient - show nothing.
    final dirTokens = tri == TriState.suspectedNystagmus
        ? anatomicalFastPhaseDirections(
            dirHImage: wave.result.horizontal.fastPhaseDirection,
            dirVImage: wave.result.vertical.fastPhaseDirection)
        : const <String>[];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const Icon(Icons.show_chart, color: Color(0xFF3C5488)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(s.waveTitle,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ),
            ]),
            const SizedBox(height: 10),
            SizedBox(
              height: 110,
              child: onSeekFraction == null
                  ? CustomPaint(
                      painter: _WavePainter(wave.seriesH, range: sharedRange),
                      size: Size.infinite,
                    )
                  : LayoutBuilder(
                      builder: (context, cons) => GestureDetector(
                        onTapDown: (d) => onSeekFraction!(
                            cons.maxWidth > 0
                                ? d.localPosition.dx / cons.maxWidth
                                : 0),
                        child: CustomPaint(
                          painter: _WavePainter(wave.seriesH, range: sharedRange),
                          size: Size.infinite,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 10),
            if (failed) ...[
              // Analysis failure is NOT a quality judgement: say
              // what failed, with the stored reason verbatim.
              Text(s.waveAnalysisFailed,
                  style: const TextStyle(
                      fontSize: 16,
                      color: Color(0xFFE64B35),
                      fontWeight: FontWeight.bold)),
              if (extract?.error != null) ...[
                const SizedBox(height: 4),
                Text(extract!.error!,
                    style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ],
            ] else if (noFace) ...[
              // Frames came out of the mp4 but none contained a
              // usable face - its own sentence, not "0 frames".
              Text(s.waveNoFaceFrames(extract!.extractedCount),
                  style: const TextStyle(fontSize: 16, color: Colors.grey)),
            ] else ...[
              if (tri == TriState.suspectedNystagmus)
                Text('● ${s.triSuspected}',
                    style: const TextStyle(
                        fontSize: 17, color: Color(0xFFE64B35), fontWeight: FontWeight.bold))
              else if (tri == TriState.notSeen)
                Text('● ${s.triNoneSeen}',
                    style: const TextStyle(fontSize: 17, color: Color(0xFF2E7D32)))
              else
                Text(s.waveInsufficient,
                    style: const TextStyle(fontSize: 16, color: Colors.grey)),
              if (dirTokens.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(fastPhaseDirectionText(s, dirTokens),
                    style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xFFE64B35),
                        fontWeight: FontWeight.w600)),
              ],
              // The sub-line names the gate that ACTUALLY failed
              // (build20). Through build19 one fixed sentence -
              // "light or frame rate" - covered every gated card,
              // so a highNoise abstention (e.g. sigma 0.1195 over
              // the 0.09 line at a passing 20.0 fps) blamed the
              // frame rate and sent the user to fix the wrong
              // thing. Build26 adds the capture-QC gate
              // (poorCaptureQc) with its own line; 'ok' sets
              // triAllowed, and insufficientData keeps the
              // headline alone.
              if (!wave.triAllowed && wave.gateReason != 'insufficientData') ...[
                const SizedBox(height: 4),
                Text(
                    wave.gateReason == 'highNoise'
                        ? s.waveGatedNoise
                        : wave.gateReason == 'poorCaptureQc'
                            ? s.waveGatedCapture
                            : s.waveGatedFps,
                    style: const TextStyle(fontSize: 13, color: Colors.grey)),
              ],
              const SizedBox(height: 6),
              Text(
                // An abstention prints "-" for sigma, never 0.0000:
                // the placeholder zero read as a measurement sent a
                // whole debugging round in the wrong direction
                // (audit 5-2). The fps shown is validFps - since
                // build21 the median inter-frame gap of the counted
                // frames ('fps_basis': 'median_dt' in the sidecar);
                // pre-build21 records re-derive under the same new
                // calibre when re-analysed, so a small fps change on
                // an old record is expected, not a regression.
                '${s.waveBeats}: ${wave.beatCount} · ${s.irisTestFps}: ${wave.fps.toStringAsFixed(1)} · ${s.irisTestSigma}: ${wave.sigmaAbstained ? '—' : '${wave.sigmaU.toStringAsFixed(4)} u'} · ${s.waveFrames}: ${wave.frameCount} · ${s.waveValid}: ${(wave.validFractionH * 100).round()}%',
                style: const TextStyle(fontSize: 13, color: Colors.grey),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Estimated seconds left for an offline analysis pass, from
/// elapsed time + the share of work units done (extract frames
/// and infer frames as one pool), rounded to the nearest 5 s -
/// an estimate, labelled with "about", never a precise
/// countdown. Null = do not show (helper declines to guess).
int? etaSecondsFor({
  required int elapsedSec,
  required AnalysisStage? stage,
  required int done,
  required int total,
}) {
  if (total <= 0 || stage == null) return null;
  final doneUnits = stage == AnalysisStage.extracting ? done : total + done;
  final remMs = estimateAnalysisRemainingMs(
    elapsedMs: elapsedSec * 1000,
    doneUnits: doneUnits,
    totalUnits: 2 * total,
  );
  if (remMs == null) return null;
  final s5 = (remMs / 5000).round() * 5;
  return s5 < 5 ? 5 : s5;
}

/// Re-run route A over a STORED record's mp4 and update its
/// .wave.json sidecar + meta summary in place (build17). Exists
/// because build16 could leave a record whose analysis failed or
/// never landed (e.g. the app was killed mid-pass): the video was
/// fine, only the analysis was missing, and through build16 there
/// was no way back short of re-recording. Failure results are
/// written too - the new sidecar then carries the real reason.
/// Returns the new wave summary on success (sidecar written),
/// null when re-analysis could not run at all here.
Future<Map<String, dynamic>?> reanalyzeStoredRecord(
  StoredAttack rec, {
  AnalysisProgressCallback? onProgress,
}) async {
  final path = rec.videoPath;
  if (path == null || kIsWeb) return null;
  OfflineIrisResult? off;
  try {
    off = await analyzeRecordedVideo(path, onProgress: onProgress)
        .timeout(const Duration(seconds: 240));
  } catch (_) {
    return null;
  }
  if (off == null) return null; // route A unsupported on this platform
  // Preserve the original recorder stats from the old sidecar:
  // they describe the recording, not the analysis, and a fresh
  // analysis must not erase them.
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
  final extractInfo = <String, dynamic>{
    'ok': off.error == null,
    'error': ?off.error,
    'extracted': off.extractedCount,
    'extracted_count': off.extractedCount,
    'extract_ms': off.extractMs,
    'infer_ms': off.inferMs,
    // Build22: serving extraction implementation (see record flow).
    'extract_impl': ?off.extractImpl,
    'duration_ms': off.durationMs,
    'sample_fps': off.sampleFps,
    'frames_used': off.frames.length,
  };
  final analysis = analyzeCapture(off.frames,
      source: FrameSource.offlineFrames, captureQc: rec.qcCode);
  final sidecar = waveSidecar(off.frames, analysis,
      mode: rec.mode, recorderStats: recorderStats, extract: extractInfo);
  try {
    final dir = await mediaProtoDir();
    await File('${dir.path}/${rec.stamp}.wave.json')
        .writeAsString(jsonEncode(sidecar));
  } catch (_) {
    return null;
  }
  final summary = <String, dynamic>{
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
  await saveMeta(rec.copyWith(waveSummary: summary));
  return summary;
}

/// Build36 (item D): the live countdown under an "analysing"
/// label. Ticks once a second and re-reads the coordinator:
/// the anchor is the job's real start (or, while the job is
/// still queued, the record's landing time), route-A stage
/// progress calibrates the estimate, and past the estimate the
/// line reads "still analysing" - never a frozen 0:00 and
/// never a fake finish. Renders nothing when no job is active
/// for the stamp (the stale/waiting states keep their own
/// honest wording from item B).
class AnalysisCountdownLine extends StatefulWidget {
  final int stamp;
  final DateTime fallbackAnchor;
  const AnalysisCountdownLine(
      {super.key, required this.stamp, required this.fallbackAnchor});
  @override
  State<AnalysisCountdownLine> createState() =>
      _AnalysisCountdownLineState();
}

class _AnalysisCountdownLineState extends State<AnalysisCountdownLine> {
  Timer? _timer;
  StreamSubscription<(int, AnalysisProgress)>? _sub;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _sub = AnalysisCoordinator.instance.progressEvents.listen((e) {
      if (e.$1 == widget.stamp && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final coord = AnalysisCoordinator.instance;
    if (!coord.isActive(widget.stamp)) return const SizedBox.shrink();
    final s = S.of(context);
    final anchor = coord.jobStartedAt(widget.stamp) ?? widget.fallbackAnchor;
    final remaining = analysisRemaining(
        startedAt: anchor,
        now: DateTime.now(),
        progress: coord.lastProgressFor(widget.stamp));
    return Text(
      remaining == null
          ? s.stillAnalyzing
          : s.analyzingEta(remaining.inSeconds),
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 13, color: Colors.grey),
    );
  }
}

/// Build36 (item D): the completion pages' explicit choice
/// while the analysis is still running - "wait for the
/// analysis to finish" (stay: live stage + countdown) or
/// "analyse in the background" (leave now, the build35 flow).
/// Waiting past the estimate degrades to the honest
/// still-analysing line via [AnalysisCountdownLine]; the page
/// itself flips to the verdict on the coordinator's outcome,
/// exactly as before.
class AnalysisWaitPanel extends StatefulWidget {
  final int stamp;
  final DateTime fallbackAnchor;
  const AnalysisWaitPanel(
      {super.key, required this.stamp, required this.fallbackAnchor});
  @override
  State<AnalysisWaitPanel> createState() => _AnalysisWaitPanelState();
}

class _AnalysisWaitPanelState extends State<AnalysisWaitPanel> {
  bool _waiting = false;
  StreamSubscription<(int, AnalysisProgress)>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = AnalysisCoordinator.instance.progressEvents.listen((e) {
      if (e.$1 == widget.stamp && mounted && _waiting) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  String _stageText(S s) {
    final p = AnalysisCoordinator.instance.lastProgressFor(widget.stamp);
    if (p == null) return s.analyzingVideo;
    return p.stage == AnalysisStage.extracting
        ? s.analyzingExtract(p.done, p.total)
        : s.analyzingFrames(p.done, p.total);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final backgroundButton = OutlinedButton(
      onPressed: () => Navigator.of(context).pop(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(s.backgroundAnalysis,
            style: const TextStyle(fontSize: 17)),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnalysisCountdownLine(
            stamp: widget.stamp, fallbackAnchor: widget.fallbackAnchor),
        const SizedBox(height: 10),
        if (!_waiting) ...[
          FilledButton(
            onPressed: () => setState(() => _waiting = true),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(s.waitForAnalysis,
                  style: const TextStyle(fontSize: 17)),
            ),
          ),
          const SizedBox(height: 8),
          backgroundButton,
        ] else ...[
          Text(_stageText(s),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 10),
          backgroundButton,
        ],
      ],
    );
  }
}

/// The "re-analyze" action on record detail pages (build17):
/// idle = a button; running = the same stage counter + elapsed
/// clock (+ rough ETA) as the recording page's analysis UI, so a
/// re-run never presents as a bare spinner either.
class ReanalyzeSection extends StatefulWidget {
  final StoredAttack record;
  final void Function(Map<String, dynamic> summary) onDone;
  const ReanalyzeSection({super.key, required this.record, required this.onDone});
  @override
  State<ReanalyzeSection> createState() => _ReanalyzeSectionState();
}

class _ReanalyzeSectionState extends State<ReanalyzeSection> {
  bool running = false;
  AnalysisStage? stage;
  int done = 0;
  int total = 0;
  int elapsedSec = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _onProgress(AnalysisProgress p) {
    if (!mounted) return;
    if (p.stage == stage && p.done != p.total && p.done % 5 != 0 && p.done <= done) {
      return;
    }
    setState(() {
      stage = p.stage;
      done = p.done;
      total = p.total;
    });
  }

  Future<void> _start() async {
    // Captured before the await: the snackbar must not reach for
    // context across the async gap.
    final messenger = ScaffoldMessenger.of(context);
    final failedText = S.of(context).reanalyzeFailed;
    setState(() {
      running = true;
      stage = null;
      done = 0;
      total = 0;
      elapsedSec = 0;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => elapsedSec++);
    });
    final summary =
        await reanalyzeStoredRecord(widget.record, onProgress: _onProgress);
    _timer?.cancel();
    if (!mounted) return;
    setState(() => running = false);
    if (summary != null) {
      widget.onDone(summary);
    } else {
      messenger.showSnackBar(SnackBar(content: Text(failedText)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    if (widget.record.videoPath == null) return const SizedBox.shrink();
    // Build35 (item A): while this record's background analysis
    // is queued or running, the re-analysis entry stands down -
    // a second pass over the same video would race the queued
    // one for the extraction channel and the meta write. The
    // entry returns when the job settles (the detail page
    // rebuilds on the completion event). After an app kill no
    // job exists, so a still-pending record's entry stays
    // reachable - that is the resume path.
    if (!running &&
        AnalysisCoordinator.instance.isActive(widget.record.stamp)) {
      return Row(children: [
        const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 8),
        Text(s.stateAnalyzing, style: const TextStyle(fontSize: 15)),
      ]);
    }
    if (!running) {
      return OutlinedButton.icon(
        onPressed: _start,
        icon: const Icon(Icons.refresh),
        label: Text(s.reanalyze, style: const TextStyle(fontSize: 16)),
      );
    }
    final eta = etaSecondsFor(
        elapsedSec: elapsedSec, stage: stage, done: done, total: total);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              total > 0
                  ? (stage == AnalysisStage.extracting
                      ? s.analyzingExtract(done, total)
                      : s.analyzingFrames(done, total))
                  : s.analyzingVideo,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 8),
            Text(
              eta == null
                  ? s.analyzingElapsed(elapsedSec)
                  : '${s.analyzingElapsed(elapsedSec)} · ${s.analyzingEta(eta)}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}

/// The y range a waveform painter actually uses (build36,
/// item E): an imposed shared range wins verbatim - that is
/// what makes two compared cards one scale - otherwise the
/// series' own min/max, with the long-standing flat-band
/// expansion so a near-flat trace still draws mid-frame.
(double, double) wavePainterRange(
    List<double> pts, (double, double)? shared) {
  if (shared != null) return shared;
  double lo = pts.first, hi = pts.first;
  for (final v in pts) {
    if (v < lo) lo = v;
    if (v > hi) hi = v;
  }
  if (hi - lo < 0.02) {
    hi += 0.01;
    lo -= 0.01;
  }
  return (lo, hi);
}

class _WavePainter extends CustomPainter {
  final List<double> series;

  /// Build36 (item E): the comparison pair's shared range, or
  /// null for the card's own autoscale.
  final (double, double)? range;
  _WavePainter(this.series, {this.range});
  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = const Color(0xFFF4F6FA);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)), bg);
    if (series.length < 2) return;
    var pts = series;
    if (pts.length > 600) {
      final stride = (pts.length / 600).ceil();
      pts = [for (int i = 0; i < series.length; i += stride) series[i]];
    }
    final (lo, hi) = wavePainterRange(pts, range);
    final midY = size.height / 2;
    final zero = Paint()
      ..color = const Color(0xFFB0BEC5)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), zero);
    final line = Paint()
      ..color = const Color(0xFF3C5488)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (int i = 0; i < pts.length; i++) {
      final x = size.width * i / (pts.length - 1);
      final y = midY - (pts[i] - (lo + hi) / 2) / (hi - lo) * size.height * 0.9;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.series != series || old.range != range;
}

/// In-app playback for a recording's real video file. Through
/// build14 every "play" affordance in the app was a static icon on a
/// dark box - the video could only be watched by sharing it out to
/// another app (audit 2-2). When the file is missing, the box says
/// so instead of pretending to be a player.
class VideoBox extends StatefulWidget {
  final String? path;
  const VideoBox({super.key, required this.path});
  @override
  State<VideoBox> createState() => _VideoBoxState();
}

class _VideoBoxState extends State<VideoBox> {
  VideoPlayerController? _ctl;
  bool _missing = false;

  @override
  void initState() {
    super.initState();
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
      if (mounted) setState(() {});
    }).catchError((_) {
      if (mounted) setState(() => _missing = true);
    });
  }

  @override
  void dispose() {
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: GestureDetector(
        onTap: () =>
            setState(() => c.value.isPlaying ? c.pause() : c.play()),
        child: Stack(
          alignment: Alignment.center,
          children: [
            AspectRatio(
              aspectRatio: c.value.aspectRatio == 0 ? 3 / 4 : c.value.aspectRatio,
              child: VideoPlayer(c),
            ),
            if (!c.value.isPlaying)
              const Icon(Icons.play_circle_fill,
                  color: Colors.white70, size: 64),
          ],
        ),
      ),
    );
  }
}

/// Angular-speed magnitude trace painted from a recording's REAL
/// gyro samples (replaces the scripted "one bump at 40%" drawing,
/// audit 1-2).
class GyroTracePainter extends CustomPainter {
  final List<double> mags; // rad/s magnitude per sample
  GyroTracePainter(this.mags);
  @override
  void paint(Canvas canvas, Size size) {
    if (mags.length < 2) return;
    var peak = 0.0;
    for (final v in mags) {
      if (v > peak) peak = v;
    }
    final scale = peak <= 0 ? 1.0 : peak;
    final paint = Paint()
      ..color = const Color(0xFF7E6148)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (int i = 0; i < mags.length; i++) {
      final x = size.width * i / (mags.length - 1);
      final y = size.height - 3 - (mags[i] / scale) * (size.height - 6);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant GyroTracePainter old) => old.mags != mags;
}

List<(String, List<Attack>)> monthGroupsOf(List<Attack> src) {
  final groups = <(String, List<Attack>)>[];
  for (final a in src) {
    final m = a.dateLabel.split(' ').first;
    if (groups.isEmpty || groups.last.$1 != m) {
      groups.add((m, [a]));
    } else {
      groups.last.$2.add(a);
    }
  }
  return groups;
}

// ---------- archive ----------
class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key});
  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage>
    with RouteAware, WidgetsBindingObserver {
  // Real records from the meta index (record_store). Through
  // build23 an empty store fell back to a hardcoded demo list;
  // build24 (item G) removes that fallback - an empty archive is
  // shown as empty, never dressed in invented records.
  late Future<
      (List<StoredAttack>, Map<String, dynamic>, List<StoredAttack>,
          List<StoredNote>)> _future = _load();

  // Build24 (item C): a latched record-count plunge alarm, rendered
  // as a banner until the user exports or dismisses it.
  PlungeAlarm? _alarm;

  // Build35 (item A): reload when a background analysis lands
  // while this page is on screen - the pending row flips to its
  // verdict without the user navigating away and back.
  StreamSubscription<AnalysisOutcome>? _analysisSub;

  Future<
      (List<StoredAttack>, Map<String, dynamic>, List<StoredAttack>,
          List<StoredNote>)> _load() async {
    final r = await loadAttacks();
    final c = await loadCheckins();
    final b = await loadBaselines();
    final n = await loadNotes();
    return (r, c, b, n);
  }

  void _reload() {
    _loadAlarm();
    if (mounted) {
      setState(() {
        _future = _load();
      });
    }
  }

  Future<void> _loadAlarm() async {
    final a = await loadPlungeAlarm();
    if (mounted) setState(() => _alarm = a);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAlarm();
    _analysisSub =
        AnalysisCoordinator.instance.completions.listen((_) => _reload());
    // Build36: entering the archive is a recovery point (the
    // scan dedupes against jobs already queued or running).
    unawaited(recoverPendingAnalyses());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) archiveRouteObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    _analysisSub?.cancel();
    archiveRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Build24 (item B): returning to this page - from a pushed route
  // (didPopNext) or from the background (resumed) - re-reads the
  // store. Tab switches already rebuilt the page, and pushes made
  // from this page reload via their .then hooks; these two hooks
  // close the remaining paths (a record saved from a flow launched
  // elsewhere, an analysis that finished while the user waited on
  // another tab, a backgrounded app).
  @override
  void didPopNext() => _reload();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  Future<void> _exportAll() async {
    final s = S.of(context);
    try {
      final files = await collectExportFiles();
      if (files.isEmpty) throw StateError('nothing to export');
      await SharePlus.instance.share(ShareParams(
        text: s.plungeTitle,
        files: [for (final f in files) XFile(f.path)],
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.shareSnack)));
      }
    }
  }

  Future<void> _dismissAlarm() async {
    await dismissPlungeAlarm();
    if (mounted) setState(() => _alarm = null);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.archiveTitle)),
      body: FutureBuilder<
          (List<StoredAttack>, Map<String, dynamic>, List<StoredAttack>,
              List<StoredNote>)>(
        future: _future,
        builder: (context, snap) {
          final records = snap.data?.$1 ?? const <StoredAttack>[];
          final checkins = snap.data?.$2 ?? const <String, dynamic>{};
          final baselines = snap.data?.$3 ?? const <StoredAttack>[];
          final notes = snap.data?.$4 ?? const <StoredNote>[];
          // Latest REAL note by timestamp (build17): the note card
          // below renders this or nothing at all.
          final latestNote = notes.isEmpty
              ? null
              : notes.reduce((a, b) => a.ts >= b.ts ? a : b);
          // Monthly card: computed from the real records + check-ins
          // whenever either exists (the static text has invented
          // counts and is kept only for the empty state).
          final now = DateTime.now();
          bool inMonth(DateTime t) => t.year == now.year && t.month == now.month;
          final monthRecords = records.where((r) => inMonth(r.startedAt)).toList();
          final (ciCount, dizzyDays) = checkinMonthStats(checkins, now);
          String topTriggers() {
            // This-month records ONLY (audit 1-7): the fallback to
            // all-time records presented old triggers as this
            // month's. No attacks this month reads "none", honestly.
            final freq = <String, int>{};
            for (final r in monthRecords) {
              if (r.triggerKey.isNotEmpty) {
                freq[r.triggerKey] = (freq[r.triggerKey] ?? 0) + 1;
              }
            }
            if (freq.isEmpty) return triggerLabel(s, 'none');
            final keys = freq.keys.toList()
              ..sort((a, b) => freq[b]!.compareTo(freq[a]!));
            return keys.take(2).map((k) => triggerLabel(s, k)).join(', ');
          }
          // The fully-empty state used to show invented counts from
          // a static string (audit 1-4); it now says there is
          // nothing yet, in so many words.
          final summaryText = (records.isEmpty && checkins.isEmpty)
              ? s.monthSummaryEmpty
              : s.monthSummaryReal(
                  monthRecords.length, dizzyDays, ciCount, topTriggers());
          final attacks = [for (final r in records) attackFromStored(r)];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Build24 (item C): the plunge banner outranks every
              // other card - a shrunken archive is never presented
              // as a merely empty one.
              if (_alarm != null) ...[
                Card(
                  color: const Color(0xFFFDECEA),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          const Icon(Icons.warning_amber,
                              color: Color(0xFFE64B35), size: 28),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(s.plungeTitle,
                                style: const TextStyle(
                                    fontSize: 19, fontWeight: FontWeight.bold)),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        Text(
                            s.plungeBody(_alarm!.oldCount, _alarm!.newCount),
                            style: const TextStyle(fontSize: 16, height: 1.45)),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _exportAll,
                          icon: const Icon(Icons.ios_share),
                          label: Text(s.exportNow,
                              style: const TextStyle(fontSize: 18)),
                        ),
                        TextButton(
                          onPressed: _dismissAlarm,
                          child: Text(s.gotIt),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Card(
                color: const Color(0xFF3C5488),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.insights, color: Colors.white, size: 26),
                      const SizedBox(height: 8),
                      Text(summaryText,
                          style: const TextStyle(fontSize: 18, color: Colors.white, height: 1.45)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Baseline card reads the REAL latest baseline (audit
              // 1-1: it used to show a hardcoded date + "quality:
              // good" whether or not any baseline existed).
              Card(
                color: const Color(0xFFE8F5E9),
                child: ListTile(
                  leading: const Icon(Icons.videocam, size: 34),
                  title: Text(s.baselineTitlePlain, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  // Build35 (item A): while the newest baseline is
                  // analysing, the subtitle gains the ~2-minute
                  // hint line under its state line.
                  subtitle: baselines.isNotEmpty && baselines.first.isAnalyzing
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${baselines.first.dateLabel} · ${s.stateAnalyzing}'),
                            Text(s.analysisPendingHint,
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.grey)),
                            AnalysisCountdownLine(
                                stamp: baselines.first.stamp,
                                fallbackAnchor: baselines.first.landedAt),
                          ],
                        )
                      : Text(baselines.isEmpty
                          ? s.baselineNoneSub
                          // Item A: a baseline that is still analysing -
                          // or whose take never finished - is labelled
                          // with its state, not with a QC verdict over
                          // an empty wave summary.
                          : baselines.first.isUnfinished
                              ? '${baselines.first.dateLabel} · ${s.stateUnfinished}'
                              : '${baselines.first.dateLabel} · ${s.qcVerdict(qcLabel(s, baselines.first.qcCode))}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    if (baselines.isEmpty) {
                      Navigator.of(context)
                          .push(MaterialPageRoute(
                              builder: (_) => const RecordPage(mode: 'baseline')))
                          .then((_) => _reload());
                    } else {
                      Navigator.of(context)
                          .push(MaterialPageRoute(
                              builder: (_) =>
                                  BaselineDetailPage(baseline: baselines.first)))
                          .then((_) => _reload());
                    }
                  },
                ),
              ),
              // Note card (build17 fix): through build16 this card
              // rendered the ARB demo strings noteCardTitle /
              // noteCardSub ("Note — Nov 6: felt pressure in the
              // left ear after the flight…") UNCONDITIONALLY - on a
              // fresh install it impersonated a real user note that
              // never existed. It now renders the latest REAL note
              // from record_store (same presentation as NotesPage),
              // and with no real notes it is not shown at all. The
              // demo strings stay in the ARB tables (translation
              // baseline) but are no longer referenced here.
              if (latestNote != null)
                Card(
                  color: const Color(0xFFFFF8E1),
                  child: ListTile(
                    leading: const Icon(Icons.note_alt, size: 34),
                    title: Text(
                        latestNote.title.isNotEmpty
                            ? latestNote.title
                            : latestNote.body.split('\n').first,
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.bold)),
                    subtitle: Text(latestNote.body,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context)
                        .push(MaterialPageRoute(
                            builder: (_) =>
                                NoteEditorPage(existing: latestNote)))
                        .then((_) => _reload()),
                  ),
                ),
              for (final g in monthGroupsOf(attacks)) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 6, left: 4),
                  child: Text(g.$1,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF3C5488))),
                ),
                ...g.$2.map((a) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: attackCard(context, s, a,
                          newest: attacks.isNotEmpty && a == attacks.first,
                          onReturn: _reload),
                    )),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const DoctorView())),
                icon: const Icon(Icons.medical_services),
                label: Text(s.showDoctor, style: const TextStyle(fontSize: 19)),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const PdfPreview())),
                child: Text(s.exportPdf),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The newest baseline, rendered from its own stored files: real
/// video, waveform re-derived from its .wave.json, facts from its
/// meta. Through build14 this page was fully scripted - fake player,
/// fake flat trace, hardcoded "not dizzy · quality good" - and the
/// baseline meta written at stop time had no reader at all
/// (audit 1-1).
class BaselineDetailPage extends StatefulWidget {
  final StoredAttack baseline;
  const BaselineDetailPage({super.key, required this.baseline});
  @override
  State<BaselineDetailPage> createState() => _BaselineDetailPageState();
}

class _BaselineDetailPageState extends State<BaselineDetailPage> {
  // The baseline this page currently shows. Starts as the record
  // the user tapped; a re-record from this page swaps it to the
  // newest stored baseline (build20 - through build19 this page
  // had no way back into recording at all, and the home page's
  // record-baseline button only renders on a 'none'/'mild'
  // check-in day, so a user who had just recorded a baseline had
  // NO re-record entry anywhere).
  late StoredAttack _baseline = widget.baseline;
  late Future<(CaptureAnalysis?, WaveExtractInfo?)> _waveFuture = _loadWave();

  /// Waveform-tap seek channel to this page's player (build27).
  final ReplayLink _link = ReplayLink();

  /// Build35 (item B): bumped whenever this record's sidecars may
  /// have changed (a re-analysis finishing here; the background
  /// analysis completing, item A) so the player re-reads them -
  /// through build34 its read was one-shot and a late-landing
  /// wave sidecar left the eye zoom latched "unavailable".
  int _playerReloadToken = 0;

  /// Build35 (item A): the background-analysis subscription -
  /// when this record's queued analysis lands while the page is
  /// open, the page adopts the settled record and re-reads its
  /// waveform (and, via the token, the player's sidecars).
  StreamSubscription<AnalysisOutcome>? _analysisSub;

  @override
  void initState() {
    super.initState();
    _analysisSub = AnalysisCoordinator.instance.completions.listen((o) {
      if (o.stamp != _baseline.stamp || !mounted) return;
      setState(() {
        if (o.record != null) _baseline = o.record!;
        _waveFuture = _loadWave();
        _playerReloadToken++;
      });
    });
    // Build36: entering a detail page is a recovery point - if
    // this record's analysis died with a previous process, the
    // scan re-enqueues it; when it reports this record was
    // picked up, rebuild so the analysing card shows the state
    // of the job this page just started.
    unawaited(recoverPendingAnalyses().then((stamps) {
      if (mounted && stamps.contains(_baseline.stamp)) {
        setState(() {});
      }
    }));
  }

  @override
  void dispose() {
    _analysisSub?.cancel();
    _link.dispose();
    super.dispose();
  }

  // Waveform re-derived from the stored sidecar, plus its extract
  // block (build17: a failed baseline analysis must show its
  // failure reason, not a zero-frame quality verdict).
  Future<(CaptureAnalysis?, WaveExtractInfo?)> _loadWave() async {
    try {
      final dir = await mediaProtoDir();
      final f = File('${dir.path}/${_baseline.stamp}.wave.json');
      if (!await f.exists()) return (null, null);
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final frames = [
        for (final e in (j['series'] as List))
          frameFromJson(e as Map<String, dynamic>)
      ];
      return (
        analyzeCapture(frames,
            source: frameSourceFromSidecar(j), captureQc: _baseline.qcCode),
        parseWaveExtract(j)
      );
    } catch (_) {
      return (null, null);
    }
  }

  /// Push the recorder for a fresh baseline; when it reports a
  /// saved recording (RecordPage pops true after its done page),
  /// reload the store and show the NEWEST baseline - the one just
  /// recorded. Older baselines stay on disk and in the archive
  /// (loadBaselines is newest-first and nothing deletes them).
  Future<void> _rerecord() async {
    final saved = await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const RecordPage(mode: 'baseline')));
    if (saved != true || !mounted) return;
    final all = await loadBaselines();
    if (!mounted || all.isEmpty) return;
    setState(() {
      _baseline = all.first;
      _waveFuture = _loadWave();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final baseline = _baseline;
    // Build36: same honesty rule as the attack detail page -
    // the pending wording follows the record's job (see
    // pendingDisplayFor), not the state field alone.
    final pendingDisplay = baseline.isAnalyzing
        ? pendingDisplayFor(baseline,
            jobActive: AnalysisCoordinator.instance.isActive(baseline.stamp),
            now: DateTime.now())
        : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.baselineDetailTitle),
        actions: [
          // Build32 (item B): baselines carry the same remark +
          // delete actions as attacks. Deleting the current
          // baseline pops the page; baseline presence is derived
          // from the store on every surface, so the archive and
          // home immediately offer a fresh recording again.
          RecordActionsMenu(
            s: s,
            record: _baseline,
            onDeleted: () => Navigator.of(context).pop(),
            onRemarkSaved: (u) => setState(() => _baseline = u),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          VideoWithHeadPose(
              path: baseline.videoPath,
              stamp: baseline.stamp,
              link: _link,
              reloadToken: _playerReloadToken),
          const SizedBox(height: 12),
          Text(
            '${baseline.dateLabel} · ${s.qcVerdict(qcLabel(s, baseline.qcCode))}',
            style: const TextStyle(fontSize: 16, height: 1.6),
          ),
          if (baseline.remark.isNotEmpty) ...[
            const SizedBox(height: 10),
            remarkCard(s, baseline.remark),
          ],
          const SizedBox(height: 12),
          FutureBuilder<(CaptureAnalysis?, WaveExtractInfo?)>(
            future: _waveFuture,
            builder: (context, snap) {
              // Build35 (item A): a record whose background
              // analysis is still running shows the analysing
              // state here - never the "insufficient" card its
              // not-yet-landed sidecar would otherwise produce.
              // Build36: a stale pending record reads "analysis
              // incomplete" (no spinner, no ~2-minute promise),
              // and the hint shows only while its job is
              // actually queued or running.
              if (baseline.isAnalyzing) {
                if (pendingDisplay == PendingDisplay.incomplete) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(s.stateAnalysisIncomplete,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                  );
                }
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 10),
                      Text(s.stateAnalyzing,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                      if (pendingDisplay == PendingDisplay.active) ...[
                        const SizedBox(height: 6),
                        Text(s.analysisPendingHint,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 13, color: Colors.grey)),
                        const SizedBox(height: 4),
                        AnalysisCountdownLine(
                            stamp: baseline.stamp,
                            fallbackAnchor: baseline.landedAt),
                      ],
                    ]),
                  ),
                );
              }
              if (snap.connectionState != ConnectionState.done) {
                return const SizedBox(height: 24);
              }
              final w = snap.data?.$1;
              if (w == null) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(s.waveInsufficient,
                        style: const TextStyle(fontSize: 15, color: Colors.grey)),
                  ),
                );
              }
              return WaveCard(
                  wave: w, extract: snap.data?.$2, onSeekFraction: _link.seekToFraction);
            },
          ),
          const SizedBox(height: 10),
          // Re-analyze this baseline's stored video in place
          // (build17) - the 08:29 baseline stuck at "analyzing…"
          // under build16 can be completed from here.
          ReanalyzeSection(
            record: baseline,
            onDone: (_) => setState(() {
              _waveFuture = _loadWave();
              _playerReloadToken++;
            }),
          ),
          const SizedBox(height: 10),
          // Re-record entry (build20): the only route back into a
          // fresh baseline when today's check-in does not offer
          // the home-page button. The new recording becomes the
          // comparison baseline; this one stays in the archive.
          OutlinedButton.icon(
            onPressed: _rerecord,
            icon: const Icon(Icons.videocam),
            label: Text(s.rerecordBaseline,
                style: const TextStyle(fontSize: 17)),
          ),
        ],
      ),
    );
  }
}

class AttackDetail extends StatefulWidget {
  final Attack attack;
  const AttackDetail({super.key, required this.attack});
  @override
  State<AttackDetail> createState() => _AttackDetailState();
}

class _AttackDetailState extends State<AttackDetail> {
  bool compare = false;

  // Build32 (item B): the record as this page currently knows
  // it - a remark saved from the actions menu replaces it in
  // place (widget.attack is the arrival snapshot).
  late StoredAttack? _stored = widget.attack.stored;

  /// Waveform-tap seek channel to this page's player (build27).
  /// Only THIS attack's own card is wired to it - the baseline
  /// comparison card belongs to a different recording and stays
  /// inert.
  final ReplayLink _link = ReplayLink();

  /// Build35 (item A): the background-analysis subscription -
  /// when this record's queued analysis lands while the page is
  /// open, the header chip's summary override, the waveform and
  /// the player's sidecars all refresh in place.
  StreamSubscription<AnalysisOutcome>? _analysisSub;

  @override
  void initState() {
    super.initState();
    _analysisSub = AnalysisCoordinator.instance.completions.listen((o) {
      if (o.stamp != widget.attack.stored?.stamp || !mounted) return;
      setState(() {
        if (o.record != null) _stored = o.record;
        _summaryOverride = o.waveSummary ?? _summaryOverride;
        _waveFuture = _loadWave();
        _playerReloadToken++;
      });
    });
    // Build36: entering a detail page is a recovery point - if
    // this record's analysis died with a previous process, the
    // scan re-enqueues it; when it reports this record was
    // picked up, rebuild so the analysing card shows the state
    // of the job this page just started.
    unawaited(recoverPendingAnalyses().then((stamps) {
      if (mounted && stamps.contains(widget.attack.stored?.stamp)) {
        setState(() {});
      }
    }));
  }

  @override
  void dispose() {
    _analysisSub?.cancel();
    _link.dispose();
    super.dispose();
  }

  late Future<(CaptureAnalysis?, WaveExtractInfo?)> _waveFuture =
      _loadWaveTracked();
  late final Future<(List<double>, double, double)?> _gyroFuture = _loadGyro();
  late final Future<(CaptureAnalysis, StoredAttack, WaveExtractInfo?)?>
      _baselineFuture = _loadBaselineWaveTracked();

  // Build36 (item E): the two analyses behind the comparison
  // pair, cached as their futures land so the pair's ONE
  // shared y range can be computed the moment both exist (the
  // futures complete independently; whichever lands second
  // triggers the rebuild that puts both cards on the shared
  // scale).
  CaptureAnalysis? _attackWaveCache;
  CaptureAnalysis? _baselineWaveCache;

  Future<(CaptureAnalysis?, WaveExtractInfo?)> _loadWaveTracked() {
    final f = _loadWave();
    f.then((v) {
      final w = v.$1;
      if (mounted && w != null) setState(() => _attackWaveCache = w);
    });
    return f;
  }

  Future<(CaptureAnalysis, StoredAttack, WaveExtractInfo?)?>
      _loadBaselineWaveTracked() {
    final f = _loadBaselineWave();
    f.then((v) {
      if (mounted && v != null) {
        setState(() => _baselineWaveCache = v.$1);
      }
    });
    return f;
  }

  /// The comparison pair's single y range: report.dart's
  /// sharedWaveRange over BOTH series (deep baseline spike
  /// included - the range comes from the data, never clipped
  /// for looks). Null until both analyses have landed; the
  /// cards then fall back to their own scale rather than
  /// pretending to compare.
  (double, double)? get _compareRange {
    final a = _attackWaveCache, b = _baselineWaveCache;
    if (a == null || b == null) return null;
    return sharedWaveRange(a.seriesH, b.seriesH);
  }

  // After a re-analysis the stored meta carries a new wave
  // summary; the header chip reads this override until the page
  // is rebuilt from the archive.
  Map<String, dynamic>? _summaryOverride;

  /// Build35 (item B): bumped whenever this record's sidecars may
  /// have changed (a re-analysis finishing here; the background
  /// analysis completing, item A) so the player re-reads them.
  int _playerReloadToken = 0;

  String get _triKeyNow {
    final st = widget.attack.stored;
    if (st == null) return widget.attack.triKey; // demo record
    // Build26: same qc=poor overlay as StoredAttack.triKey - a
    // poor-capture record never presents a verdict chip.
    if (st.qcCode == 'poor') return 'insufficientQuality';
    final ws = _summaryOverride ?? st.waveSummary;
    final tri = ws?['tri_display'];
    if (tri == 'suspectedNystagmus') return 'suspected';
    if (tri == 'notSeen') return 'noneSeen';
    return 'insufficientQuality';
  }

  // Real records: re-derive the waveform analysis from the stored
  // .wave.json frame series (every number reproducible from disk),
  // together with the sidecar's extract block (build17: the card
  // needs the failure reason, not just the frames).
  Future<(CaptureAnalysis?, WaveExtractInfo?)> _loadWave() async {
    final st = widget.attack.stored;
    if (st == null) return (null, null);
    try {
      final dir = await mediaProtoDir();
      final f = File('${dir.path}/${st.stamp}.wave.json');
      if (!await f.exists()) return (null, null);
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final frames = [
        for (final e in (j['series'] as List))
          frameFromJson(e as Map<String, dynamic>)
      ];
      return (
        analyzeCapture(frames,
            source: frameSourceFromSidecar(j), captureQc: st.qcCode),
        parseWaveExtract(j)
      );
    } catch (_) {
      return (null, null);
    }
  }

  // Head-motion from the record's REAL gyro sidecar (audit 1-2: the
  // card previously drew a scripted bump and a scripted verdict for
  // every real record; the gyro file was never opened).
  // Returns (magnitude series, mean, peak) in rad/s.
  Future<(List<double>, double, double)?> _loadGyro() async {
    final st = widget.attack.stored;
    if (st == null) return null;
    try {
      final dir = await mediaProtoDir();
      final f = File('${dir.path}/${st.stamp}.gyro.json');
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final samples = j['samples'] as List? ?? const [];
      final mags = <double>[];
      for (final e in samples) {
        final m = e as Map<String, dynamic>;
        final x = (m['x'] as num).toDouble();
        final y = (m['y'] as num).toDouble();
        final z = (m['z'] as num).toDouble();
        mags.add(math.sqrt(x * x + y * y + z * z));
      }
      if (mags.length < 2) return null;
      var sum = 0.0, peak = 0.0;
      for (final v in mags) {
        sum += v;
        if (v > peak) peak = v;
      }
      return (mags, sum / mags.length, peak);
    } catch (_) {
      return null;
    }
  }

  // Newest baseline's waveform, for the comparison toggle (spec
  // item 13 - the toggle existed only on the demo branch, opening
  // onto a static note). Returns the baseline record WITH its
  // analysis: the comparison header prints the baseline's REAL
  // date (the compareBaseline label itself used to carry a
  // hardcoded prototype date in every locale).
  Future<(CaptureAnalysis, StoredAttack, WaveExtractInfo?)?>
      _loadBaselineWave() async {
    if (widget.attack.stored == null) return null;
    try {
      final baselines = await loadBaselines();
      if (baselines.isEmpty) return null;
      final baseline = baselines.first;
      final dir = await mediaProtoDir();
      final f = File('${dir.path}/${baseline.stamp}.wave.json');
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final frames = [
        for (final e in (j['series'] as List))
          frameFromJson(e as Map<String, dynamic>)
      ];
      return (
        analyzeCapture(frames,
            source: frameSourceFromSidecar(j), captureQc: baseline.qcCode),
        baseline,
        parseWaveExtract(j)
      );
    } catch (_) {
      return null;
    }
  }
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final attack = widget.attack;
    // Build36: what this page may honestly say about a pending
    // record - a live job earns "analysing" plus the ~2-minute
    // hint; a record whose job died with the process and was
    // never resumed reads "analysis incomplete" instead.
    final pendingDisplay = (_stored?.isAnalyzing ?? false)
        ? pendingDisplayFor(_stored!,
            jobActive: AnalysisCoordinator.instance.isActive(_stored!.stamp),
            now: DateTime.now())
        : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(attack.dateLabel),
        actions: [
          // Build32 (item B): remark + delete for real records.
          // Deleting pops the page - the record it showed is
          // gone; the archive reloads on return as always.
          if (_stored != null)
            RecordActionsMenu(
              s: s,
              record: _stored!,
              onDeleted: () => Navigator.of(context).pop(),
              onRemarkSaved: (u) => setState(() => _stored = u),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Build19: video + synced head-pose replay when the
          // record has gyro data; plain video box otherwise (demo
          // records pass a null stamp and get the plain box).
          VideoWithHeadPose(
              path: attack.stored?.videoPath,
              stamp: attack.stored?.stamp,
              link: _link,
              reloadToken: _playerReloadToken),
          if (attack.stored == null) ...[
            const SizedBox(height: 8),
            // The demo banner must survive INTO the detail page
            // (audit 1-3): the list pages label demo data, the
            // detail page used to present scripted clinical text
            // with no label at all.
            Text('· ${s.demoDataNote}',
                style: const TextStyle(fontSize: 13, color: Colors.grey)),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, children: [
            Chip(
              avatar: const Icon(Icons.verified, size: 18, color: Color(0xFF2E7D32)),
              // Build35 (item A): a pending record's chip reads
              // "analysing" - its empty wave summary would
              // otherwise map to the insufficient-quality label
              // while its analysis is still running. Build36: a
              // stale pending record's chip tells the truth -
              // "analysis incomplete".
              label: Text(pendingDisplay == PendingDisplay.incomplete
                  ? s.stateAnalysisIncomplete
                  : (_stored?.isAnalyzing ?? false)
                      ? s.stateAnalyzing
                      : triLabel(s, _triKeyNow)),
            ),
            Chip(
              avatar: const Icon(Icons.person, size: 18),
              label: Text('${s.recorderLabel}: ${recorderLabel(s, attack.recorderKey)}'),
            ),
            if (attack.severity > 0)
              Chip(
                avatar: const Icon(Icons.favorite, size: 18, color: Color(0xFFE64B35)),
                label: Text('${s.severityLabel}: ${attack.severity}/5'),
              ),
          ]),
          // Build32 (item B): the record's remark, when it has
          // one (edit via the app-bar menu).
          if ((_stored?.remark ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            remarkCard(s, _stored!.remark),
          ],
          const SizedBox(height: 14),
          if (attack.stored != null) ...[
            FutureBuilder<(CaptureAnalysis?, WaveExtractInfo?)>(
              future: _waveFuture,
              builder: (context, snap) {
                // Build35 (item A): still analysing - the
                // analysing card stands where the waveform will
                // appear, not the "insufficient" reading.
                // Build36: the wording follows the JOB, not the
                // state field alone - a pending record whose job
                // died with the process reads "analysis
                // incomplete" (no spinner, no ~2-minute promise;
                // the re-analysis entry below is the way
                // forward), and the hint shows only while a job
                // for this record is actually queued or running.
                if (_stored?.isAnalyzing ?? false) {
                  if (pendingDisplay == PendingDisplay.incomplete) {
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(s.stateAnalysisIncomplete,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                    );
                  }
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 10),
                        Text(s.stateAnalyzing,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                        if (pendingDisplay == PendingDisplay.active) ...[
                          const SizedBox(height: 6),
                          Text(s.analysisPendingHint,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 13, color: Colors.grey)),
                          const SizedBox(height: 4),
                          AnalysisCountdownLine(
                              stamp: _stored!.stamp,
                              fallbackAnchor: _stored!.landedAt),
                        ],
                      ]),
                    ),
                  );
                }
                if (snap.connectionState != ConnectionState.done) {
                  return const SizedBox(height: 24);
                }
                final w = snap.data?.$1;
                if (w == null) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(s.waveInsufficient,
                          style: const TextStyle(fontSize: 15, color: Colors.grey)),
                    ),
                  );
                }
                return WaveCard(
                    wave: w,
                    extract: snap.data?.$2,
                    onSeekFraction: _link.seekToFraction,
                    // Build36 (item E): with the comparison open,
                    // this card renders on the pair's shared
                    // range; closed, its own scale as before.
                    sharedRange: compare ? _compareRange : null);
              },
            ),
            const SizedBox(height: 10),
            // Re-analyze this record's stored video in place
            // (build17): recovers records whose build16 analysis
            // failed or never landed (app killed mid-pass).
            ReanalyzeSection(
              record: attack.stored!,
              onDone: (summary) => setState(() {
                _summaryOverride = summary;
                _waveFuture = _loadWaveTracked();
                _playerReloadToken++;
              }),
            ),
            // Baseline comparison for REAL records (spec item 13):
            // the newest baseline's own waveform under this attack's.
            FutureBuilder<(CaptureAnalysis, StoredAttack, WaveExtractInfo?)?>(
              future: _baselineFuture,
              builder: (context, snap) {
                final data = snap.data;
                if (data == null) return const SizedBox.shrink();
                final bw = data.$1;
                final baseline = data.$2;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.compareBaseline),
                      value: compare,
                      onChanged: (v) => setState(() => compare = v),
                    ),
                    if (compare) ...[
                      // The baseline's real date + qc, same shape
                      // as the archive baseline card - never a date
                      // baked into a label string.
                      Text(
                          '${s.baselineTitlePlain} · ${baseline.dateLabel} · ${s.qcVerdict(qcLabel(s, baseline.qcCode))}',
                          style: const TextStyle(
                              fontSize: 14, color: Colors.black54)),
                      const SizedBox(height: 4),
                      // Build36 (item E): the baseline card
                      // renders on the SAME range as the attack
                      // card above - one scale for the pair.
                      WaveCard(
                          wave: bw,
                          extract: data.$3,
                          sharedRange: _compareRange),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
          ],
          if (attack.stored == null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    // Label wraps instead of pushing the tri-state
                    // text 268 px off-screen at 1.5x font scale
                    // (audit 4-1).
                    Expanded(
                      child: Text(s.wfLabel,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    ),
                    const SizedBox(width: 8),
                    Container(width: 14, height: 14, color: const Color(0x33E64B35)),
                    const SizedBox(width: 6),
                    Text(triLabel(s, attack.triKey), style: const TextStyle(fontSize: 13, color: Colors.black54)),
                  ]),
                  const SizedBox(height: 10),
                  Container(
                    height: 120,
                    decoration: BoxDecoration(border: Border.all(color: Colors.grey), borderRadius: BorderRadius.circular(8)),
                    child: CustomPaint(painter: WavePainter(), child: const SizedBox.expand()),
                  ),
                  const SizedBox(height: 8),
                  Text(s.screeningMark(triLabel(s, attack.triKey))),
                  const Divider(height: 22),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.compareBaseline),
                    value: compare,
                    onChanged: (v) => setState(() => compare = v),
                  ),
                  if (compare) ...[
                    Container(
                      height: 90,
                      decoration: BoxDecoration(border: Border.all(color: Colors.grey), borderRadius: BorderRadius.circular(8)),
                      child: Center(child: Text(s.baselineTraceNote, style: const TextStyle(color: Colors.grey))),
                    ),
                    const SizedBox(height: 6),
                    Text(s.compareExplainer),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (attack.stored == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(s.detailBody(attack.severity, triggerLabel(s, attack.triggerKey), recorderLabel(s, attack.recorderKey)),
                    style: const TextStyle(fontSize: 16, height: 1.6)),
              ),
            )
          else
            // Real record: compose the facts from what was actually
            // recorded - the demo template hardcodes symptoms and
            // must never describe a real attack.
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                    [
                      if (attack.severity > 0)
                        '${s.severityLabel}: ${attack.severity}/5',
                      '${s.triggerLabel}: ${triggerLabel(s, attack.triggerKey)}',
                      '${s.recorderLabel}: ${recorderLabel(s, attack.recorderKey)}',
                      // qc was written into every meta but never read
                      // back anywhere (audit block-2 minor).
                      s.qcVerdict(qcLabel(s, attack.stored!.qcCode)),
                      if (attack.stored!.durationKey.isNotEmpty)
                        '${s.howLongLast}: ${durationLabel(s, attack.stored!.durationKey)}',
                      if (attack.stored!.symptomKeys.isNotEmpty)
                        '${s.otherSymptoms}: ${attack.stored!.symptomKeys.map((k) => symptomLabel(s, k)).join(' · ')}',
                    ].join('\n'),
                    style: const TextStyle(fontSize: 16, height: 1.6)),
              ),
            ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.headMotionLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 10),
                  if (attack.stored == null)
                    // Demo record: no gyro exists; say so instead of
                    // the scripted "one head turn at 0:12" verdict.
                    Text(s.demoDataNote,
                        style: const TextStyle(fontSize: 15, color: Colors.grey))
                  else
                    FutureBuilder<(List<double>, double, double)?>(
                      future: _gyroFuture,
                      builder: (context, snap) {
                        if (snap.connectionState != ConnectionState.done) {
                          return const SizedBox(height: 24);
                        }
                        final g = snap.data;
                        if (g == null) {
                          return Text(s.headMotionNone,
                              style: const TextStyle(fontSize: 15, color: Colors.grey));
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 56,
                              decoration: BoxDecoration(border: Border.all(color: Colors.grey), borderRadius: BorderRadius.circular(8)),
                              child: CustomPaint(painter: GyroTracePainter(g.$1), child: const SizedBox.expand()),
                            ),
                            const SizedBox(height: 8),
                            Text(s.headMotionStats(
                                g.$2.toStringAsFixed(2), g.$3.toStringAsFixed(2))),
                          ],
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => shareAttackRecord(context, s, attack,
                videoPath: attack.stored?.videoPath),
            icon: const Icon(Icons.share),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(s.shareReport, style: const TextStyle(fontSize: 19)),
            ),
          ),
        ],
      ),
    );
  }
}

class WavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF3C5488)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path();
    final mid = size.height / 2;
    path.moveTo(0, mid);
    double x = 0;
    while (x < size.width) {
      final slowEnd = x + 26;
      path.lineTo(slowEnd, mid - 22 * math.sin((x / size.width) * math.pi));
      path.lineTo(slowEnd + 4, mid + 18);
      x = slowEnd + 4;
    }
    canvas.drawPath(path, paint);
    final hl = Paint()..color = const Color(0x33E64B35);
    canvas.drawRect(Rect.fromLTWH(size.width * 0.3, 0, size.width * 0.35, size.height), hl);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// (HeadTracePainter - the scripted "one bump at 40%" drawing - was
// removed in the audit-15 fix round; real records paint their gyro
// series with GyroTracePainter.)

// ---------- doctor view + PDF ----------
class DoctorView extends StatefulWidget {
  const DoctorView({super.key});
  @override
  State<DoctorView> createState() => _DoctorViewState();
}

class _DoctorViewState extends State<DoctorView> {
  late final Future<List<StoredAttack>> _future = loadAttacks();

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.doctorTitle)),
      body: FutureBuilder<List<StoredAttack>>(
        future: _future,
        builder: (context, snap) {
          final records = snap.data ?? const <StoredAttack>[];
          // Build24 (item G): the demo-list fallback is gone here
          // too - with no real records the doctor view states the
          // real count (zero) and lists nothing.
          final attacks = [for (final r in records) attackFromStored(r)];
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // The header states only what the list below actually
              // contains (the pre-build15 header claimed a 3-month
              // window and an adherence rate we do not have).
              Text(s.doctorSummaryReal(attacks.length),
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
              const Divider(height: 32),
              ...attacks.map((a) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        a.severity > 0
                            ? s.doctorLine(a.dateLabel, a.severity)
                            : s.doctorLineNoSev(a.dateLabel),
                        style: const TextStyle(fontSize: 20)),
                    subtitle: Text(s.doctorSub(triggerLabel(s, a.triggerKey), triLabel(s, a.triKey), recorderLabel(s, a.recorderKey)),
                        style: const TextStyle(fontSize: 16)),
                    // No fake "play" affordance (audit 2-2): the row
                    // opens the detail page, where the video plays.
                    trailing: const Icon(Icons.chevron_right, size: 30),
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => AttackDetail(attack: a))),
                  )),
            ],
          );
        },
      ),
    );
  }
}

// ---------- Visit report (step 9: real PDF from real records) ----------

/// Render the on-screen waveform painter to PNG bytes for the PDF,
/// so the printed curve is the same one the app displays.
Future<Uint8List?> _waveformPng(List<double> series) async {
  try {
    final rec = PictureRecorder();
    final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, 900, 300));
    _WavePainter(series).paint(canvas, const Size(900, 300));
    final img = await rec.endRecording().toImage(900, 300);
    final data = await img.toByteData(format: ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Key on the PDF preview's trend CHARTS area (build35, item D) -
/// present only when the trend is non-sparse, so tests (and
/// readers) can tell the charts apart from the counts-only block.
const pdfPreviewTrendChartsKey = ValueKey('pdfPreviewTrendCharts');

/// In-app bars for the preview's trend block (build35, item D):
/// the same series the PDF paints with _paintBars - scale = the
/// series maximum, zero values leave honest gaps, baseline drawn.
class _TrendBars extends StatelessWidget {
  final List<int> values;
  const _TrendBars({required this.values});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 72,
        child: CustomPaint(
            painter: _TrendBarsPainter(values), size: Size.infinite),
      );
}

class _TrendBarsPainter extends CustomPainter {
  final List<int> values;
  const _TrendBarsPainter(this.values);
  @override
  void paint(Canvas canvas, Size size) {
    var maxV = 0;
    for (final v in values) {
      if (v > maxV) maxV = v;
    }
    final top = maxV <= 0 ? 1 : maxV;
    const gap = 3.0;
    final bw = (size.width - gap * (values.length - 1)) / values.length;
    final axis = Paint()
      ..color = const Color(0xFFB0BEC5)
      ..strokeWidth = 1;
    canvas.drawLine(
        Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5),
        axis);
    final bar = Paint()..color = const Color(0xFF3C5488);
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v <= 0) continue;
      final h = (size.height - 1) * v / top;
      canvas.drawRect(
          Rect.fromLTWH(i * (bw + gap), size.height - h, bw, h), bar);
    }
  }

  @override
  bool shouldRepaint(_TrendBarsPainter old) => old.values != values;
}

/// In-app DHI line for the preview's trend block (build35,
/// item D): x = time within the window, y = the raw total on its
/// fixed 0-100 scale - the same mapping the PDF's _paintDhiLine
/// uses, never rescaled to the data.
class _TrendDhiLine extends StatelessWidget {
  final TrendData trend;
  const _TrendDhiLine({required this.trend});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 56,
        child: CustomPaint(
            painter: _TrendDhiPainter(trend), size: Size.infinite),
      );
}

class _TrendDhiPainter extends CustomPainter {
  final TrendData trend;
  const _TrendDhiPainter(this.trend);
  @override
  void paint(Canvas canvas, Size size) {
    final axis = Paint()
      ..color = const Color(0xFFB0BEC5)
      ..strokeWidth = 1;
    canvas.drawLine(
        Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5),
        axis);
    final spanMs = trend.windowDays * 86400000.0;
    final startMs = trend.windowStart.millisecondsSinceEpoch.toDouble();
    Offset xy((DateTime, int) p) => Offset(
          (p.$1.millisecondsSinceEpoch - startMs) / spanMs * size.width,
          size.height - 1 - (p.$2 / 100) * (size.height - 2),
        );
    final pts = [for (final p in trend.dhiPoints) xy(p)];
    if (pts.length < 2) return;
    final line = Paint()
      ..color = const Color(0xFF3C5488)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, line);
    final dot = Paint()..color = const Color(0xFF3C5488);
    for (final p in pts) {
      canvas.drawCircle(p, 2.2, dot);
    }
  }

  @override
  bool shouldRepaint(_TrendDhiPainter old) => old.trend != trend;
}

class PdfPreview extends StatefulWidget {
  const PdfPreview({super.key});
  @override
  State<PdfPreview> createState() => _PdfPreviewState();
}

class _PdfPreviewState extends State<PdfPreview> {
  bool loading = true;
  bool generating = false;
  ReportData? data;
  List<StoredNote> notes = const [];
  List<StoredAttack> attacks = const [];
  Map<String, dynamic> checkins = const {};
  List<StoredDhi> dhi = const [];
  CaptureAnalysis? repWave;
  StoredAttack? repAttack;
  CaptureAnalysis? baseWave;
  StoredAttack? baseRec;
  TrendData? trend;
  Uint8List? fontBytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await loadAttacks();
    final c = await loadCheckins();
    final n = await loadNotes();
    final d = await loadDhiResults();
    Uint8List? fb;
    try {
      fb = (await rootBundle.load('assets/fonts/NotoSansCJK-Subset.ttf'))
          .buffer
          .asUint8List();
    } catch (_) {}
    // Representative waveform: the newest attack that has a stored
    // frame series, re-analysed from disk like the detail page does.
    CaptureAnalysis? wave;
    StoredAttack? waveAttack;
    try {
      final dir = await mediaProtoDir();
      for (final atk in a) {
        final f = File('${dir.path}/${atk.stamp}.wave.json');
        if (!await f.exists()) continue;
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final frames = [
          for (final e in (j['series'] as List))
            frameFromJson(e as Map<String, dynamic>)
        ];
        if (frames.length < 10) continue;
        wave = analyzeCapture(frames,
            source: frameSourceFromSidecar(j), captureQc: atk.qcCode);
        waveAttack = atk;
        break;
      }
    } catch (_) {}
    // Comparison baseline (build27 item 4): the newest baseline
    // with a stored frame series, loaded the same way. Absent or
    // unreadable -> the PDF simply omits the comparison block.
    CaptureAnalysis? bWave;
    StoredAttack? bRec;
    try {
      final dir = await mediaProtoDir();
      for (final b in await loadBaselines()) {
        final f = File('${dir.path}/${b.stamp}.wave.json');
        if (!await f.exists()) continue;
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final frames = [
          for (final e in (j['series'] as List))
            frameFromJson(e as Map<String, dynamic>)
        ];
        if (frames.length < 10) continue;
        bWave = analyzeCapture(frames,
            source: frameSourceFromSidecar(j), captureQc: b.qcCode);
        bRec = b;
        break;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      attacks = a;
      checkins = c;
      notes = n;
      dhi = d;
      fontBytes = fb;
      repWave = wave;
      repAttack = waveAttack;
      baseWave = bWave;
      baseRec = bRec;
      trend = computeTrend(attacks: a, dhiHistory: d, now: DateTime.now());
      data = buildReportData(
          attacks: a, checkins: c, notes: n, dhiResults: d);
      loading = false;
    });
  }

  ReportStrings _strings(S s, ReportData d, String locale) {
    final dfDay = DateFormat.yMMMd(locale);
    String factLine(StoredAttack a) => [
          if (a.severity > 0) '${s.severityLabel}: ${a.severity}/5',
          '${s.triggerLabel}: ${triggerLabel(s, a.triggerKey)}',
          '${s.recorderLabel}: ${recorderLabel(s, a.recorderKey)}',
          if (a.durationKey.isNotEmpty)
            '${s.howLongLast}: ${durationLabel(s, a.durationKey)}',
          if (a.symptomKeys.isNotEmpty)
            '${s.otherSymptoms}: ${a.symptomKeys.map((k) => symptomLabel(s, k)).join(' · ')}',
        ].join(' · ');
    String waveLine(StoredAttack a) => reportWaveLine(s, a);

    return ReportStrings(
      appName: s.appTitle,
      overview: s.repOverview,
      periodLine: d.attacks.isEmpty
          ? ''
          : s.repPeriod(dfDay.format(d.attacks.last.startedAt),
              dfDay.format(d.attacks.first.startedAt)),
      countsLine: s.repCounts(d.attacks.length, d.checkinDays, d.dizzyDays),
      listTitle: s.repList,
      waveTitle: s.repWave,
      dhiTitle: s.repDhi,
      notesTitle: s.repNotes,
      disclaimer: s.repDisclaimer,
      empty: s.repEmpty,
      trendTitle: s.repTrendTitle,
      trendSummary: (a30, a90, dhiN) => s.repTrendSummary(a30, a90, dhiN),
      trendFreqLabel: s.repTrendFreq,
      trendDurLabel: s.repTrendDur,
      trendDhiLabel: s.repTrendDhi,
      durationLabel: (k) => durationLabel(s, k),
      compareTitle: s.repCompareTitle,
      factLine: factLine,
      waveLine: waveLine,
      dhiLine: (dd) =>
          '${dfDay.format(DateTime.fromMillisecondsSinceEpoch(dd.ts))} · ${s.dhiTotal}: ${dd.total} / 100',
    );
  }

  Future<void> _generate() async {
    final d = data;
    if (d == null || fontBytes == null || generating) return;
    setState(() => generating = true);
    try {
      final s = S.of(context);
      final locale = Localizations.localeOf(context).toString();
      final png =
          repWave == null ? null : await _waveformPng(repWave!.seriesH);
      final caption = repAttack == null
          ? null
          : DateFormat.yMMMd(locale).add_Hm().format(repAttack!.startedAt);
      String sigmaOf(CaptureAnalysis a) =>
          a.sigmaAbstained ? '—' : 'σ̂ ${a.sigmaU.toStringAsFixed(4)} u';
      final dtf = DateFormat('yyyy-MM-dd HH:mm');
      final compare = buildWaveCompare(
        attack: repWave,
        baseline: baseWave,
        attackLabel: repAttack == null
            ? ''
            : '${dtf.format(repAttack!.startedAt)} · ${sigmaOf(repWave!)}',
        baselineLabel: baseRec == null
            ? ''
            : '${s.baselineTitlePlain} ${dtf.format(baseRec!.startedAt)} · ${sigmaOf(baseWave!)}',
      );
      final bytes = await buildReportPdf(d, _strings(s, d, locale),
          fontBytes: fontBytes!,
          locale: locale,
          wavePng: png,
          waveCaption: caption,
          trend: trend,
          waveCompare: compare);
      await Printing.sharePdf(bytes: bytes, filename: 'dizzy-today-report.pdf');
    } catch (_) {
      if (mounted) {
        // A generation failure is not "no records" (audit 3-6):
        // the page above lists the records while this said there
        // were none.
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(S.of(context).repGenFailed)));
      }
    }
    if (mounted) setState(() => generating = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final locale = Localizations.localeOf(context).toString();
    final d = data;
    return Scaffold(
      appBar: AppBar(title: Text(s.pdfTitle)),
      body: loading || d == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(s.repDisclaimer,
                    style: const TextStyle(fontSize: 13, color: Colors.grey)),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.repOverview,
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        if (d.attacks.isNotEmpty)
                          Text(
                              _strings(s, d, locale).periodLine,
                              style: const TextStyle(fontSize: 15)),
                        Text(_strings(s, d, locale).countsLine,
                            style: const TextStyle(fontSize: 15)),
                        if (d.latestDhi != null) ...[
                          const SizedBox(height: 6),
                          Text(_strings(s, d, locale).dhiLine(d.latestDhi!),
                              style: const TextStyle(fontSize: 15)),
                        ],
                        if (d.isEmpty)
                          Text(s.repEmpty,
                              style: const TextStyle(fontSize: 15)),
                      ],
                    ),
                  ),
                ),
                // Build35 (item D): the trend block. Through
                // build34 this preview rendered the overview and
                // the waveform but NEVER the trend - while the
                // PDF it previews carried the block all along
                // (build27 item 3), so what the user checked on
                // this page was not what the doctor received.
                // Rendered here with the SAME TrendData the page
                // hands to buildReportPdf and the SAME guards:
                // hasContent -> title + summary line; !sparse ->
                // the weekly / duration / DHI charts; no content
                // -> no block at all.
                if (trend != null && trend!.hasContent) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.repTrendTitle,
                              style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          Text(
                              _strings(s, d, locale).trendSummary(
                                  trend!.attacks30,
                                  trend!.attacks90,
                                  trend!.dhiPoints.length),
                              style: const TextStyle(fontSize: 15)),
                          if (!trend!.sparse)
                            Column(
                              key: pdfPreviewTrendChartsKey,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 12),
                                Text(s.repTrendFreq,
                                    style: const TextStyle(
                                        fontSize: 13, color: Colors.grey)),
                                const SizedBox(height: 4),
                                _TrendBars(values: trend!.weeklyCounts),
                                if (trend!.durationKnown > 0) ...[
                                  const SizedBox(height: 12),
                                  Text(s.repTrendDur,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          color: Colors.grey)),
                                  const SizedBox(height: 4),
                                  _TrendBars(
                                      values: trend!.durationBuckets),
                                  const SizedBox(height: 2),
                                  Row(children: [
                                    for (final k in const [
                                      'dur1',
                                      'dur2',
                                      'dur3',
                                      'dur4'
                                    ])
                                      Expanded(
                                        child: Text(durationLabel(s, k),
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                                fontSize: 11,
                                                color: Colors.grey)),
                                      ),
                                  ]),
                                ],
                                const SizedBox(height: 12),
                                Text(s.repTrendDhi,
                                    style: const TextStyle(
                                        fontSize: 13, color: Colors.grey)),
                                const SizedBox(height: 4),
                                _TrendDhiLine(trend: trend!),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (repWave != null) ...[
                  const SizedBox(height: 12),
                  WaveCard(wave: repWave!),
                ],
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(s.repNotes,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold)),
                  ...notes.map((n) => SwitchListTile(
                        title: Text(n.title.isEmpty ? n.body : n.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                            DateFormat.yMMMd(locale).format(
                                DateTime.fromMillisecondsSinceEpoch(n.ts)),
                            style: const TextStyle(fontSize: 13)),
                        value: n.includeInReport,
                        onChanged: (v) async {
                          final updated = [
                            for (final x in notes)
                              x.ts == n.ts
                                  ? x.copyWith(includeInReport: v)
                                  : x
                          ];
                          final ok = await saveAllNotes(updated);
                          if (!mounted) return;
                          if (!ok) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(s.saveFailed)));
                            return;
                          }
                          setState(() {
                            notes = updated;
                            data = buildReportData(
                                attacks: attacks,
                                checkins: checkins,
                                notes: updated,
                                dhiResults: dhi);
                          });
                        },
                      )),
                ],
                const SizedBox(height: 16),
                if (fontBytes == null) ...[
                  // The button below disables itself when the font
                  // failed to load; without this line the user gets a
                  // dead button and no reason (audit 3-6).
                  Text(s.fontFailNote,
                      style: const TextStyle(fontSize: 14, color: Color(0xFFB3261E))),
                  const SizedBox(height: 8),
                ],
                FilledButton.icon(
                  onPressed:
                      generating || fontBytes == null ? null : _generate,
                  icon: const Icon(Icons.share),
                  label: Text(s.shareReport,
                      style: const TextStyle(fontSize: 19)),
                ),
              ],
            ),
    );
  }
}

// ---------- SOS ----------
class SosPage extends StatefulWidget {
  const SosPage({super.key});
  @override
  State<SosPage> createState() => _SosPageState();
}

class _SosPageState extends State<SosPage> {
  int left = 20 * 60;
  bool timeUp = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (left > 0) {
        setState(() => left--);
        if (left == 0) _onTimeUp();
      }
    });
  }

  // Countdown end (audit 1-6): the copy promised a loud alert and a
  // guided help message at zero, but the timer simply stopped. Now
  // zero really does alert - strong repeated vibration + a red
  // time-up state with a one-tap help message the user sends
  // themselves from the share sheet. Still no automatic call or
  // send: that boundary is settled spec, and the copy now matches.
  void _onTimeUp() {
    timer?.cancel();
    setState(() => timeUp = true);
    for (var i = 0; i < 6; i++) {
      Future.delayed(Duration(milliseconds: i * 700),
          () => HapticFeedback.heavyImpact());
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final mm = (left ~/ 60).toString().padLeft(2, '0');
    final ss = (left % 60).toString().padLeft(2, '0');
    return Scaffold(
      backgroundColor: timeUp ? const Color(0xFFFDECEA) : const Color(0xFFFFF3E0),
      appBar: AppBar(title: Text(s.sosTitle)),
      // Scrollable: the fixed column overflowed by 107 px at 1.5x
      // font scale - on the safety page of all pages (audit 4-4).
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(s.sosSitDown, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Text(s.sosBody),
          const SizedBox(height: 16),
          const RedFlagCard(),
          const SizedBox(height: 24),
          if (timeUp)
            Center(
              child: Text(s.sosTimeUp,
                  style: const TextStyle(
                      fontSize: 44,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFB3261E))),
            )
          else
            Center(child: Text('$mm:$ss', style: const TextStyle(fontSize: 72, fontWeight: FontWeight.bold))),
          const SizedBox(height: 32),
          if (timeUp) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE64B35),
                  padding: const EdgeInsets.symmetric(vertical: 18)),
              onPressed: () async {
                try {
                  await SharePlus.instance.share(ShareParams(text: s.sosHelpMsg));
                } catch (_) {}
              },
              icon: const Icon(Icons.share),
              label: Text(s.sosSendHelp, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                padding: const EdgeInsets.symmetric(vertical: 20)),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(s.iAmOk, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}

// ---------- notebook ----------
class NotesPage extends StatefulWidget {
  const NotesPage({super.key});
  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  late Future<List<StoredNote>> _future = loadNotes();

  void _openEditor() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const NoteEditorPage()))
        .then((_) {
      if (mounted) setState(() => _future = loadNotes());
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.notebook)),
      body: FutureBuilder<List<StoredNote>>(
        future: _future,
        builder: (context, snap) {
          final notes = snap.data ?? const <StoredNote>[];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(s.notesPrivacy, style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 12),
              if (notes.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(s.notesEmpty,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.grey, fontSize: 16)),
                ),
              // Real saved notes, newest first (through build11 this
              // page showed one static sample card and the editor
              // discarded its text on save). Tapping opens the note
              // in the editor - through build14 the rows had no
              // onTap, so a long note could never be read back in
              // full, edited or deleted (audit 2-4).
              for (final n in notes)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.note_alt, size: 32),
                    title: Text(
                        n.title.isNotEmpty
                            ? n.title
                            : n.body.split('\n').first,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      n.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () {
                      Navigator.of(context)
                          .push(MaterialPageRoute(
                              builder: (_) => NoteEditorPage(existing: n)))
                          .then((_) {
                        if (mounted) {
                          setState(() => _future = loadNotes());
                        }
                      });
                    },
                  ),
                ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openEditor,
        icon: const Icon(Icons.edit),
        label: Text(s.newNote),
      ),
    );
  }
}

class NoteEditorPage extends StatefulWidget {
  final StoredNote? existing;
  const NoteEditorPage({super.key, this.existing});
  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  final _title = TextEditingController();
  final _body = TextEditingController();

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _title.text = e.title;
      _body.text = e.body;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.noteTitle),
        actions: [
          if (widget.existing != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await deleteNote(widget.existing!.ts);
                if (!context.mounted) return;
                if (!ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(s.saveFailed)));
                  return;
                }
                Navigator.of(context).pop();
              },
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _title,
              decoration: InputDecoration(labelText: s.noteTitleField, border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: TextField(
                controller: _body,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                decoration: InputDecoration(
                  labelText: s.noteBodyField,
                  border: const OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(s.noteLinkNote, style: const TextStyle(color: Colors.grey, fontSize: 14)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () async {
                final title = _title.text.trim();
                final body = _body.text.trim();
                // An empty note no longer "saves" (audit 3-1: it
                // popped with a success toast and stored nothing),
                // and a failed write no longer pretends either.
                if (title.isEmpty && body.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(s.noteEmpty)));
                  return;
                }
                final e = widget.existing;
                final ok = e != null
                    ? await updateNote(StoredNote(
                        ts: e.ts,
                        title: title,
                        body: body,
                        includeInReport: e.includeInReport,
                      ))
                    : await appendNote(StoredNote(
                        ts: DateTime.now().millisecondsSinceEpoch,
                        title: title,
                        body: body,
                      ));
                if (!context.mounted) return;
                if (!ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(s.saveFailed)));
                  return;
                }
                Navigator.of(context).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(s.noteSaved)));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(s.saveNote, style: const TextStyle(fontSize: 20)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- learn + settings ----------
class LearnPage extends StatelessWidget {
  const LearnPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    void go(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    return Scaffold(
      appBar: AppBar(title: Text(s.learnTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(leading: const Icon(Icons.school), title: Text(s.learnTips), subtitle: Text(s.learnTipsSub), onTap: () => go(const TipsPage())),
          ListTile(leading: const Icon(Icons.assignment), title: Text(s.learnDhi), subtitle: Text(s.learnDhiSub), onTap: () => go(const DhiPage())),
          ListTile(leading: const Icon(Icons.self_improvement), title: Text(s.learnRehab), subtitle: Text(s.learnRehabSub), onTap: () => go(const RehabPage())),
          const Divider(),
          // These four rows were dead tiles through build14 - no
          // onTap, indistinguishable from the live entries above
          // (audit 2-3). Each now opens a real page built from
          // content the app already ships.
          ListTile(leading: const Icon(Icons.videocam), title: Text(s.learnGuide), subtitle: Text(s.learnGuideSub), onTap: () => go(const GuidePage())),
          ListTile(leading: const Icon(Icons.health_and_safety), title: Text(s.learnSafety), subtitle: Text(s.learnSafetySub),
              onTap: () => go(ArticlePage(article: rehabArticles.firstWhere((a) => a.id == 'rehab_safety')))),
          ListTile(leading: const Icon(Icons.warning_amber), title: Text(s.learnRedFlags), subtitle: Text(s.learnRedFlagsSub), onTap: () => go(const RedFlagsPage())),
          ListTile(leading: const Icon(Icons.info_outline), title: Text(s.learnNotices), subtitle: Text(s.learnNoticesSub), onTap: () => go(const NoticesPage())),
        ],
      ),
    );
  }
}

/// The 60-second recording guide for family + the patient's own
/// guide items - the texts onboarding shows, gathered in Learn.
class GuidePage extends StatelessWidget {
  const GuidePage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    Widget section(String title, List<(String, String)> items) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ...items.map((it) => ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(it.$1, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  subtitle: Text(it.$2),
                )),
          ],
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.learnGuide)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          section(s.howRecordingWorks, [
            (s.guideC1Title, s.guideC1Sub),
            (s.guideC2Title, s.guideC2Sub),
            (s.guideC3Title, s.guideC3Sub),
          ]),
          const Divider(height: 32),
          section(s.howItWorksPatient, [
            (s.guideP1Title, s.guideP1Sub),
            (s.guideP2Title, s.guideP2Sub),
            (s.guideP3Title, s.guideP3Sub),
          ]),
        ],
      ),
    );
  }
}

/// Danger-signals education page: the seek-care warning plus the
/// red-flags tip, in full. Education, not triage (spec item 9).
class RedFlagsPage extends StatelessWidget {
  const RedFlagsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final code = codeForLocale(localeNotifier.value);
    final tip = tips.firstWhere((t) => t.id == 'red_flags');
    return Scaffold(
      appBar: AppBar(title: Text(s.learnRedFlags)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: const Color(0xFFFDECEA),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.warning_amber, color: Color(0xFFE64B35), size: 30),
                const SizedBox(width: 10),
                Expanded(child: Text(s.recordSeekCare, style: const TextStyle(fontSize: 17))),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tip.title.pick(code),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(tip.body.pick(code), style: const TextStyle(fontSize: 16)),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// The onboarding notices, resident in Learn (spec item 12).
class NoticesPage extends StatelessWidget {
  const NoticesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.learnNotices)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [noticesBody(s)],
      ),
    );
  }
}

// ---------- knowledge bites (tips) ----------
class TipsPage extends StatelessWidget {
  const TipsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final code = codeForLocale(localeNotifier.value);
    final daily = tipOfTheDay();
    return Scaffold(
      appBar: AppBar(title: Text(s.learnTips)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: const Color(0xFFF3F6FB),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.dailyTip, style: const TextStyle(color: Colors.grey, fontSize: 13)),
                const SizedBox(height: 4),
                Text(daily.title.pick(code),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(daily.body.pick(code), style: const TextStyle(fontSize: 16)),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          ...tips.map((t) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t.title.pick(code),
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(t.body.pick(code), style: const TextStyle(fontSize: 15)),
                  ]),
                ),
              )),
        ],
      ),
    );
  }
}

// ---------- DHI questionnaire (record-only) ----------
class DhiPage extends StatefulWidget {
  const DhiPage({super.key});
  @override
  State<DhiPage> createState() => _DhiPageState();
}

class _DhiPageState extends State<DhiPage> {
  final List<int?> answers = List.filled(25, null);
  bool saved = false;

  @override
  void initState() {
    super.initState();
    // Results persist on disk (record_store); merge anything this
    // session has not seen into the shared list, newest first.
    loadDhiResults().then((disk) {
      if (disk.isEmpty || !mounted) return;
      final have = dhiResults.map((r) => r.at.millisecondsSinceEpoch).toSet();
      var changed = false;
      for (final d in disk) {
        if (have.add(d.ts)) {
          dhiResults.add((
            at: DateTime.fromMillisecondsSinceEpoch(d.ts),
            total: d.total,
            answers: d.answers,
          ));
          changed = true;
        }
      }
      if (changed) {
        dhiResults.sort((a, b) => b.at.compareTo(a.at));
        setState(() {});
      }
    });
    // Restore an unfinished draft: 25 answers used to live only in
    // this State object, so a killed app lost them all (audit 3-8).
    SharedPreferences.getInstance().then((p) {
      final raw = p.getString('dhi_draft');
      if (raw == null || !mounted) return;
      try {
        final list = jsonDecode(raw) as List;
        if (list.length == 25) {
          setState(() {
            for (var i = 0; i < 25; i++) {
              answers[i] = (list[i] as num?)?.toInt();
            }
          });
        }
      } catch (_) {}
    });
  }

  Future<void> _saveDraft() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('dhi_draft', jsonEncode(answers));
    } catch (_) {}
  }

  Future<void> _clearDraft() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove('dhi_draft');
    } catch (_) {}
  }

  int get answered => answers.where((a) => a != null).length;
  int get total => answers.fold(0, (sum, a) => sum + (a ?? 0));

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final code = codeForLocale(localeNotifier.value);
    final options = [(s.ansYes, 4), (s.ansSometimes, 2), (s.ansNo, 0)];
    return Scaffold(
      appBar: AppBar(title: Text(s.learnDhi)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.dhiIntro, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F6FB),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(s.dhiNote, style: const TextStyle(fontSize: 14)),
          ),
          const SizedBox(height: 8),
          Text('$answered / 25', style: const TextStyle(color: Colors.grey)),
          ...List.generate(25, (i) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${i + 1}. ${dhiItems[i].pick(code)}',
                        style: const TextStyle(fontSize: 16)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: options.map((o) => ChoiceChip(
                            label: Text(o.$1),
                            selected: answers[i] == o.$2,
                            onSelected: (_) {
                              setState(() {
                                answers[i] = o.$2;
                                saved = false;
                              });
                              _saveDraft();
                            },
                          )).toList(),
                    ),
                  ]),
                ),
              )),
          if (answered == 25) ...[
            const SizedBox(height: 8),
            Text('${s.dhiTotal}: $total / 100',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: saved
                  ? null
                  : () async {
                      // Await the write and believe its result
                      // (audit 3-1: the save used to fire-and-
                      // forget, mark saved and toast success
                      // regardless of what reached disk).
                      final rec = (
                        at: DateTime.now(),
                        total: total,
                        answers: answers.map((a) => a!).toList(),
                      );
                      final ok = await saveDhiResult(StoredDhi(
                        ts: rec.at.millisecondsSinceEpoch,
                        total: rec.total,
                        answers: rec.answers,
                      ));
                      if (!context.mounted) return;
                      if (!ok) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(s.saveFailed)));
                        return;
                      }
                      setState(() {
                        dhiResults.insert(0, rec);
                        saved = true;
                      });
                      _clearDraft();
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(s.dhiSaved)));
                    },
              child: Text(s.save, style: const TextStyle(fontSize: 18)),
            ),
          ],
          if (dhiResults.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(s.dhiHistory, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ...dhiResults.map((r) => ListTile(
                  leading: const Icon(Icons.assignment_turned_in),
                  title: Text('${s.dhiTotal}: ${r.total} / 100'),
                  subtitle: Text('${r.at.year}-${r.at.month.toString().padLeft(2, '0')}-${r.at.day.toString().padLeft(2, '0')}'),
                )),
          ],
        ],
      ),
    );
  }
}

// ---------- vestibular rehabilitation, explained (education only) ----------
class RehabPage extends StatelessWidget {
  const RehabPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final code = codeForLocale(localeNotifier.value);
    return Scaffold(
      appBar: AppBar(title: Text(s.learnRehab)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: rehabArticles
            .map((a) => ListTile(
                  leading: const Icon(Icons.menu_book),
                  title: Text(a.title.pick(code), style: const TextStyle(fontSize: 18)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => ArticlePage(article: a))),
                ))
            .toList(),
      ),
    );
  }
}

class ArticlePage extends StatelessWidget {
  final Article article;
  const ArticlePage({super.key, required this.article});
  @override
  Widget build(BuildContext context) {
    final code = codeForLocale(localeNotifier.value);
    return Scaffold(
      appBar: AppBar(title: Text(article.title.pick(code))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: article.paras
            .map((p) => Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(p.pick(code), style: const TextStyle(fontSize: 17, height: 1.5)),
                ))
            .toList(),
      ),
    );
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  PromptMode _promptMode = promptMode;

  /// Share the diagnostic set (build31, item 4): sidecars +
  /// root stores, no videos. Build36 (item F): the set now
  /// travels as ONE zip - the loose multi-file share hit the
  /// chat client's per-message attachment cap (~10) and the
  /// files cut were always the newest records' (the collection
  /// sorts oldest-first). The bundle is reconciled against the
  /// store before packing; when sidecars are missing, the
  /// count is printed in the share text itself, never dropped
  /// silently. On any failure the standard snackbar says so.
  Future<void> _exportDiagnostics(BuildContext context) async {
    final s = S.of(context);
    try {
      final bundle = await buildDiagnosticBundle();
      if (bundle == null) throw StateError('bundle failed');
      final text = bundle.missingCount > 0
          ? '${s.exportDiagnostics}\n${s.exportMissingSidecars(bundle.missingCount)}'
          : s.exportDiagnostics;
      await SharePlus.instance.share(ShareParams(
        text: text,
        files: [XFile(bundle.file.path)],
      ));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.shareSnack)));
      }
    }
  }

  String _promptModeLabel(S s, PromptMode m) => switch (m) {
        PromptMode.english => s.promptModeEn,
        PromptMode.chinese => s.promptModeZh,
        PromptMode.vibration => s.promptModeVibration,
        PromptMode.off => s.promptModeOff,
      };

  void _pickPromptMode(BuildContext context) {
    final s = S.of(context);
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        shrinkWrap: true,
        children: [
          for (final m in PromptMode.values)
            ListTile(
              title: Text(_promptModeLabel(s, m),
                  style: const TextStyle(fontSize: 20)),
              trailing:
                  _promptMode == m ? const Icon(Icons.check) : null,
              onTap: () {
                setState(() => _promptMode = m);
                promptMode = m;
                persistPref('prompt_mode', promptModeCode(m));
                Navigator.pop(context);
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.settingsTitle)),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(s.setLanguage),
            subtitle: Text(s.setLanguageSub),
            onTap: () => _pickLanguage(context),
          ),
          // Build29 (item 6): the prompt-mode picker replaces
          // build26's voice-guidance switch - the old boolean's
          // meaning is inside the choice now (off = the old
          // switch off; any other mode = guidance on, in that
          // form). The stored value migrates at startup
          // (migratePromptMode) and persists as 'prompt_mode'.
          ListTile(
            leading: const Icon(Icons.record_voice_over),
            title: Text(s.setPromptMode),
            subtitle: Text(_promptModeLabel(s, _promptMode)),
            onTap: () => _pickPromptMode(context),
          ),
          // Build31 (item 1): hear the bundled prompt sounds
          // before trusting them - three builds of TTS prompts
          // were silently dead on the user's handset, so the
          // sounds now ship as files and this page plays each
          // one on demand, no recording required.
          ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: Text(s.cuePreviewTitle),
            subtitle: Text(s.cuePreviewSub),
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CuePreviewPage())),
          ),
          // Emergency-contacts and pause-mode rows were removed:
          // both were dead tiles for features that do not exist in
          // this build (audit 2-3). Help in an emergency goes
          // through the SOS page's share-based message instead.
          ListTile(
            leading: const Icon(Icons.storage),
            title: Text(s.setStorage),
            subtitle: Text(s.setStorageSub),
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const StoragePage())),
          ),
          // Build31 (item 4): the standing diagnostic export.
          // Through build30 the one-tap full export was
          // reachable only from the archive plunge alarm's
          // banner - a user whose app misbehaved had no way to
          // send the evidence, and the build30 live-QC report
          // had to be diagnosed from screenshots instead of the
          // gyro sidecar's qc_diag. This entry shares ONLY the
          // sidecars + root stores, no videos - since build36
          // (item F) packed as a single zip (see
          // buildDiagnosticBundle), so the receiving chat's
          // attachment cap can no longer cut the newest
          // records' files off the end of a loose share.
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: Text(s.exportDiagnostics),
            subtitle: Text(s.exportDiagnosticsSub),
            onTap: () => _exportDiagnostics(context),
          ),
          // Build24 (item G): the settings row into the internal
          // iris-jitter measurement page is removed, and the page
          // with it - it was a development instrument (live-stream
          // sigma measurement), never a product feature.
          ListTile(
            leading: const Icon(Icons.replay),
            title: Text(s.redoOnboarding),
            onTap: () async {
              await persistPref('onboarding_done', false);
              onboardingDone = false;
              if (context.mounted) {
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const Onboarding()),
                  (_) => false,
                );
              }
            },
          ),
        ],
      ),
    );
  }

  void _pickLanguage(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        shrinkWrap: true,
        children: _OnboardingState.langOptions.map((o) => ListTile(
          title: Text(o.$2, style: const TextStyle(fontSize: 20)),
          trailing: codeForLocale(localeNotifier.value) == o.$1 ? const Icon(Icons.check) : null,
          onTap: () {
            localeNotifier.value = localeForCode(o.$1);
            persistPref('locale_code', o.$1);
            Navigator.pop(context);
          },
        )).toList(),
      ),
    );
  }
}

/// The cue-preview page (build31, item 1): every bundled
/// prompt sound, one row per cue, tap to play. This is the
/// user's acceptance test for the audio channel - after three
/// builds in which the prompts depended on a device TTS engine
/// that was never there, "can it make the sound at all" is a
/// question the app must answer in settings, not mid-recording.
class CuePreviewPage extends StatelessWidget {
  const CuePreviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.cuePreviewTitle)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(s.cuePreviewSub,
                style: const TextStyle(color: Colors.grey, fontSize: 15)),
          ),
          for (final cue in VoiceCue.values)
            ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title:
                  Text(cueLabel(s, cue), style: const TextStyle(fontSize: 18)),
              subtitle: Text(kEnglishCuePhrases[cue]!),
              onTap: () => sharedCueAudio.play(cue),
            ),
        ],
      ),
    );
  }
}

/// Real on-device storage usage: counts from the record store and
/// the media directory's actual bytes. (The settings row used to be
/// a dead tile, audit 2-3.)
class StoragePage extends StatelessWidget {
  const StoragePage({super.key});

  Future<(int, int, int, int)> _load() async {
    final attacks = await loadAttacks();
    final baselines = await loadBaselines();
    final notes = await loadNotes();
    var bytes = 0;
    try {
      final dir = await mediaProtoDir();
      if (await dir.exists()) {
        await for (final e in dir.list()) {
          if (e is File) bytes += await e.length();
        }
      }
    } catch (_) {}
    return (attacks.length, baselines.length, notes.length, bytes);
  }

  String _size(int b) {
    if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
    if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KB';
    return '$b B';
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.setStorage)),
      body: FutureBuilder<(int, int, int, int)>(
        future: _load(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final (attacks, baselines, notes, bytes) =
              snap.data ?? (0, 0, 0, 0);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(s.setStorageSub, style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.folder_open),
                title: Text(s.archiveTitle),
                trailing: Text('$attacks', style: const TextStyle(fontSize: 18)),
              ),
              ListTile(
                leading: const Icon(Icons.videocam),
                title: Text(s.baselineTitlePlain),
                trailing: Text('$baselines', style: const TextStyle(fontSize: 18)),
              ),
              ListTile(
                leading: const Icon(Icons.note_alt),
                title: Text(s.notebook),
                trailing: Text('$notes', style: const TextStyle(fontSize: 18)),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.storage),
                title: Text(s.storageUsed(_size(bytes)),
                    style: const TextStyle(fontSize: 17)),
              ),
            ],
          );
        },
      ),
    );
  }
}
