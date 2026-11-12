// Dizzy Today? — clickable flow prototype v3 (fake data, localized).
// All UI strings come from ARB tables (lib/l10n) via gen-l10n — no hardcoded copy.
// Flow: onboarding -> three-state check-in -> recording (attack / baseline) ->
// back-fill -> archive -> notebook -> doctor view -> PDF mock -> SOS mock.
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
import 'l10n/app_localizations.dart';
import 'content.dart';
import 'report.dart';
import 'iris_capture.dart';
import 'iris_measure.dart';
import 'iris_recorder.dart';
import 'iris_waveform.dart';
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

/// DHI questionnaire results (record-only; in-memory in the prototype,
/// persisted with the data layer in the full build).
final dhiResults = <({DateTime at, int total, List<int> answers})>[];

Tip tipOfTheDay() {
  final now = DateTime.now();
  final day = now.difference(DateTime(now.year)).inDays;
  return tips[day % tips.length];
}

/// Persisted first-run state: after onboarding completes once, later
/// launches go straight to the home screen with the saved language/role
/// (user request 2026-11-11: no language prompt on every open).
bool onboardingDone = false;
String savedRole = 'patient';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final p = await SharedPreferences.getInstance();
    onboardingDone = p.getBool('onboarding_done') ?? false;
    savedRole = p.getString('role') ?? 'patient';
    final savedLang = p.getString('locale_code');
    if (savedLang != null) localeNotifier.value = localeForCode(savedLang);
  } catch (_) {}
  runApp(const DizzyApp());
}

Future<void> persistPref(String key, Object value) async {
  try {
    final p = await SharedPreferences.getInstance();
    if (value is bool) await p.setBool(key, value);
    if (value is String) await p.setString(key, value);
  } catch (_) {}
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
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
          textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
        ),
        home: onboardingDone ? HomeShell(role: savedRole) : const Onboarding(),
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

const List<Attack> kAttacks = [
  Attack('Oct 28, 09:12', 4, 'gettingUp', 'family', 'suspected'),
  Attack('Oct 19, 21:40', 3, 'headTurn', 'self', 'suspected'),
  Attack('Oct 03, 07:25', 5, 'poorSleep', 'family', 'suspected'),
  Attack('Sep 21, 14:03', 2, 'stress', 'self', 'noneSeen'),
];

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

String recorderLabel(S s, String k) => k == 'family' ? s.recFamily : s.recSelf;
String triLabel(S s, String k) => switch (k) {
      'suspected' => s.triSuspected,
      'insufficientQuality' => s.waveInsufficient,
      _ => s.triNoneSeen,
    };

String durationLabel(S s, String k) => switch (k) {
      'dur1' => s.dur1,
      'dur2' => s.dur2,
      'dur3' => s.dur3,
      'dur4' => s.dur4,
      'justStarted' => s.durJustStarted,
      'hour' => s.durHour,
      'halfDay' => s.durHalfDay,
      'allDay' => s.durAllDay,
      _ => s.trigNone,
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
  String role = 'patient';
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
    final pages = <Widget>[_rolePage(s), _guidePage(s), _noticesPage(s), _setupPage(s)];
    return Scaffold(
      appBar: AppBar(title: Text(s.welcome)),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(value: (step + 1) / pages.length),
            const SizedBox(height: 16),
            Expanded(child: pages[step]),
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
                  await persistPref('role', role);
                  onboardingDone = true;
                  savedRole = role;
                  if (context.mounted) {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(builder: (_) => HomeShell(role: role)),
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

  Widget _rolePage(S s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.whoUsesPhone, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        _roleCard(s, 'patient', Icons.person, s.iAmPatient, s.iAmPatientSub),
        _roleCard(s, 'caregiver', Icons.family_restroom, s.iAmFamily, s.iAmFamilySub),
        const SizedBox(height: 12),
        Text(s.roleSwitchNote),
      ],
    );
  }

  Widget _roleCard(S s, String value, IconData icon, String title, String sub) {
    final selected = role == value;
    return Card(
      color: selected ? const Color(0xFFE8EDF7) : null,
      child: ListTile(
        leading: Icon(icon, size: 36),
        title: Text(title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
        subtitle: Text(sub),
        trailing: selected ? const Icon(Icons.check_circle, color: Color(0xFF3C5488)) : null,
        onTap: () => setState(() => role = value),
        contentPadding: const EdgeInsets.all(16),
      ),
    );
  }

  Widget _guidePage(S s) {
    final items = role == 'patient'
        ? [( '1', s.guideP1Title, s.guideP1Sub), ('2', s.guideP2Title, s.guideP2Sub), ('3', s.guideP3Title, s.guideP3Sub)]
        : [('1', s.guideC1Title, s.guideC1Sub), ('2', s.guideC2Title, s.guideC2Sub), ('3', s.guideC3Title, s.guideC3Sub)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(role == 'patient' ? s.howItWorksPatient : s.howRecordingWorks,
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

  Widget _noticesPage(S s) {
    final lines = [s.notice1, s.notice2, s.notice3, s.notice4];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.pleaseNote, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        Card(
          color: const Color(0xFFFDECEA),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber, color: Color(0xFFE64B35), size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.seekCareTitle,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(s.seekCareBody, style: const TextStyle(fontSize: 16)),
                ]),
              ),
            ]),
          ),
        ),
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

  Widget _setupPage(S s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.oneTimeSetup, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        ListTile(leading: const Icon(Icons.contact_emergency, size: 32),
            title: Text(s.setupContacts, style: const TextStyle(fontSize: 20)),
            subtitle: Text(s.setupContactsSub)),
        ListTile(leading: const Icon(Icons.touch_app, size: 32),
            title: Text(s.setupTrigger, style: const TextStyle(fontSize: 20)),
            subtitle: Text(s.setupTriggerSub)),
        ListTile(leading: const Icon(Icons.alarm, size: 32),
            title: Text(s.setupReminder, style: const TextStyle(fontSize: 20)),
            subtitle: Text(s.setupReminderSub)),
      ],
    );
  }
}

