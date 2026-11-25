import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_it.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_ko.dart';
import 'app_localizations_pt.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of S
/// returned by `S.of(context)`.
///
/// Applications need to include `S.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: S.localizationsDelegates,
///   supportedLocales: S.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the S.supportedLocales
/// property.
abstract class S {
  S(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static S of(BuildContext context) {
    return Localizations.of<S>(context, S)!;
  }

  static const LocalizationsDelegate<S> delegate = _SDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('it'),
    Locale('ja'),
    Locale('ko'),
    Locale('pt'),
    Locale('ru'),
    Locale('zh'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ];

  /// No description provided for @aBitDizzy.
  ///
  /// In en, this message translates to:
  /// **'A bit dizzy'**
  String get aBitDizzy;

  /// No description provided for @alsoRecordEyes.
  ///
  /// In en, this message translates to:
  /// **'Also record my eyes now (30 s)'**
  String get alsoRecordEyes;

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Dizzy Today?'**
  String get appTitle;

  /// No description provided for @archiveTitle.
  ///
  /// In en, this message translates to:
  /// **'Attack archive'**
  String get archiveTitle;

  /// No description provided for @attack.
  ///
  /// In en, this message translates to:
  /// **'Attack!'**
  String get attack;

  /// No description provided for @backfillTitle.
  ///
  /// In en, this message translates to:
  /// **'Complete this record (≤60 s)'**
  String get backfillTitle;

  /// No description provided for @baselineCardSub.
  ///
  /// In en, this message translates to:
  /// **'Comparison reference · Recorded by: self · Quality: good'**
  String get baselineCardSub;

  /// No description provided for @baselineDetailBody.
  ///
  /// In en, this message translates to:
  /// **'State at recording: not dizzy · Recorded by: self · Quality: good\nThis recording is the personal reference that attack waveforms are compared against.'**
  String get baselineDetailBody;

  /// No description provided for @baselineDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'Baseline'**
  String get baselineDetailTitle;

  /// No description provided for @baselineHint.
  ///
  /// In en, this message translates to:
  /// **'A well-day recording is the comparison reference for attack videos. Suggested about once a month.'**
  String get baselineHint;

  /// No description provided for @baselineIntro.
  ///
  /// In en, this message translates to:
  /// **'A short recording of your eyes on a normal day. It becomes the comparison reference for attack videos.'**
  String get baselineIntro;

  /// No description provided for @baselineRecording.
  ///
  /// In en, this message translates to:
  /// **'Baseline recording'**
  String get baselineRecording;

  /// No description provided for @baselineSaved.
  ///
  /// In en, this message translates to:
  /// **'Baseline saved'**
  String get baselineSaved;

  /// No description provided for @baselineSavedBody.
  ///
  /// In en, this message translates to:
  /// **'When an attack video exists, its waveform can be shown next to this baseline in the archive and in the doctor view.'**
  String get baselineSavedBody;

  /// No description provided for @baselineSavedTitle.
  ///
  /// In en, this message translates to:
  /// **'This is now your comparison baseline.'**
  String get baselineSavedTitle;

  /// No description provided for @baselineTraceNote.
  ///
  /// In en, this message translates to:
  /// **'The baseline waveform isn\'t drawn here — open the baseline from the archive to see it.'**
  String get baselineTraceNote;

  /// No description provided for @cameraMock.
  ///
  /// In en, this message translates to:
  /// **'(no camera preview)\nKeep both eyes in the frame'**
  String get cameraMock;

  /// No description provided for @checkedInNotDizzy.
  ///
  /// In en, this message translates to:
  /// **'Checked in: not dizzy today.'**
  String get checkedInNotDizzy;

  /// No description provided for @chooseLanguage.
  ///
  /// In en, this message translates to:
  /// **'Choose your language'**
  String get chooseLanguage;

  /// No description provided for @compareBaseline.
  ///
  /// In en, this message translates to:
  /// **'Compare with my baseline'**
  String get compareBaseline;

  /// No description provided for @compareExplainer.
  ///
  /// In en, this message translates to:
  /// **'Same person, same phone: the attack trace above stands out against your own well-day trace.'**
  String get compareExplainer;

  /// No description provided for @continueBtn.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueBtn;

  /// No description provided for @detailBody.
  ///
  /// In en, this message translates to:
  /// **'Severity: {sev}/5\nTrigger: {trigger}\nRecorded by: {who}\nSymptoms: nausea, tinnitus\nMedication taken: (recorded, none listed)'**
  String detailBody(int sev, String trigger, String who);

  /// No description provided for @dizzyTodayQ.
  ///
  /// In en, this message translates to:
  /// **'Dizzy today?'**
  String get dizzyTodayQ;

  /// No description provided for @doctorLine.
  ///
  /// In en, this message translates to:
  /// **'{date} — severity {sev}/5'**
  String doctorLine(String date, int sev);

  /// No description provided for @doctorPeriod.
  ///
  /// In en, this message translates to:
  /// **'Last 3 months'**
  String get doctorPeriod;

  /// No description provided for @doctorSub.
  ///
  /// In en, this message translates to:
  /// **'{trigger} · {tri} · recorded by {who}'**
  String doctorSub(String tri, String trigger, String who);

  /// No description provided for @doctorSummary.
  ///
  /// In en, this message translates to:
  /// **'9 attacks · 21 dizzy days · check-in adherence 92%'**
  String get doctorSummary;

  /// No description provided for @doctorTitle.
  ///
  /// In en, this message translates to:
  /// **'For your doctor'**
  String get doctorTitle;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @dur1.
  ///
  /// In en, this message translates to:
  /// **'< 1 min'**
  String get dur1;

  /// No description provided for @dur2.
  ///
  /// In en, this message translates to:
  /// **'1–5 min'**
  String get dur2;

  /// No description provided for @dur3.
  ///
  /// In en, this message translates to:
  /// **'5–20 min'**
  String get dur3;

  /// No description provided for @dur4.
  ///
  /// In en, this message translates to:
  /// **'> 20 min'**
  String get dur4;

  /// No description provided for @durAllDay.
  ///
  /// In en, this message translates to:
  /// **'All day'**
  String get durAllDay;

  /// No description provided for @durHalfDay.
  ///
  /// In en, this message translates to:
  /// **'Half a day'**
  String get durHalfDay;

  /// No description provided for @durHour.
  ///
  /// In en, this message translates to:
  /// **'About an hour'**
  String get durHour;

  /// No description provided for @durJustStarted.
  ///
  /// In en, this message translates to:
  /// **'Just started'**
  String get durJustStarted;

  /// No description provided for @exportPdf.
  ///
  /// In en, this message translates to:
  /// **'Export visit report (PDF)'**
  String get exportPdf;

  /// No description provided for @guidanceNote.
  ///
  /// In en, this message translates to:
  /// **'Voice guidance will talk you through the gaze steps.'**
  String get guidanceNote;

  /// No description provided for @guideC1Sub.
  ///
  /// In en, this message translates to:
  /// **'Face the patient, keep both eyes in the frame.'**
  String get guideC1Sub;

  /// No description provided for @guideC1Title.
  ///
  /// In en, this message translates to:
  /// **'Hold the phone steady'**
  String get guideC1Title;

  /// No description provided for @guideC2Sub.
  ///
  /// In en, this message translates to:
  /// **'Start, Stop, Re-record. The app talks you through it.'**
  String get guideC2Sub;

  /// No description provided for @guideC2Title.
  ///
  /// In en, this message translates to:
  /// **'Three buttons only'**
  String get guideC2Title;

  /// No description provided for @guideC3Sub.
  ///
  /// In en, this message translates to:
  /// **'A short form (under 60 seconds) completes the record.'**
  String get guideC3Sub;

  /// No description provided for @guideC3Title.
  ///
  /// In en, this message translates to:
  /// **'After recording'**
  String get guideC3Title;

  /// No description provided for @guideP1Sub.
  ///
  /// In en, this message translates to:
  /// **'One tap: Not dizzy / A bit dizzy / Attack!'**
  String get guideP1Sub;

  /// No description provided for @guideP1Title.
  ///
  /// In en, this message translates to:
  /// **'Check in every day'**
  String get guideP1Title;

  /// No description provided for @guideP2Sub.
  ///
  /// In en, this message translates to:
  /// **'Tap \"Attack!\" — recording opens at once. No forms first.'**
  String get guideP2Sub;

  /// No description provided for @guideP2Title.
  ///
  /// In en, this message translates to:
  /// **'If an attack starts'**
  String get guideP2Title;

  /// No description provided for @guideP3Sub.
  ///
  /// In en, this message translates to:
  /// **'Sit or lie down. Long-press SOS if it feels severe.'**
  String get guideP3Sub;

  /// No description provided for @guideP3Title.
  ///
  /// In en, this message translates to:
  /// **'Stay safe'**
  String get guideP3Title;

  /// No description provided for @homeDate.
  ///
  /// In en, this message translates to:
  /// **'Tue, Nov 10'**
  String get homeDate;

  /// No description provided for @howItWorksPatient.
  ///
  /// In en, this message translates to:
  /// **'How it works for you'**
  String get howItWorksPatient;

  /// No description provided for @howLong.
  ///
  /// In en, this message translates to:
  /// **'How long has it lasted?'**
  String get howLong;

  /// No description provided for @howLongLast.
  ///
  /// In en, this message translates to:
  /// **'How long did it last?'**
  String get howLongLast;

  /// No description provided for @howRecordingWorks.
  ///
  /// In en, this message translates to:
  /// **'How recording works'**
  String get howRecordingWorks;

  /// No description provided for @howStrong.
  ///
  /// In en, this message translates to:
  /// **'How strong?'**
  String get howStrong;

  /// No description provided for @iAmFamily.
  ///
  /// In en, this message translates to:
  /// **'I am a family member'**
  String get iAmFamily;

  /// No description provided for @iAmFamilySub.
  ///
  /// In en, this message translates to:
  /// **'I record attacks for my family member and keep the archive.'**
  String get iAmFamilySub;

  /// No description provided for @iAmOk.
  ///
  /// In en, this message translates to:
  /// **'I am OK now'**
  String get iAmOk;

  /// No description provided for @iAmPatient.
  ///
  /// In en, this message translates to:
  /// **'I am the patient'**
  String get iAmPatient;

  /// No description provided for @iAmPatientSub.
  ///
  /// In en, this message translates to:
  /// **'I record my own attacks and check in daily.'**
  String get iAmPatientSub;

  /// No description provided for @learnGuide.
  ///
  /// In en, this message translates to:
  /// **'Record a usable video — 60-second guide for family'**
  String get learnGuide;

  /// No description provided for @learnGuideSub.
  ///
  /// In en, this message translates to:
  /// **'How-to guide'**
  String get learnGuideSub;

  /// No description provided for @learnNotices.
  ///
  /// In en, this message translates to:
  /// **'Notices'**
  String get learnNotices;

  /// No description provided for @learnNoticesSub.
  ///
  /// In en, this message translates to:
  /// **'What this app does and does not do'**
  String get learnNoticesSub;

  /// No description provided for @learnRedFlags.
  ///
  /// In en, this message translates to:
  /// **'Red flags — when to call emergency services'**
  String get learnRedFlags;

  /// No description provided for @learnRedFlagsSub.
  ///
  /// In en, this message translates to:
  /// **'Education, not triage'**
  String get learnRedFlagsSub;

  /// No description provided for @learnSafety.
  ///
  /// In en, this message translates to:
  /// **'Staying safe during an attack'**
  String get learnSafety;

  /// No description provided for @learnSafetySub.
  ///
  /// In en, this message translates to:
  /// **'Fall prevention'**
  String get learnSafetySub;

  /// No description provided for @learnTitle.
  ///
  /// In en, this message translates to:
  /// **'Learn'**
  String get learnTitle;

  /// No description provided for @mildTitle.
  ///
  /// In en, this message translates to:
  /// **'A bit dizzy — 30-second note'**
  String get mildTitle;

  /// No description provided for @monthSummary.
  ///
  /// In en, this message translates to:
  /// **'This month: 2 attacks · 6 dizzy days · 24 check-ins\nTop triggers: getting up, poor sleep'**
  String get monthSummary;

  /// No description provided for @newNote.
  ///
  /// In en, this message translates to:
  /// **'New note'**
  String get newNote;

  /// No description provided for @notDizzy.
  ///
  /// In en, this message translates to:
  /// **'Not dizzy'**
  String get notDizzy;

  /// No description provided for @noteBodyField.
  ///
  /// In en, this message translates to:
  /// **'Write anything — symptoms, sleep, food, questions for the doctor…'**
  String get noteBodyField;

  /// No description provided for @noteCardSub.
  ///
  /// In en, this message translates to:
  /// **'Felt pressure in the left ear after the flight. Slept badly two nights.'**
  String get noteCardSub;

  /// No description provided for @noteCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Note — Nov 6'**
  String get noteCardTitle;

  /// No description provided for @noteLinkNote.
  ///
  /// In en, this message translates to:
  /// **'Linked to: today\'s check-in (automatic, can be removed). Stored on this phone only.'**
  String get noteLinkNote;

  /// No description provided for @noteSaved.
  ///
  /// In en, this message translates to:
  /// **'Note saved.'**
  String get noteSaved;

  /// No description provided for @noteTitle.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get noteTitle;

  /// No description provided for @noteTitleField.
  ///
  /// In en, this message translates to:
  /// **'Title (optional)'**
  String get noteTitleField;

  /// No description provided for @notebook.
  ///
  /// In en, this message translates to:
  /// **'Notebook'**
  String get notebook;

  /// No description provided for @notesPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Free notes, kept on this phone only. Notes appear in the archive timeline; they are included in the doctor report only if you choose so when exporting.'**
  String get notesPrivacy;

  /// No description provided for @notice1.
  ///
  /// In en, this message translates to:
  /// **'This app is a recording aid. It does not diagnose anything.'**
  String get notice1;

  /// No description provided for @notice2.
  ///
  /// In en, this message translates to:
  /// **'If there are emergency warning signs (fainting, weakness, slurred speech, worst-ever dizziness), call emergency services first.'**
  String get notice2;

  /// No description provided for @notice3.
  ///
  /// In en, this message translates to:
  /// **'During an attack: sit or lie down, do not drive, do not walk around filming.'**
  String get notice3;

  /// No description provided for @notice4.
  ///
  /// In en, this message translates to:
  /// **'All videos and health notes stay on this phone only. No account, no cloud.'**
  String get notice4;

  /// No description provided for @oneTimeSetup.
  ///
  /// In en, this message translates to:
  /// **'One-time setup'**
  String get oneTimeSetup;

  /// No description provided for @otherSymptoms.
  ///
  /// In en, this message translates to:
  /// **'Other symptoms?'**
  String get otherSymptoms;

  /// No description provided for @pdfBody.
  ///
  /// In en, this message translates to:
  /// **'Dizzy Today? — Visit report\n\nOverview: frequency curve, trigger mix, severity trend (page 1)\nThen: attack by attack — waveform + key frames + structured history\n\nEmergency info: diagnoses / regular medication / allergies / clinician'**
  String get pdfBody;

  /// No description provided for @pdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Visit report (PDF preview)'**
  String get pdfTitle;

  /// No description provided for @pleaseNote.
  ///
  /// In en, this message translates to:
  /// **'Please note'**
  String get pleaseNote;

  /// No description provided for @possibleTrigger.
  ///
  /// In en, this message translates to:
  /// **'Possible trigger:'**
  String get possibleTrigger;

  /// No description provided for @qcEyes.
  ///
  /// In en, this message translates to:
  /// **'Eyes in frame'**
  String get qcEyes;

  /// No description provided for @qcLight.
  ///
  /// In en, this message translates to:
  /// **'Light OK'**
  String get qcLight;

  /// No description provided for @qcSteady.
  ///
  /// In en, this message translates to:
  /// **'Steady'**
  String get qcSteady;

  /// No description provided for @reRecord.
  ///
  /// In en, this message translates to:
  /// **'Re-record'**
  String get reRecord;

  /// No description provided for @recFamily.
  ///
  /// In en, this message translates to:
  /// **'Family'**
  String get recFamily;

  /// No description provided for @recSelf.
  ///
  /// In en, this message translates to:
  /// **'Self'**
  String get recSelf;

  /// No description provided for @recordBaseline.
  ///
  /// In en, this message translates to:
  /// **'Record my eyes now — baseline (30 s)'**
  String get recordBaseline;

  /// No description provided for @rerecordBaseline.
  ///
  /// In en, this message translates to:
  /// **'Re-record baseline'**
  String get rerecordBaseline;

  /// No description provided for @recordingCaregiver.
  ///
  /// In en, this message translates to:
  /// **'Recording — caregiver mode'**
  String get recordingCaregiver;

  /// No description provided for @recordingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Recording… {time}  ·  Look straight… now left… now right…'**
  String recordingEllipsis(String time);

  /// No description provided for @roleSwitchNote.
  ///
  /// In en, this message translates to:
  /// **'You can switch roles anytime in Settings. Records always show who recorded them.'**
  String get roleSwitchNote;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @saveNote.
  ///
  /// In en, this message translates to:
  /// **'Save note'**
  String get saveNote;

  /// No description provided for @saveToArchive.
  ///
  /// In en, this message translates to:
  /// **'Save to archive'**
  String get saveToArchive;

  /// No description provided for @savedArchive.
  ///
  /// In en, this message translates to:
  /// **'Saved to your archive.'**
  String get savedArchive;

  /// No description provided for @savedMild.
  ///
  /// In en, this message translates to:
  /// **'Saved: a bit dizzy today.'**
  String get savedMild;

  /// No description provided for @screeningMark.
  ///
  /// In en, this message translates to:
  /// **'Screening mark: {tri} · Beats: 14 · Fast phase: left'**
  String screeningMark(String tri);

  /// No description provided for @setContacts.
  ///
  /// In en, this message translates to:
  /// **'Emergency contacts'**
  String get setContacts;

  /// No description provided for @setContactsSub.
  ///
  /// In en, this message translates to:
  /// **'1–3 family members'**
  String get setContactsSub;

  /// No description provided for @setLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get setLanguage;

  /// No description provided for @setLanguageSub.
  ///
  /// In en, this message translates to:
  /// **'English (10 languages available)'**
  String get setLanguageSub;

  /// No description provided for @setPause.
  ///
  /// In en, this message translates to:
  /// **'Pause mode'**
  String get setPause;

  /// No description provided for @setPauseSub.
  ///
  /// In en, this message translates to:
  /// **'Pause check-ins while in hospital or travelling'**
  String get setPauseSub;

  /// No description provided for @setRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get setRole;

  /// No description provided for @setRoleSub.
  ///
  /// In en, this message translates to:
  /// **'Patient / Family member — tap to switch'**
  String get setRoleSub;

  /// No description provided for @setStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get setStorage;

  /// No description provided for @setStorageSub.
  ///
  /// In en, this message translates to:
  /// **'All data on this device only'**
  String get setStorageSub;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @setVoiceGuide.
  ///
  /// In en, this message translates to:
  /// **'Voice guidance'**
  String get setVoiceGuide;

  /// No description provided for @setVoiceGuideSub.
  ///
  /// In en, this message translates to:
  /// **'Spoken framing prompts and vibration cues while recording'**
  String get setVoiceGuideSub;

  /// No description provided for @setPromptMode.
  ///
  /// In en, this message translates to:
  /// **'Prompt style'**
  String get setPromptMode;

  /// No description provided for @promptModeEn.
  ///
  /// In en, this message translates to:
  /// **'English phrases'**
  String get promptModeEn;

  /// No description provided for @promptModeZh.
  ///
  /// In en, this message translates to:
  /// **'Chinese voice'**
  String get promptModeZh;

  /// No description provided for @promptModeVibration.
  ///
  /// In en, this message translates to:
  /// **'Vibration only'**
  String get promptModeVibration;

  /// No description provided for @promptModeOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get promptModeOff;

  /// No description provided for @exportDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Export diagnostic data'**
  String get exportDiagnostics;

  /// No description provided for @exportDiagnosticsSub.
  ///
  /// In en, this message translates to:
  /// **'Analysis sidecars and stores only - no videos'**
  String get exportDiagnosticsSub;

  /// No description provided for @exportMissingSidecars.
  ///
  /// In en, this message translates to:
  /// **'Note: {count} record file(s) were missing on the device and are not included in this export.'**
  String exportMissingSidecars(int count);

  /// No description provided for @cuePreviewSub.
  ///
  /// In en, this message translates to:
  /// **'Tap any row to hear the built-in prompt sound.'**
  String get cuePreviewSub;

  /// No description provided for @cuePreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Preview prompt sounds'**
  String get cuePreviewTitle;

  /// No description provided for @voiceAligned.
  ///
  /// In en, this message translates to:
  /// **'Face in frame'**
  String get voiceAligned;

  /// No description provided for @voiceRecStarted.
  ///
  /// In en, this message translates to:
  /// **'Recording started'**
  String get voiceRecStarted;

  /// No description provided for @voiceRecStopped.
  ///
  /// In en, this message translates to:
  /// **'Recording stopped'**
  String get voiceRecStopped;

  /// No description provided for @severityOf.
  ///
  /// In en, this message translates to:
  /// **'Severity {sev}/5 · {trigger} · Recorded by: {who}\n{tri}'**
  String severityOf(int sev, String tri, String trigger, String who);

  /// No description provided for @shareReport.
  ///
  /// In en, this message translates to:
  /// **'Share report'**
  String get shareReport;

  /// No description provided for @shareSnack.
  ///
  /// In en, this message translates to:
  /// **'Sharing isn\'t available right now.'**
  String get shareSnack;

  /// No description provided for @showDoctor.
  ///
  /// In en, this message translates to:
  /// **'Show to my doctor'**
  String get showDoctor;

  /// No description provided for @sosBody.
  ///
  /// In en, this message translates to:
  /// **'Stay seated and rest. If you have not tapped “I am OK now” before the countdown ends, this page will alert you with strong vibration and offer a help message you can send to family through the share sheet. This app does not call emergency services for you — if it is an emergency, call your local emergency number first.'**
  String get sosBody;

  /// No description provided for @sosHint.
  ///
  /// In en, this message translates to:
  /// **'SOS — long press if this attack is severe'**
  String get sosHint;

  /// No description provided for @sosSitDown.
  ///
  /// In en, this message translates to:
  /// **'Sit or lie down somewhere safe.'**
  String get sosSitDown;

  /// No description provided for @sosSnack.
  ///
  /// In en, this message translates to:
  /// **'Long-press to start the 20-minute safety countdown.'**
  String get sosSnack;

  /// No description provided for @sosTitle.
  ///
  /// In en, this message translates to:
  /// **'Safety countdown'**
  String get sosTitle;

  /// No description provided for @start.
  ///
  /// In en, this message translates to:
  /// **'START'**
  String get start;

  /// No description provided for @startUsing.
  ///
  /// In en, this message translates to:
  /// **'Start using Dizzy Today?'**
  String get startUsing;

  /// No description provided for @stop.
  ///
  /// In en, this message translates to:
  /// **'STOP'**
  String get stop;

  /// No description provided for @streak.
  ///
  /// In en, this message translates to:
  /// **'Check-in streak: {days} days'**
  String streak(int days);

  /// No description provided for @symEarFullness.
  ///
  /// In en, this message translates to:
  /// **'Ear fullness'**
  String get symEarFullness;

  /// No description provided for @symHeadache.
  ///
  /// In en, this message translates to:
  /// **'Headache'**
  String get symHeadache;

  /// No description provided for @symHearingChange.
  ///
  /// In en, this message translates to:
  /// **'Hearing change'**
  String get symHearingChange;

  /// No description provided for @symNausea.
  ///
  /// In en, this message translates to:
  /// **'Nausea'**
  String get symNausea;

  /// No description provided for @symTinnitus.
  ///
  /// In en, this message translates to:
  /// **'Tinnitus'**
  String get symTinnitus;

  /// No description provided for @tabArchive.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get tabArchive;

  /// No description provided for @tabHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHome;

  /// No description provided for @tabLearn.
  ///
  /// In en, this message translates to:
  /// **'Learn'**
  String get tabLearn;

  /// No description provided for @tabNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get tabNotes;

  /// No description provided for @tabSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get tabSettings;

  /// No description provided for @triNoneSeen.
  ///
  /// In en, this message translates to:
  /// **'No nystagmus seen'**
  String get triNoneSeen;

  /// No description provided for @triSuspected.
  ///
  /// In en, this message translates to:
  /// **'Suspected nystagmus'**
  String get triSuspected;

  /// No description provided for @fastPhaseDirection.
  ///
  /// In en, this message translates to:
  /// **'Fast-phase direction'**
  String get fastPhaseDirection;

  /// No description provided for @dirLeft.
  ///
  /// In en, this message translates to:
  /// **'Left'**
  String get dirLeft;

  /// No description provided for @dirRight.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get dirRight;

  /// No description provided for @dirUp.
  ///
  /// In en, this message translates to:
  /// **'Up'**
  String get dirUp;

  /// No description provided for @dirDown.
  ///
  /// In en, this message translates to:
  /// **'Down'**
  String get dirDown;

  /// No description provided for @trigDiet.
  ///
  /// In en, this message translates to:
  /// **'Diet'**
  String get trigDiet;

  /// No description provided for @trigGettingUp.
  ///
  /// In en, this message translates to:
  /// **'Getting up'**
  String get trigGettingUp;

  /// No description provided for @trigHeadTurn.
  ///
  /// In en, this message translates to:
  /// **'Head turn'**
  String get trigHeadTurn;

  /// No description provided for @trigPoorSleep.
  ///
  /// In en, this message translates to:
  /// **'Poor sleep'**
  String get trigPoorSleep;

  /// No description provided for @trigSkippedMeal.
  ///
  /// In en, this message translates to:
  /// **'Skipped meal'**
  String get trigSkippedMeal;

  /// No description provided for @trigStress.
  ///
  /// In en, this message translates to:
  /// **'Stress'**
  String get trigStress;

  /// No description provided for @trigWeather.
  ///
  /// In en, this message translates to:
  /// **'Weather'**
  String get trigWeather;

  /// No description provided for @voiceFollowsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Voice guidance will speak this language too.'**
  String get voiceFollowsLanguage;

  /// No description provided for @welcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome'**
  String get welcome;

  /// No description provided for @wfLabel.
  ///
  /// In en, this message translates to:
  /// **'Eye-movement waveform (assisted record — not a diagnosis)'**
  String get wfLabel;

  /// No description provided for @wfWellDay.
  ///
  /// In en, this message translates to:
  /// **'Eye-movement waveform — well day'**
  String get wfWellDay;

  /// No description provided for @whatTrigger.
  ///
  /// In en, this message translates to:
  /// **'What may have triggered it?'**
  String get whatTrigger;

  /// No description provided for @whoUsesPhone.
  ///
  /// In en, this message translates to:
  /// **'Who will use this phone?'**
  String get whoUsesPhone;

  /// No description provided for @writeNote.
  ///
  /// In en, this message translates to:
  /// **'Write a notebook note'**
  String get writeNote;

  /// No description provided for @headMotionLabel.
  ///
  /// In en, this message translates to:
  /// **'Head motion (gyroscope)'**
  String get headMotionLabel;

  /// No description provided for @headMotionBody.
  ///
  /// In en, this message translates to:
  /// **'Mostly still · one head turn at 0:12 · the turn matches the reported trigger. Head movement is separated from eye movement before the waveform is read.'**
  String get headMotionBody;

  /// No description provided for @cameraOff.
  ///
  /// In en, this message translates to:
  /// **'Camera unavailable'**
  String get cameraOff;

  /// No description provided for @recSummary.
  ///
  /// In en, this message translates to:
  /// **'Recording saved · video {sec}s · gyroscope {n} samples · stored on this device'**
  String recSummary(int sec, int n);

  /// No description provided for @qcDark.
  ///
  /// In en, this message translates to:
  /// **'Too dark'**
  String get qcDark;

  /// No description provided for @qcBlurry.
  ///
  /// In en, this message translates to:
  /// **'Blurry'**
  String get qcBlurry;

  /// No description provided for @qcShaky.
  ///
  /// In en, this message translates to:
  /// **'Hold steadier'**
  String get qcShaky;

  /// No description provided for @qcNoFace.
  ///
  /// In en, this message translates to:
  /// **'No face found'**
  String get qcNoFace;

  /// No description provided for @qcDetecting.
  ///
  /// In en, this message translates to:
  /// **'Detecting'**
  String get qcDetecting;

  /// No description provided for @qcTooClose.
  ///
  /// In en, this message translates to:
  /// **'Move the phone a little farther away'**
  String get qcTooClose;

  /// No description provided for @qcTooFar.
  ///
  /// In en, this message translates to:
  /// **'Too far — move closer'**
  String get qcTooFar;

  /// No description provided for @distApprox.
  ///
  /// In en, this message translates to:
  /// **'≈{cm} cm'**
  String distApprox(int cm);

  /// No description provided for @distGood.
  ///
  /// In en, this message translates to:
  /// **'Good distance'**
  String get distGood;

  /// No description provided for @distFar.
  ///
  /// In en, this message translates to:
  /// **'Too far'**
  String get distFar;

  /// No description provided for @distClose.
  ///
  /// In en, this message translates to:
  /// **'Too close'**
  String get distClose;

  /// No description provided for @qcEyesClosed.
  ///
  /// In en, this message translates to:
  /// **'Open your eyes and look at the camera'**
  String get qcEyesClosed;

  /// No description provided for @qcVerdict.
  ///
  /// In en, this message translates to:
  /// **'Quality: {label}'**
  String qcVerdict(String label);

  /// No description provided for @qcGood.
  ///
  /// In en, this message translates to:
  /// **'good'**
  String get qcGood;

  /// No description provided for @qcMarginal.
  ///
  /// In en, this message translates to:
  /// **'marginal'**
  String get qcMarginal;

  /// No description provided for @qcPoor.
  ///
  /// In en, this message translates to:
  /// **'poor'**
  String get qcPoor;

  /// No description provided for @lowLightOn.
  ///
  /// In en, this message translates to:
  /// **'Low-light assist on — screen is lighting your eyes'**
  String get lowLightOn;

  /// No description provided for @seekCareTitle.
  ///
  /// In en, this message translates to:
  /// **'Seek medical care promptly'**
  String get seekCareTitle;

  /// No description provided for @seekCareBody.
  ///
  /// In en, this message translates to:
  /// **'This app only records - it cannot diagnose or treat. If dizziness comes with weakness or numbness on one side, slurred speech, double vision, a severe headache, chest pain, fainting, or you cannot stand or walk, call emergency services now or go to hospital. Do not just record.'**
  String get seekCareBody;

  /// No description provided for @recordSeekCare.
  ///
  /// In en, this message translates to:
  /// **'Red flags - weakness, slurred speech, severe headache, fainting? Call emergency services now. Do not just record.'**
  String get recordSeekCare;

  /// No description provided for @learnTips.
  ///
  /// In en, this message translates to:
  /// **'Knowledge bites'**
  String get learnTips;

  /// No description provided for @learnTipsSub.
  ///
  /// In en, this message translates to:
  /// **'One-line tips for dizzy days and calm days'**
  String get learnTipsSub;

  /// No description provided for @dailyTip.
  ///
  /// In en, this message translates to:
  /// **'Tip of the day'**
  String get dailyTip;

  /// No description provided for @learnDhi.
  ///
  /// In en, this message translates to:
  /// **'Dizziness questionnaire (DHI)'**
  String get learnDhi;

  /// No description provided for @learnDhiSub.
  ///
  /// In en, this message translates to:
  /// **'A self-report record for your doctor - not a diagnosis'**
  String get learnDhiSub;

  /// No description provided for @dhiIntro.
  ///
  /// In en, this message translates to:
  /// **'Answer for your dizziness or unsteadiness over the past month. Answer every question: Yes, Sometimes or No.'**
  String get dhiIntro;

  /// No description provided for @dhiNote.
  ///
  /// In en, this message translates to:
  /// **'Your answers and the total score are saved as a record and can be included in your visit report. This app does not interpret your score.'**
  String get dhiNote;

  /// No description provided for @ansYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get ansYes;

  /// No description provided for @ansSometimes.
  ///
  /// In en, this message translates to:
  /// **'Sometimes'**
  String get ansSometimes;

  /// No description provided for @ansNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get ansNo;

  /// No description provided for @dhiTotal.
  ///
  /// In en, this message translates to:
  /// **'Total score'**
  String get dhiTotal;

  /// No description provided for @dhiHistory.
  ///
  /// In en, this message translates to:
  /// **'Previous results'**
  String get dhiHistory;

  /// No description provided for @dhiSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get dhiSaved;

  /// No description provided for @learnRehab.
  ///
  /// In en, this message translates to:
  /// **'Vestibular rehab, explained'**
  String get learnRehab;

  /// No description provided for @learnRehabSub.
  ///
  /// In en, this message translates to:
  /// **'What it is, exercise types, and safety first'**
  String get learnRehabSub;

  /// No description provided for @savedTitle.
  ///
  /// In en, this message translates to:
  /// **'Saved to your archive'**
  String get savedTitle;

  /// No description provided for @savedBody.
  ///
  /// In en, this message translates to:
  /// **'This record is kept on this phone only. You can view, compare and share it any time.'**
  String get savedBody;

  /// No description provided for @viewRecord.
  ///
  /// In en, this message translates to:
  /// **'View this record'**
  String get viewRecord;

  /// No description provided for @mostRecent.
  ///
  /// In en, this message translates to:
  /// **'Most recent'**
  String get mostRecent;

  /// No description provided for @severityLabel.
  ///
  /// In en, this message translates to:
  /// **'Severity'**
  String get severityLabel;

  /// No description provided for @triggerLabel.
  ///
  /// In en, this message translates to:
  /// **'Trigger'**
  String get triggerLabel;

  /// No description provided for @recorderLabel.
  ///
  /// In en, this message translates to:
  /// **'Recorded by'**
  String get recorderLabel;

  /// No description provided for @sendToDoctor.
  ///
  /// In en, this message translates to:
  /// **'Send to my doctor'**
  String get sendToDoctor;

  /// No description provided for @shareMsg.
  ///
  /// In en, this message translates to:
  /// **'Dizzy Today? attack record - {date}\nSeverity: {sev}/5 - Trigger: {trigger}\nRecorded with the Dizzy Today? app (video attached if available).'**
  String shareMsg(String date, int sev, String trigger);

  /// No description provided for @redoOnboarding.
  ///
  /// In en, this message translates to:
  /// **'Replay the welcome guide'**
  String get redoOnboarding;

  /// No description provided for @irisTestIntro.
  ///
  /// In en, this message translates to:
  /// **'Hold the phone still, face it and look at the centre dot for 30 seconds. Test once in bright light and once in dim light, then share the results back.'**
  String get irisTestIntro;

  /// No description provided for @irisTestStart.
  ///
  /// In en, this message translates to:
  /// **'Start 30 s test'**
  String get irisTestStart;

  /// No description provided for @irisTestStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get irisTestStop;

  /// No description provided for @irisTestShare.
  ///
  /// In en, this message translates to:
  /// **'Share results'**
  String get irisTestShare;

  /// No description provided for @irisTestSigma.
  ///
  /// In en, this message translates to:
  /// **'Iris jitter sigma'**
  String get irisTestSigma;

  /// No description provided for @irisTestFps.
  ///
  /// In en, this message translates to:
  /// **'Landmark frame rate'**
  String get irisTestFps;

  /// No description provided for @irisTestFaceRate.
  ///
  /// In en, this message translates to:
  /// **'Face found'**
  String get irisTestFaceRate;

  /// No description provided for @irisTestFrames.
  ///
  /// In en, this message translates to:
  /// **'Frames'**
  String get irisTestFrames;

  /// No description provided for @waveTitle.
  ///
  /// In en, this message translates to:
  /// **'Eye waveform'**
  String get waveTitle;

  /// No description provided for @waveBeats.
  ///
  /// In en, this message translates to:
  /// **'Beats'**
  String get waveBeats;

  /// No description provided for @waveInsufficient.
  ///
  /// In en, this message translates to:
  /// **'Recording quality too low to judge'**
  String get waveInsufficient;

  /// No description provided for @waveGatedFps.
  ///
  /// In en, this message translates to:
  /// **'Waveform only: the frame rate did not reach the level needed for a reading'**
  String get waveGatedFps;

  /// No description provided for @waveGatedNoise.
  ///
  /// In en, this message translates to:
  /// **'Waveform only: the image jitter (noise) was above the level needed for a reading'**
  String get waveGatedNoise;

  /// No description provided for @waveGatedCapture.
  ///
  /// In en, this message translates to:
  /// **'Waveform only: the recording quality was too low for a reading'**
  String get waveGatedCapture;

  /// No description provided for @waveAnalysisFailed.
  ///
  /// In en, this message translates to:
  /// **'Analysis failed — no judgement was made. Reason:'**
  String get waveAnalysisFailed;

  /// No description provided for @waveNoFaceFrames.
  ///
  /// In en, this message translates to:
  /// **'Extracted {n} frames, but no face was found in any of them — no judgement was made.'**
  String waveNoFaceFrames(int n);

  /// No description provided for @reanalyze.
  ///
  /// In en, this message translates to:
  /// **'Re-analyze'**
  String get reanalyze;

  /// No description provided for @reanalyzeFailed.
  ///
  /// In en, this message translates to:
  /// **'Re-analysis cannot run on this device'**
  String get reanalyzeFailed;

  /// No description provided for @trigNone.
  ///
  /// In en, this message translates to:
  /// **'Not specified'**
  String get trigNone;

  /// No description provided for @shareMsgNoSev.
  ///
  /// In en, this message translates to:
  /// **'Dizzy Today? attack record - {date}\nTrigger: {trigger}\nRecorded with the Dizzy Today? app (video attached if available).'**
  String shareMsgNoSev(String date, String trigger);

  /// No description provided for @doctorLineNoSev.
  ///
  /// In en, this message translates to:
  /// **'{date} — severity not rated'**
  String doctorLineNoSev(String date);

  /// No description provided for @demoDataNote.
  ///
  /// In en, this message translates to:
  /// **'Demo data — attacks you record will appear here.'**
  String get demoDataNote;

  /// No description provided for @monthSummaryReal.
  ///
  /// In en, this message translates to:
  /// **'This month: {n} attacks · {dizzy} dizzy days · {checkins} check-ins\nTop triggers: {triggers}'**
  String monthSummaryReal(int n, int dizzy, int checkins, String triggers);

  /// No description provided for @doctorSummaryReal.
  ///
  /// In en, this message translates to:
  /// **'{count} recorded attacks'**
  String doctorSummaryReal(int count);

  /// No description provided for @notesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No notes yet. Tap + to write the first one.'**
  String get notesEmpty;

  /// No description provided for @waveFrames.
  ///
  /// In en, this message translates to:
  /// **'Frames'**
  String get waveFrames;

  /// No description provided for @waveValid.
  ///
  /// In en, this message translates to:
  /// **'valid'**
  String get waveValid;

  /// No description provided for @repOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get repOverview;

  /// No description provided for @repPeriod.
  ///
  /// In en, this message translates to:
  /// **'Records from {from} to {to}'**
  String repPeriod(String from, String to);

  /// No description provided for @repCounts.
  ///
  /// In en, this message translates to:
  /// **'Attacks: {attacks} · Check-in days: {checkins} · Dizzy days: {dizzy}'**
  String repCounts(int attacks, int checkins, int dizzy);

  /// No description provided for @repList.
  ///
  /// In en, this message translates to:
  /// **'Attack records'**
  String get repList;

  /// No description provided for @repWave.
  ///
  /// In en, this message translates to:
  /// **'Representative attack waveform'**
  String get repWave;

  /// No description provided for @repDhi.
  ///
  /// In en, this message translates to:
  /// **'Dizziness Handicap Inventory (DHI)'**
  String get repDhi;

  /// No description provided for @repNotes.
  ///
  /// In en, this message translates to:
  /// **'Attached notes'**
  String get repNotes;

  /// No description provided for @repDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Patient-recorded aid for the treating clinician. It contains no diagnostic conclusion.'**
  String get repDisclaimer;

  /// No description provided for @repEmpty.
  ///
  /// In en, this message translates to:
  /// **'No records yet.'**
  String get repEmpty;

  /// No description provided for @repNoteToggle.
  ///
  /// In en, this message translates to:
  /// **'Include in report'**
  String get repNoteToggle;

  /// No description provided for @saveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save — please try again.'**
  String get saveFailed;

  /// No description provided for @recordDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete record'**
  String get recordDelete;

  /// No description provided for @recordDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this record?'**
  String get recordDeleteTitle;

  /// No description provided for @recordDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'The video and all data for this record will be permanently deleted. This cannot be undone.'**
  String get recordDeleteBody;

  /// No description provided for @recordDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get recordDeleteConfirm;

  /// No description provided for @recordCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get recordCancel;

  /// No description provided for @recordDeleted.
  ///
  /// In en, this message translates to:
  /// **'Record deleted'**
  String get recordDeleted;

  /// No description provided for @recordDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete this record.'**
  String get recordDeleteFailed;

  /// No description provided for @recordRemarkEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit remark'**
  String get recordRemarkEdit;

  /// No description provided for @recordRemarkAdd.
  ///
  /// In en, this message translates to:
  /// **'Add remark'**
  String get recordRemarkAdd;

  /// No description provided for @recordRemarkTitle.
  ///
  /// In en, this message translates to:
  /// **'Record remark'**
  String get recordRemarkTitle;

  /// No description provided for @recordRemarkHint.
  ///
  /// In en, this message translates to:
  /// **'A note about this record (kept on this device only; never included in the doctor report)'**
  String get recordRemarkHint;

  /// No description provided for @recordRemarkClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get recordRemarkClear;

  /// No description provided for @baselineTitlePlain.
  ///
  /// In en, this message translates to:
  /// **'Baseline recording'**
  String get baselineTitlePlain;

  /// No description provided for @baselineNoneSub.
  ///
  /// In en, this message translates to:
  /// **'No baseline yet — record one on a well day, so attacks can be compared against it'**
  String get baselineNoneSub;

  /// No description provided for @videoMissing.
  ///
  /// In en, this message translates to:
  /// **'No video file for this recording'**
  String get videoMissing;

  /// No description provided for @headMotionNone.
  ///
  /// In en, this message translates to:
  /// **'No head-motion data for this recording'**
  String get headMotionNone;

  /// No description provided for @headPoseTitle.
  ///
  /// In en, this message translates to:
  /// **'Head-pose replay'**
  String get headPoseTitle;

  /// No description provided for @headPoseBasisRelative.
  ///
  /// In en, this message translates to:
  /// **'Relative to the starting position'**
  String get headPoseBasisRelative;

  /// No description provided for @headPoseBasisGravity.
  ///
  /// In en, this message translates to:
  /// **'Turning is relative to the start · pitch and tilt are anchored to gravity'**
  String get headPoseBasisGravity;

  /// No description provided for @headPoseNeutral.
  ///
  /// In en, this message translates to:
  /// **'Near the starting pose'**
  String get headPoseNeutral;

  /// No description provided for @headPoseTurnLeft.
  ///
  /// In en, this message translates to:
  /// **'Turned left {deg}°'**
  String headPoseTurnLeft(int deg);

  /// No description provided for @headPoseTurnRight.
  ///
  /// In en, this message translates to:
  /// **'Turned right {deg}°'**
  String headPoseTurnRight(int deg);

  /// No description provided for @headPosePitchFwd.
  ///
  /// In en, this message translates to:
  /// **'Pitched forward {deg}°'**
  String headPosePitchFwd(int deg);

  /// No description provided for @headPosePitchBack.
  ///
  /// In en, this message translates to:
  /// **'Pitched back {deg}°'**
  String headPosePitchBack(int deg);

  /// No description provided for @headPoseTiltLeft.
  ///
  /// In en, this message translates to:
  /// **'Tilted left {deg}°'**
  String headPoseTiltLeft(int deg);

  /// No description provided for @headPoseTiltRight.
  ///
  /// In en, this message translates to:
  /// **'Tilted right {deg}°'**
  String headPoseTiltRight(int deg);

  /// No description provided for @headMotionStats.
  ///
  /// In en, this message translates to:
  /// **'Gyroscope record: average {mean} rad/s · peak {peak} rad/s'**
  String headMotionStats(String mean, String peak);

  /// No description provided for @monthSummaryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No records yet this month. Answer the daily question and record attacks as they happen — your monthly summary will appear here.'**
  String get monthSummaryEmpty;

  /// No description provided for @sosTimeUp.
  ///
  /// In en, this message translates to:
  /// **'Time is up'**
  String get sosTimeUp;

  /// No description provided for @sosSendHelp.
  ///
  /// In en, this message translates to:
  /// **'Send a help message'**
  String get sosSendHelp;

  /// No description provided for @sosHelpMsg.
  ///
  /// In en, this message translates to:
  /// **'I am having a severe dizzy spell and need help. Please call me. (Prepared by the Dizzy Today? app)'**
  String get sosHelpMsg;

  /// No description provided for @noteEmpty.
  ///
  /// In en, this message translates to:
  /// **'Write something first, then save.'**
  String get noteEmpty;

  /// No description provided for @repGenFailed.
  ///
  /// In en, this message translates to:
  /// **'Report generation failed — please try again.'**
  String get repGenFailed;

  /// No description provided for @fontFailNote.
  ///
  /// In en, this message translates to:
  /// **'The report font failed to load, so the PDF cannot be generated right now.'**
  String get fontFailNote;

  /// No description provided for @storageUsed.
  ///
  /// In en, this message translates to:
  /// **'Storage used: {size}'**
  String storageUsed(String size);

  /// No description provided for @modifyToday.
  ///
  /// In en, this message translates to:
  /// **'Change today\'s answer'**
  String get modifyToday;

  /// No description provided for @retakeDone.
  ///
  /// In en, this message translates to:
  /// **'Discarded — ready to record again'**
  String get retakeDone;

  /// No description provided for @analyzingVideo.
  ///
  /// In en, this message translates to:
  /// **'Analyzing recording…'**
  String get analyzingVideo;

  /// No description provided for @analyzingExtract.
  ///
  /// In en, this message translates to:
  /// **'Extracting frames {done}/{total}…'**
  String analyzingExtract(int done, int total);

  /// No description provided for @analyzingFrames.
  ///
  /// In en, this message translates to:
  /// **'Analyzing frames {done}/{total}…'**
  String analyzingFrames(int done, int total);

  /// No description provided for @analyzingElapsed.
  ///
  /// In en, this message translates to:
  /// **'Elapsed: {sec} s'**
  String analyzingElapsed(int sec);

  /// No description provided for @analyzingEta.
  ///
  /// In en, this message translates to:
  /// **'about {sec} s left'**
  String analyzingEta(int sec);

  /// No description provided for @stateAnalyzing.
  ///
  /// In en, this message translates to:
  /// **'Analysing'**
  String get stateAnalyzing;

  /// No description provided for @stateAnalysisIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Analysis incomplete'**
  String get stateAnalysisIncomplete;

  /// No description provided for @analysisPendingHint.
  ///
  /// In en, this message translates to:
  /// **'The report will be ready in about 2 minutes. You can leave this page — progress is shown in the archive.'**
  String get analysisPendingHint;

  /// No description provided for @waitForAnalysis.
  ///
  /// In en, this message translates to:
  /// **'Wait for the analysis to finish'**
  String get waitForAnalysis;

  /// No description provided for @backgroundAnalysis.
  ///
  /// In en, this message translates to:
  /// **'Analyse in the background'**
  String get backgroundAnalysis;

  /// No description provided for @stillAnalyzing.
  ///
  /// In en, this message translates to:
  /// **'Still analysing…'**
  String get stillAnalyzing;

  /// No description provided for @savedAnalyzingTitle.
  ///
  /// In en, this message translates to:
  /// **'Saved · Analysing'**
  String get savedAnalyzingTitle;

  /// No description provided for @stateUnfinished.
  ///
  /// In en, this message translates to:
  /// **'Unfinished'**
  String get stateUnfinished;

  /// No description provided for @saveFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save'**
  String get saveFailedTitle;

  /// No description provided for @saveFailedBody.
  ///
  /// In en, this message translates to:
  /// **'This recording could not be written to the archive. The video is still on this device — tap “Retry save”. If it keeps failing, export your records from the archive page.'**
  String get saveFailedBody;

  /// No description provided for @recordFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Recording failed'**
  String get recordFailedTitle;

  /// No description provided for @recordFailedBody.
  ///
  /// In en, this message translates to:
  /// **'No video was captured, so this take was not saved. Please record again.'**
  String get recordFailedBody;

  /// No description provided for @retrySave.
  ///
  /// In en, this message translates to:
  /// **'Retry save'**
  String get retrySave;

  /// No description provided for @viewInArchive.
  ///
  /// In en, this message translates to:
  /// **'View in archive'**
  String get viewInArchive;

  /// No description provided for @plungeTitle.
  ///
  /// In en, this message translates to:
  /// **'Some records are missing'**
  String get plungeTitle;

  /// No description provided for @plungeBody.
  ///
  /// In en, this message translates to:
  /// **'The archive held {oldCount} records last time the app was opened; now it holds {newCount}. If you did not delete them yourself, export a copy right away to keep what is left safe.'**
  String plungeBody(int oldCount, int newCount);

  /// No description provided for @exportNow.
  ///
  /// In en, this message translates to:
  /// **'Export now'**
  String get exportNow;

  /// No description provided for @gotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get gotIt;

  /// No description provided for @replayStepBack.
  ///
  /// In en, this message translates to:
  /// **'Back one frame'**
  String get replayStepBack;

  /// No description provided for @replayStepForward.
  ///
  /// In en, this message translates to:
  /// **'Forward one frame'**
  String get replayStepForward;

  /// No description provided for @replayFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen'**
  String get replayFullscreen;

  /// No description provided for @replayExitFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Exit fullscreen'**
  String get replayExitFullscreen;

  /// No description provided for @roiZoom.
  ///
  /// In en, this message translates to:
  /// **'Eye-area zoom'**
  String get roiZoom;

  /// No description provided for @roiReset.
  ///
  /// In en, this message translates to:
  /// **'Reset eye view'**
  String get roiReset;

  /// No description provided for @roiUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No eye landmarks are stored for this recording, so zoom is unavailable'**
  String get roiUnavailable;

  /// No description provided for @repTrendTitle.
  ///
  /// In en, this message translates to:
  /// **'Trend (last 90 days)'**
  String get repTrendTitle;

  /// No description provided for @repTrendSummary.
  ///
  /// In en, this message translates to:
  /// **'Attacks in the last 30 days: {attacks30} · in the last 90 days: {attacks90} · DHI records in the window: {dhi}'**
  String repTrendSummary(int attacks30, int attacks90, int dhi);

  /// No description provided for @repTrendFreq.
  ///
  /// In en, this message translates to:
  /// **'Attacks per week'**
  String get repTrendFreq;

  /// No description provided for @repTrendDur.
  ///
  /// In en, this message translates to:
  /// **'Attack duration'**
  String get repTrendDur;

  /// No description provided for @repTrendDhi.
  ///
  /// In en, this message translates to:
  /// **'DHI score'**
  String get repTrendDhi;

  /// No description provided for @repCompareTitle.
  ///
  /// In en, this message translates to:
  /// **'Baseline vs attack waveform (same scale)'**
  String get repCompareTitle;

  /// No description provided for @attackRecordStart.
  ///
  /// In en, this message translates to:
  /// **'Attack — start recording'**
  String get attackRecordStart;

  /// No description provided for @todayTimeline.
  ///
  /// In en, this message translates to:
  /// **'Today\'s timeline'**
  String get todayTimeline;

  /// No description provided for @todayNoEvents.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded yet today'**
  String get todayNoEvents;

  /// No description provided for @todaySummaryAttacks.
  ///
  /// In en, this message translates to:
  /// **'Attacks today: {count}'**
  String todaySummaryAttacks(int count);

  /// No description provided for @todaySummaryLast.
  ///
  /// In en, this message translates to:
  /// **'latest {time}'**
  String todaySummaryLast(String time);

  /// No description provided for @todaySummaryCurrent.
  ///
  /// In en, this message translates to:
  /// **'Now: {state}'**
  String todaySummaryCurrent(String state);

  /// No description provided for @undoCheckin.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undoCheckin;

  /// No description provided for @timelineAttackRecord.
  ///
  /// In en, this message translates to:
  /// **'Attack record'**
  String get timelineAttackRecord;
}

class _SDelegate extends LocalizationsDelegate<S> {
  const _SDelegate();

  @override
  Future<S> load(Locale locale) {
    return SynchronousFuture<S>(lookupS(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'de',
    'en',
    'es',
    'fr',
    'it',
    'ja',
    'ko',
    'pt',
    'ru',
    'zh',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_SDelegate old) => false;
}

S lookupS(Locale locale) {
  // Lookup logic when language+script codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.scriptCode) {
          case 'Hant':
            return SZhHant();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return SDe();
    case 'en':
      return SEn();
    case 'es':
      return SEs();
    case 'fr':
      return SFr();
    case 'it':
      return SIt();
    case 'ja':
      return SJa();
    case 'ko':
      return SKo();
    case 'pt':
      return SPt();
    case 'ru':
      return SRu();
    case 'zh':
      return SZh();
  }

  throw FlutterError(
    'S.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