// ---------- home shell ----------
class HomeShell extends StatefulWidget {
  final String role;
  const HomeShell({super.key, required this.role});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;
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

class _HomePageState extends State<HomePage> {
  String? todayState;
  // Persisted check-ins (record_store). Through build11 todayState
  // was memory-only, the streak was hardcoded 12 and the header date
  // was a fixed string.
  Map<String, dynamic> checkins = {};
  bool ciLoaded = false;

  @override
  void initState() {
    super.initState();
    loadCheckins().then((all) {
      if (!mounted) return;
      final today = all[checkinDayKey(DateTime.now())];
      setState(() {
        checkins = all;
        ciLoaded = true;
        if (today is Map && today['state'] is String) {
          todayState = today['state'] as String;
        }
      });
    });
  }

  Future<void> _saveCheckin(Map<String, dynamic> entry) async {
    final now = DateTime.now();
    final full = {...entry, 'ts': now.millisecondsSinceEpoch};
    setState(() {
      checkins[checkinDayKey(now)] = full;
      todayState = full['state'] as String?;
    });
    await saveCheckin(now, full);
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
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_todayLabel(context), style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 6),
            Text(s.dizzyTodayQ, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(ciLoaded ? s.streak(checkinStreak(checkins, DateTime.now())) : ''),
            const SizedBox(height: 24),
            if (todayState == null) ...[
              _bigStateButton(s.notDizzy, const Color(0xFF4DBBD5), () => _saveCheckin({'state': 'none'})),
              _bigStateButton(s.aBitDizzy, const Color(0xFFE8A13A), () => _mildLog(context)),
              _bigStateButton(s.attack, const Color(0xFFE64B35), () => _startRecording(context)),
            ] else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        todayState == 'none'
                            ? s.checkedInNotDizzy
                            : todayState == 'mild'
                                ? s.savedMild
                                : s.savedArchive,
                        style: const TextStyle(fontSize: 20),
                      ),
                    ),
                  ),
                  if (todayState == 'none') ...[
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
                  ],
                  if (todayState == 'none' || todayState == 'mild') ...[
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
                ],
              ),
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
      builder: (_) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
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
                  _saveCheckin({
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
                  _saveCheckin({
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
    );
  }

  void _startRecording(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const RecordPage()))
        .then((saved) {
      if (saved == true) _saveCheckin({'state': 'attack'});
    });
  }
}

// ---------- recording (real camera + gyroscope sidecar) ----------
class GyroSample {
  final int tMs;
  final double x, y, z;
  const GyroSample(this.tMs, this.x, this.y, this.z);
  Map<String, dynamic> toJson() => {'t': tMs, 'x': x, 'y': y, 'z': z};
}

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
  DateTime? recStart;

  // --- L0 quality control state (roadmap step 5) ---
  bool dark = false;      // mean luminance too low
  bool blurry = false;    // Laplacian variance too low
  bool shaky = false;     // gyroscope RMS above steadiness threshold
  bool faceSeen = true;   // ML Kit face present in latest checked frame
  bool qcActive = false;  // frame analysis running (mobile only)
  int nFrames = 0, nDark = 0, nBlur = 0, nNoFace = 0;
  DateTime lastFrameCheck = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime lastHaptic = DateTime.fromMillisecondsSinceEpoch(0);
  FaceDetector? faceDetector;
  bool faceCheckBusy = false;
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

  // --- Iris capture (roadmap step 7 wiring): frames collected during
  // recording, analysed on stop, saved as a .wave.json sidecar. ---
  IrisRecorder? irisRec;
  CaptureAnalysis? waveAnalysis;
  StoredAttack? lastDraft; // real record built at stop, indexed via record_store

  // --- Low-light fill (build11): the screen is the front camera's
  // only light source - no front LED flash exists on phones. When the
  // QC sampler calls the scene dark, the record page raises the
  // system brightness to max and turns its whole surround bright;
  // both are restored when the scene brightens or the page closes.
  bool _fillOn = false;

  Future<void> _applyFillLight(bool on) async {
    if (on == _fillOn) return;
    _fillOn = on;
    if (kIsWeb) return;
    try {
      if (on) {
        await ScreenBrightness.instance
            .setApplicationScreenBrightness(1.0);
      } else {
        await ScreenBrightness.instance
            .resetApplicationScreenBrightness();
      }
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _initCam();
  }

  Future<void> _initCam() async {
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
      // Focus/exposure are NOT locked here any more: locking at page
      // init metered the unlit scene in the dark (build9). The lock
      // now happens at capture start, after the fill light is on and
      // auto-exposure has adapted to the lit face (see _startCapture).
      if (!kIsWeb) {
        faceDetector = FaceDetector(
            options: FaceDetectorOptions(performanceMode: FaceDetectorMode.fast));
        try {
          await cam!.startImageStream(_onStreamFrame);
          qcActive = true;
        } catch (_) {}
        irisRec = IrisRecorder();
        irisRec!.init();
      }
    } catch (_) {
      // No camera / permission denied: the mock preview stays.
    }
  }

  // Stream entry point: the iris recorder receives every frame while
  // recording (it self-throttles while the pipeline is busy); the QC
  // sampler below throttles itself to ~2 Hz.
  void _onStreamFrame(CameraImage img) {
    if (recording) {
      irisRec?.onFrame(img, cam?.description.sensorOrientation ?? 270);
    }
    _onFrame(img);
  }

  // Sampled frame analysis at ~2 Hz: luminance + blur from the Y plane (Android YUV).
  void _onFrame(CameraImage img) {
    final now = DateTime.now();
    if (now.difference(lastFrameCheck).inMilliseconds < 500) return;
    lastFrameCheck = now;
    try {
      if (img.format.group != ImageFormatGroup.yuv420) return;
      final y = img.planes[0];
      final w = img.width, h = img.height, stride = y.bytesPerRow;
      final bytes = y.bytes;
      // mean luminance on a strided grid
      double sum = 0;
      int cnt = 0;
      for (int r = 0; r < h; r += 8) {
        for (int c = 0; c < w; c += 8) {
          sum += bytes[r * stride + c];
          cnt++;
        }
      }
      final mean = sum / cnt;
      // Laplacian variance on the same grid (sharpness proxy; threshold provisional)
      double lsum = 0, lsum2 = 0;
      int lcnt = 0;
      for (int r = 8; r < h - 8; r += 8) {
        for (int c = 8; c < w - 8; c += 8) {
          final lap = 4 * bytes[r * stride + c] -
              bytes[(r - 8) * stride + c] -
              bytes[(r + 8) * stride + c] -
              bytes[r * stride + c - 8] -
              bytes[r * stride + c + 8];
          lsum += lap;
          lsum2 += lap * lap;
          lcnt++;
        }
      }
      final lmean = lsum / lcnt;
      final lvar = lsum2 / lcnt - lmean * lmean;
      final isDark = mean < 40;
      final isBlur = lvar < 60;
      nFrames++;
      if (isDark) nDark++;
      if (isBlur) nBlur++;
      if (mounted && (isDark != dark || isBlur != blurry)) {
        setState(() {
          dark = isDark;
          blurry = isBlur;
        });
      }
      _applyFillLight(isDark);
      _checkFace(img);
    } catch (_) {}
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

  Future<void> _checkFace(CameraImage img) async {
    if (faceDetector == null || faceCheckBusy) return;
    faceCheckBusy = true;
    try {
      final nv21 = _yuvToNv21(img);
      final input = InputImage.fromBytes(
        bytes: nv21,
        metadata: InputImageMetadata(
          size: Size(img.width.toDouble(), img.height.toDouble()),
          rotation: faceRotation,
          format: InputImageFormat.nv21,
          bytesPerRow: img.width,
        ),
      );
      final faces = await faceDetector!.processImage(input);
      final seen = faces.isNotEmpty;
      if (seen) {
        faceEverSeen = true;
        emptyFaceStreak = 0;
      } else {
        nNoFace++;
        emptyFaceStreak++;
        // Self-calibration: if no face has EVER been seen and this rotation
        // keeps coming back empty, the compensation is wrong for this
        // device - try the next candidate instead of nagging the user.
        if (!faceEverSeen && emptyFaceStreak >= 4) {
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
      }
      if (mounted && seen != faceSeen) setState(() => faceSeen = seen);
    } catch (_) {
      // Face QC is best-effort; failures leave the last known state.
    } finally {
      faceCheckBusy = false;
    }
  }

  // Standard YUV420 -> NV21 conversion (Android camera frames).
  Uint8List _yuvToNv21(CameraImage img) {
    final w = img.width, h = img.height;
    final yPlane = img.planes[0];
    final uPlane = img.planes[1];
    final vPlane = img.planes[2];
    final out = Uint8List(w * h * 3 ~/ 2);
    int idx = 0;
    for (int r = 0; r < h; r++) {
      for (int c = 0; c < w; c++) {
        out[idx++] = yPlane.bytes[r * yPlane.bytesPerRow + c];
      }
    }
    final uvH = h ~/ 2, uvW = w ~/ 2;
    for (int r = 0; r < uvH; r++) {
      for (int c = 0; c < uvW; c++) {
        final v = vPlane.bytes[r * vPlane.bytesPerRow + c * (vPlane.bytesPerPixel ?? 1)];
        final u = uPlane.bytes[r * uPlane.bytesPerRow + c * (uPlane.bytesPerPixel ?? 1)];
        out[idx++] = v;
        out[idx++] = u;
      }
    }
    return out;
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
    final fDark = nDark / nFrames, fBlur = nBlur / nFrames, fFace = nNoFace / math.max(1, nFrames ~/ 2);
    if (fDark > 0.5 || fBlur > 0.5 || fFace > 0.5) return 'poor';
    if (fDark > 0.2 || fBlur > 0.2 || fFace > 0.2) return 'marginal';
    return 'good';
  }

  String _qcVerdict(S s) => switch (_qcCode()) {
        'poor' => s.qcPoor,
        'good' => s.qcGood,
        _ => s.qcMarginal,
      };

  @override
  void dispose() {
    timer?.cancel();
    gyroSub?.cancel();
    if (_fillOn) {
      _fillOn = false;
      try {
        ScreenBrightness.instance
            .resetApplicationScreenBrightness()
            .catchError((_) {});
      } catch (_) {}
    }
    try {
      cam?.stopImageStream();
    } catch (_) {}
    faceDetector?.close();
    irisRec?.dispose();
    cam?.dispose();
    super.dispose();
  }

  Future<void> _startCapture() async {
    gyro.clear();
    nFrames = 0; nDark = 0; nBlur = 0; nNoFace = 0;
    waveAnalysis = null;
    lastDraft = null;
    // Wait for the iris pipeline spawn to settle before collecting:
    // starting earlier silently collected zero frames in build9
    // (spawn is async; a fast record tap beat it).
    try {
      await irisRec?.ready.timeout(const Duration(seconds: 4));
    } catch (_) {}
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
    // Lock focus/exposure only now: if the fill light is on, give
    // auto-exposure a beat to adapt to the lit face first.
    if (camReady && cam != null) {
      try {
        await Future.delayed(Duration(milliseconds: dark ? 700 : 200));
        await cam!.setExposureMode(ExposureMode.locked);
        await cam!.setFocusMode(FocusMode.locked);
      } catch (_) {}
    }
    if (camReady && cam != null) {
      try {
        await cam!.startVideoRecording();
      } catch (_) {}
    }
  }

  Future<String> _stopCapture() async {
    await gyroSub?.cancel();
    final irisFrames = irisRec?.end() ?? const <FrameLandmarks>[];
    // Always analyse, even with very few frames: analyzeCapture
    // reports insufficientData and the saved page shows the waveform
    // card saying so. Build9 silently dropped the whole card below
    // 10 frames, which read as "the waveform is gone".
    waveAnalysis = analyzeCapture(irisFrames);
    final sidecar = waveSidecar(irisFrames, waveAnalysis!,
        mode: widget.mode, recorderStats: irisRec?.stats);
    final s = S.of(context);
    String videoNote = '';
    final stamp = DateTime.now().millisecondsSinceEpoch;
    if (camReady && cam != null && cam!.value.isRecordingVideo) {
      try {
        final file = await cam!.stopVideoRecording();
        if (!kIsWeb) {
          final dir = await getApplicationDocumentsDirectory();
          final mediaDir = Directory('${dir.path}/media/proto');
          await mediaDir.create(recursive: true);
          savedVideoPath = '${mediaDir.path}/$stamp.mp4';
          await File(file.path).copy(savedVideoPath!);
          await File('${mediaDir.path}/$stamp.gyro.json').writeAsString(jsonEncode(
              {'mode': widget.mode, 'samples': gyro.map((g) => g.toJson()).toList()}));
          // The sidecar lands even for an empty capture, so a failed
          // iris capture leaves a trace instead of vanishing.
          await File('${mediaDir.path}/$stamp.wave.json')
              .writeAsString(jsonEncode(sidecar));
        }
        videoNote = 'video';
      } catch (_) {}
      // Release the exposure/focus lock so the next visit to this
      // page meters the scene afresh.
      try {
        await cam!.setExposureMode(ExposureMode.auto);
        await cam!.setFocusMode(FocusMode.auto);
      } catch (_) {}
    }
    lastDraft = StoredAttack(
      stamp: stamp,
      startedAt: recStart ?? DateTime.now(),
      recordedSeconds: seconds,
      mode: widget.mode,
      // Role values are 'patient' / 'caregiver' (onboarding). This
      // used to compare against 'family', which no build ever wrote -
      // a caregiver's recordings were silently labelled "self".
      recorderKey: savedRole == 'caregiver' ? 'family' : 'self',
      qcCode: _qcCode(),
      videoPath: savedVideoPath,
      waveSummary: {
        'gate': sidecar['gate'],
        'tri_display': sidecar['tri_display'],
        'beats_h': sidecar['beats_h'],
        'beats_v': sidecar['beats_v'],
        'fps': sidecar['fps'],
        'sigma_u_h': sidecar['sigma_u_h'],
        'frames': sidecar['frames'],
      },
    );
    if (widget.mode == 'baseline') {
      // No backfill step for baselines: index the meta right here.
      await saveMeta(lastDraft!);
    }
    final base = videoNote == 'video' ? s.recSummary(seconds, gyro.length) : s.cameraOff;
    return qcActive ? '$base · ${s.qcVerdict(_qcVerdict(s))}' : base;
  }

  void _toggle() {
    if (!recording) {
      setState(() {
        recording = true;
        seconds = 0;
      });
      _startCapture();
      timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => seconds++));
    } else {
      timer?.cancel();
      _stopCapture().then((sum) {
        if (!mounted) return;
        if (widget.mode == 'baseline') {
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => BaselineDonePage(summary: sum)))
              .then((_) => Navigator.of(context).pop(true));
        } else {
          Navigator.of(context)
              .push(MaterialPageRoute(
                  builder: (_) => BackfillPage(
                      summary: sum,
                      videoPath: savedVideoPath,
                      wave: waveAnalysis,
                      draft: lastDraft ??
                          StoredAttack(
                              stamp: DateTime.now().millisecondsSinceEpoch,
                              startedAt: DateTime.now(),
                              recordedSeconds: seconds,
                              mode: widget.mode,
                              recorderKey: 'self'))))
              .then((saved) => Navigator.of(context).pop(saved));
        }
      });
    }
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
    final mmss = '00:${seconds.toString().padLeft(2, '0')}';
    return Scaffold(
      appBar: AppBar(title: Text(widget.mode == 'baseline' ? s.baselineRecording : s.recordingCaregiver)),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.mode != 'baseline') ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDECEA),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(children: [
                  const Icon(Icons.warning_amber, color: Color(0xFFE64B35)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.recordSeekCare, style: const TextStyle(fontSize: 14))),
                ]),
              ),
              const SizedBox(height: 10),
            ],
            Expanded(
              // Low-light fill surround: in the dark the whole frame
              // around the preview turns bright warm white - a far
              // larger emissive area than build9's 10 px rim - while
              // _applyFillLight raises the system brightness.
              child: Container(
                padding: dark ? const EdgeInsets.all(16) : EdgeInsets.zero,
                decoration: BoxDecoration(
                  color: dark ? const Color(0xFFFFFDE7) : const Color(0xFF222831),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF222831),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: camReady && cam != null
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
                _qcChip(s, s.qcEyes, s.qcNoFace, qcActive && !faceSeen),
                _qcChip(s, s.qcLight, s.qcDark, qcActive && dark),
                _qcChip(s, s.qcSteady, s.qcShaky, shaky),
                if (qcActive && blurry) _qcChip(s, '', s.qcBlurry, true),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              recording
                  ? s.recordingEllipsis(mmss)
                  : widget.mode == 'baseline'
                      ? s.baselineIntro
                      : s.guidanceNote,
              textAlign: TextAlign.center,
            ),
            if (dark)
              Text(s.lowLightOn, textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFE8A13A), fontSize: 14)),
            if (!camReady)
              Text(s.cameraOff, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 13)),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: recording ? Colors.grey : const Color(0xFFE64B35),
                  padding: const EdgeInsets.symmetric(vertical: 20)),
              onPressed: _toggle,
              child: Text(recording ? s.stop : s.start,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            ),
            TextButton(onPressed: recording ? _toggle : null, child: Text(s.reRecord)),
          ],
        ),
      ),
    );
  }
}

class BaselineDonePage extends StatelessWidget {
  final String? summary;
  const BaselineDonePage({super.key, this.summary});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.baselineSaved)),
      body: Padding(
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
            if (summary != null) ...[
              const SizedBox(height: 10),
              Text(summary!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 14)),
            ],
            const Spacer(),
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
    );
  }
}

class BackfillPage extends StatefulWidget {
  final String? summary;
  final String? videoPath;
  final CaptureAnalysis? wave;
  final StoredAttack draft;
  const BackfillPage(
      {super.key, this.summary, this.videoPath, this.wave, required this.draft});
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
            Text(severity == 0 ? s.trigNone : '$severity/5',
                style: const TextStyle(fontSize: 16, color: Colors.black54)),
          ]),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () async {
              final record = widget.draft.copyWith(
                durationKey: durationKey,
                triggerKey: triggerKey,
                symptomKeys: symptomKeys.toList(),
                severity: severity,
              );
              await saveMeta(record);
              if (!context.mounted) return;
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SavedPage(
                      summary: widget.summary,
                      videoPath: widget.videoPath,
                      wave: widget.wave,
                      record: record)));
              if (context.mounted) Navigator.of(context).pop(true);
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

Widget attackCard(BuildContext context, S s, Attack a, {bool newest = false}) {
  final day = a.dateLabel.split(',').first; // e.g. "Oct 28"
  final time = a.dateLabel.contains(',') ? a.dateLabel.split(',').last.trim() : '';
  return Card(
    elevation: 1,
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => AttackDetail(attack: a))),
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
                  Row(children: [
                    if (a.severity > 0) ...[
                      severityDots(a.severity),
                      const SizedBox(width: 8),
                      // Expanded + ellipsis: this row overflowed by
                      // 41 px on the user's phone when the newest
                      // badge shared it (screenshot 2026-11-12).
                      Expanded(
                        child: Text('${s.severityLabel} ${a.severity}/5',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, color: Colors.black54)),
                      ),
                    ] else if (newest)
                      const Spacer(),
                    if (newest) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: const Color(0xFFE64B35), borderRadius: BorderRadius.circular(20)),
                        child: Text(s.mostRecent, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 6),
                  Text('${s.triggerLabel}: ${triggerLabel(s, a.triggerKey)} · ${s.recorderLabel}: ${recorderLabel(s, a.recorderKey)}',
                      style: const TextStyle(fontSize: 14)),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: a.triKey == 'suspected' ? const Color(0xFFFDECEA) : const Color(0xFFEEF1F7),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(triLabel(s, a.triKey),
                        style: TextStyle(fontSize: 13, color: a.triKey == 'suspected' ? const Color(0xFFB3261E) : Colors.black54)),
                  ),
                ],
              ),
            ),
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

class SavedPage extends StatelessWidget {
  final String? summary;
  final String? videoPath;
  final CaptureAnalysis? wave;
  final StoredAttack record;
  const SavedPage(
      {super.key, this.summary, this.videoPath, this.wave, required this.record});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    // The record just made - through build9 this page rendered
    // kAttacks.first (a demo entry) as if it were that record.
    final a = attackFromStored(record);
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
          if (summary != null) ...[
            const SizedBox(height: 8),
            Text(summary!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 14)),
          ],
          const SizedBox(height: 20),
          attackCard(context, s, a, newest: true),
          if (wave != null) ...[
            const SizedBox(height: 16),
            WaveCard(wave: wave!),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => shareAttackRecord(context, s, a, videoPath: videoPath),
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
  const WaveCard({super.key, required this.wave});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final tri = wave.displayTri;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const Icon(Icons.show_chart, color: Color(0xFF3C5488)),
              const SizedBox(width: 8),
              Text(s.waveTitle,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 10),
            SizedBox(
              height: 110,
              child: CustomPaint(
                painter: _WavePainter(wave.seriesH),
                size: Size.infinite,
              ),
            ),
            const SizedBox(height: 10),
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
            if (!wave.triAllowed && wave.gateReason != 'insufficientData') ...[
              const SizedBox(height: 4),
              Text(s.waveGated, style: const TextStyle(fontSize: 13, color: Colors.grey)),
            ],
            const SizedBox(height: 6),
            Text(
              '${s.waveBeats}: ${wave.beatCount} · ${s.irisTestFps}: ${wave.fps.toStringAsFixed(1)} · ${s.irisTestSigma}: ${wave.sigmaU.toStringAsFixed(4)} u · ${s.waveFrames}: ${wave.frameCount} · ${s.waveValid}: ${(wave.validFractionH * 100).round()}%',
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  final List<double> series;
  _WavePainter(this.series);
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
    double lo = pts.first, hi = pts.first;
    for (final v in pts) {
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    if (hi - lo < 0.02) {
      hi += 0.01;
      lo -= 0.01;
    }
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
  bool shouldRepaint(_WavePainter old) => old.series != series;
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

class _ArchivePageState extends State<ArchivePage> {
  // Real records from the meta index (record_store). The demo list is
  // shown ONLY when no real recording exists yet, under a demo banner
  // - through build9 the demo list was all this page ever showed.
  late final Future<(List<StoredAttack>, Map<String, dynamic>)> _future =
      () async {
    final r = await loadAttacks();
    final c = await loadCheckins();
    return (r, c);
  }();

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.archiveTitle)),
      body: FutureBuilder<(List<StoredAttack>, Map<String, dynamic>)>(
        future: _future,
        builder: (context, snap) {
          final records = snap.data?.$1 ?? const <StoredAttack>[];
          final checkins = snap.data?.$2 ?? const <String, dynamic>{};
          final demo = records.isEmpty;
          // Monthly card: computed from the real records + check-ins
          // whenever either exists (the static text has invented
          // counts and is kept only for the empty demo state).
          final now = DateTime.now();
          bool inMonth(DateTime t) => t.year == now.year && t.month == now.month;
          final monthRecords = records.where((r) => inMonth(r.startedAt)).toList();
          final (ciCount, dizzyDays) = checkinMonthStats(checkins, now);
          String topTriggers() {
            final src = monthRecords.isNotEmpty ? monthRecords : records;
            final freq = <String, int>{};
            for (final r in src) {
              if (r.triggerKey.isNotEmpty) {
                freq[r.triggerKey] = (freq[r.triggerKey] ?? 0) + 1;
              }
            }
            if (freq.isEmpty) return triggerLabel(s, 'none');
            final keys = freq.keys.toList()
              ..sort((a, b) => freq[b]!.compareTo(freq[a]!));
            return keys.take(2).map((k) => triggerLabel(s, k)).join(', ');
          }
          final summaryText = (records.isEmpty && checkins.isEmpty)
              ? s.monthSummary
              : s.monthSummaryReal(
                  monthRecords.length, dizzyDays, ciCount, topTriggers());
          final attacks = demo
              ? kAttacks
              : [for (final r in records) attackFromStored(r)];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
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
              Card(
                color: const Color(0xFFE8F5E9),
                child: ListTile(
                  leading: const Icon(Icons.videocam, size: 34),
                  title: Text(s.baselineCardTitle, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  subtitle: Text(s.baselineCardSub),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const BaselineDetailPage())),
                ),
              ),
              Card(
                color: const Color(0xFFFFF8E1),
                child: ListTile(
                  leading: const Icon(Icons.note_alt, size: 34),
                  title: Text(s.noteCardTitle, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  subtitle: Text(s.noteCardSub),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const NoteEditorPage())),
                ),
              ),
              if (demo)
                Padding(
                  padding: const EdgeInsets.only(top: 12, left: 4),
                  child: Text('· ${s.demoDataNote}',
                      style: const TextStyle(fontSize: 13, color: Colors.grey)),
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
                          newest: attacks.isNotEmpty && a == attacks.first),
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

class BaselineDetailPage extends StatelessWidget {
  const BaselineDetailPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.baselineDetailTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            height: 190,
            decoration: BoxDecoration(color: const Color(0xFF222831), borderRadius: BorderRadius.circular(12)),
            child: const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 64)),
          ),
          const SizedBox(height: 16),
          Text(s.wfWellDay, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Container(
            height: 120,
            decoration: BoxDecoration(border: Border.all(color: Colors.grey), borderRadius: BorderRadius.circular(8)),
            child: Center(child: Text(s.flatTrace, style: const TextStyle(color: Colors.grey))),
          ),
          const SizedBox(height: 12),
          Text(s.baselineDetailBody),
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
  late final Future<CaptureAnalysis?> _waveFuture = _loadWave();

  // Real records: re-derive the waveform analysis from the stored
  // .wave.json frame series (every number reproducible from disk).
  Future<CaptureAnalysis?> _loadWave() async {
    final st = widget.attack.stored;
    if (st == null) return null;
    try {
      final dir = await mediaProtoDir();
      final f = File('${dir.path}/${st.stamp}.wave.json');
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final frames = [
        for (final e in (j['series'] as List))
          frameFromJson(e as Map<String, dynamic>)
      ];
      return analyzeCapture(frames);
    } catch (_) {
      return null;
    }
  }
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final attack = widget.attack;
    return Scaffold(
      appBar: AppBar(title: Text(attack.dateLabel)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            height: 190,
            decoration: BoxDecoration(color: const Color(0xFF222831), borderRadius: BorderRadius.circular(12)),
            child: const Center(
                child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 64)),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, children: [
            Chip(
              avatar: const Icon(Icons.verified, size: 18, color: Color(0xFF2E7D32)),
              label: Text(triLabel(s, attack.triKey)),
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
          const SizedBox(height: 14),
          if (attack.stored != null) ...[
            FutureBuilder<CaptureAnalysis?>(
              future: _waveFuture,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const SizedBox(height: 24);
                }
                final w = snap.data;
                if (w == null) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(s.waveInsufficient,
                          style: const TextStyle(fontSize: 15, color: Colors.grey)),
                    ),
                  );
                }
                return WaveCard(wave: w);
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
                    Text(s.wfLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const Spacer(),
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
                  Container(
                    height: 56,
                    decoration: BoxDecoration(border: Border.all(color: Colors.grey), borderRadius: BorderRadius.circular(8)),
                    child: CustomPaint(painter: HeadTracePainter(), child: const SizedBox.expand()),
                  ),
                  const SizedBox(height: 8),
                  Text(s.headMotionBody),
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

class HeadTracePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF7E6148)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path();
    final mid = size.height / 2;
    path.moveTo(0, mid);
    // mostly flat (head still), one smooth bump (the head turn at ~40% of the clip)
    for (double x = 0; x <= size.width; x += 4) {
      final t = x / size.width;
      final bump = 14 * math.exp(-math.pow((t - 0.4) / 0.05, 2));
      path.lineTo(x, mid - bump);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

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
          final demo = records.isEmpty;
          final attacks = demo
              ? kAttacks
              : [for (final r in records) attackFromStored(r)];
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (demo) ...[
                Text(s.doctorPeriod, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(s.doctorSummary, style: const TextStyle(fontSize: 20)),
              ] else
                // Real records: the header states only what the list
                // below actually contains (the demo header claims a
                // 3-month window and an adherence rate we do not have).
                Text(s.doctorSummaryReal(attacks.length),
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
              if (demo) ...[
                const SizedBox(height: 8),
                Text('· ${s.demoDataNote}',
                    style: const TextStyle(fontSize: 13, color: Colors.grey)),
              ],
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
                    trailing: const Icon(Icons.play_circle_outline, size: 34),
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
        wave = analyzeCapture(frames);
        waveAttack = atk;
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
    String waveLine(StoredAttack a) {
      final w = a.waveSummary;
      if (w == null) return '';
      final tri = switch (w['tri_display']) {
        'suspectedNystagmus' => s.triSuspected,
        'notSeen' => s.triNoneSeen,
        _ => s.waveInsufficient,
      };
      return '$tri · ${s.waveBeats}: ${w['beats_h']} · '
          '${s.irisTestFps}: ${(w['fps'] as num?)?.toStringAsFixed(1) ?? '-'} · '
          '${s.irisTestSigma}: ${(w['sigma_u_h'] as num?)?.toStringAsFixed(4) ?? '-'} u';
    }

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
      final bytes = await buildReportPdf(d, _strings(s, d, locale),
          fontBytes: fontBytes!, locale: locale, wavePng: png, waveCaption: caption);
      await Printing.sharePdf(bytes: bytes, filename: 'dizzy-today-report.pdf');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(S.of(context).repEmpty)));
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
                          await saveAllNotes(updated);
                          if (!mounted) return;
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
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (left > 0) setState(() => left--);
    });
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
      backgroundColor: const Color(0xFFFFF3E0),
      appBar: AppBar(title: Text(s.sosTitle)),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.sosSitDown, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(s.sosBody),
            const SizedBox(height: 24),
            Center(child: Text('$mm:$ss', style: const TextStyle(fontSize: 72, fontWeight: FontWeight.bold))),
            const Spacer(),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  padding: const EdgeInsets.symmetric(vertical: 20)),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(s.iAmOk, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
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
              // discarded its text on save).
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
  const NoteEditorPage({super.key});
  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  final _title = TextEditingController();
  final _body = TextEditingController();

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
      appBar: AppBar(title: Text(s.noteTitle)),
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
                if (title.isNotEmpty || body.isNotEmpty) {
                  await appendNote(StoredNote(
                    ts: DateTime.now().millisecondsSinceEpoch,
                    title: title,
                    body: body,
                  ));
                }
                if (!context.mounted) return;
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
          ListTile(leading: const Icon(Icons.videocam), title: Text(s.learnGuide), subtitle: Text(s.learnGuideSub)),
          ListTile(leading: const Icon(Icons.health_and_safety), title: Text(s.learnSafety), subtitle: Text(s.learnSafetySub)),
          ListTile(leading: const Icon(Icons.warning_amber), title: Text(s.learnRedFlags), subtitle: Text(s.learnRedFlagsSub)),
          ListTile(leading: const Icon(Icons.info_outline), title: Text(s.learnNotices), subtitle: Text(s.learnNoticesSub)),
        ],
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
                            onSelected: (_) => setState(() {
                              answers[i] = o.$2;
                              saved = false;
                            }),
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
                  : () {
                      setState(() {
                        final rec = (
                          at: DateTime.now(),
                          total: total,
                          answers: answers.map((a) => a!).toList(),
                        );
                        dhiResults.insert(0, rec);
                        saveDhiResult(StoredDhi(
                          ts: rec.at.millisecondsSinceEpoch,
                          total: rec.total,
                          answers: rec.answers,
                        ));
                        saved = true;
                      });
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
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.settingsTitle)),
      body: ListView(
        children: [
          // Through build11 this row had NO onTap at all - the
          // subtitle promised "tap to switch" and nothing happened
          // (user report 2026-11-12).
          ListTile(
            leading: const Icon(Icons.swap_horiz),
            title: Text(s.setRole),
            subtitle: Text(savedRole == 'caregiver' ? s.iAmFamily : s.iAmPatient),
            onTap: () => _pickRole(context),
          ),
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(s.setLanguage),
            subtitle: Text(s.setLanguageSub),
            onTap: () => _pickLanguage(context),
          ),
          ListTile(leading: const Icon(Icons.contact_emergency), title: Text(s.setContacts), subtitle: Text(s.setContactsSub)),
          ListTile(leading: const Icon(Icons.pause_circle), title: Text(s.setPause), subtitle: Text(s.setPauseSub)),
          ListTile(leading: const Icon(Icons.storage), title: Text(s.setStorage), subtitle: Text(s.setStorageSub)),
          ListTile(
            leading: const Icon(Icons.science),
            title: Text(s.irisTestTitle),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const IrisMeasurePage())),
          ),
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

  void _pickRole(BuildContext context) {
    final s = S.of(context);
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        shrinkWrap: true,
        children: [
          for (final (code, label, sub) in [
            ('patient', s.iAmPatient, s.iAmPatientSub),
            ('caregiver', s.iAmFamily, s.iAmFamilySub),
          ])
            ListTile(
              title: Text(label, style: const TextStyle(fontSize: 20)),
              subtitle: Text(sub),
              trailing: savedRole == code ? const Icon(Icons.check) : null,
              onTap: () {
                setState(() => savedRole = code);
                persistPref('role', code);
                Navigator.pop(context);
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
