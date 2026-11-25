// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class SDe extends S {
  SDe([String locale = 'de']) : super(locale);

  @override
  String get aBitDizzy => 'A bit dizzy';

  @override
  String get alsoRecordEyes => 'Also record my eyes now (30 s)';

  @override
  String get appTitle => 'Dizzy Today?';

  @override
  String get archiveTitle => 'Attack archive';

  @override
  String get attack => 'Attack!';

  @override
  String get backfillTitle => 'Complete this record (≤60 s)';

  @override
  String get baselineCardSub =>
      'Comparison reference · Recorded by: self · Quality: good';

  @override
  String get baselineDetailBody =>
      'State at recording: not dizzy · Recorded by: self · Quality: good\nThis recording is the personal reference that attack waveforms are compared against.';

  @override
  String get baselineDetailTitle => 'Baseline';

  @override
  String get baselineHint =>
      'A well-day recording is the comparison reference for attack videos. Suggested about once a month.';

  @override
  String get baselineIntro =>
      'A short recording of your eyes on a normal day. It becomes the comparison reference for attack videos.';

  @override
  String get baselineRecording => 'Baseline recording';

  @override
  String get baselineSaved => 'Baseline saved';

  @override
  String get baselineSavedBody =>
      'Wenn ein Anfallsvideo vorhanden ist, kann seine Kurve im Archiv und in der Arztansicht neben dieser Basislinie angezeigt werden.';

  @override
  String get baselineSavedTitle => 'This is now your comparison baseline.';

  @override
  String get baselineTraceNote =>
      'Die Basiskurve wird hier nicht gezeichnet – öffne die Basislinie aus dem Archiv, um sie zu sehen.';

  @override
  String get cameraMock => '(keine Kameravorschau)\nHalte beide Augen im Bild';

  @override
  String get checkedInNotDizzy => 'Checked in: not dizzy today.';

  @override
  String get chooseLanguage => 'Choose your language';

  @override
  String get compareBaseline => 'Compare with my baseline';

  @override
  String get compareExplainer =>
      'Same person, same phone: the attack trace above stands out against your own well-day trace.';

  @override
  String get continueBtn => 'Continue';

  @override
  String detailBody(int sev, String trigger, String who) {
    return 'Severity: $sev/5\nTrigger: $trigger\nRecorded by: $who\nSymptoms: nausea, tinnitus\nMedication taken: (recorded, none listed)';
  }

  @override
  String get dizzyTodayQ => 'Dizzy today?';

  @override
  String doctorLine(String date, int sev) {
    return '$date — severity $sev/5';
  }

  @override
  String get doctorPeriod => 'Last 3 months';

  @override
  String doctorSub(String tri, String trigger, String who) {
    return '$trigger · $tri · recorded by $who';
  }

  @override
  String get doctorSummary =>
      '9 attacks · 21 dizzy days · check-in adherence 92%';

  @override
  String get doctorTitle => 'For your doctor';

  @override
  String get done => 'Done';

  @override
  String get dur1 => '< 1 min';

  @override
  String get dur2 => '1–5 min';

  @override
  String get dur3 => '5–20 min';

  @override
  String get dur4 => '> 20 min';

  @override
  String get durAllDay => 'All day';

  @override
  String get durHalfDay => 'Half a day';

  @override
  String get durHour => 'About an hour';

  @override
  String get durJustStarted => 'Just started';

  @override
  String get exportPdf => 'Export visit report (PDF)';

  @override
  String get guidanceNote =>
      'Voice guidance will talk you through the gaze steps.';

  @override
  String get guideC1Sub => 'Face the patient, keep both eyes in the frame.';

  @override
  String get guideC1Title => 'Hold the phone steady';

  @override
  String get guideC2Sub =>
      'Start, Stop, Re-record. The app talks you through it.';

  @override
  String get guideC2Title => 'Three buttons only';

  @override
  String get guideC3Sub =>
      'A short form (under 60 seconds) completes the record.';

  @override
  String get guideC3Title => 'After recording';

  @override
  String get guideP1Sub => 'One tap: Not dizzy / A bit dizzy / Attack!';

  @override
  String get guideP1Title => 'Check in every day';

  @override
  String get guideP2Sub =>
      'Tap \"Attack!\" — recording opens at once. No forms first.';

  @override
  String get guideP2Title => 'If an attack starts';

  @override
  String get guideP3Sub =>
      'Sit or lie down. Long-press SOS if it feels severe.';

  @override
  String get guideP3Title => 'Stay safe';

  @override
  String get homeDate => 'Tue, Nov 10';

  @override
  String get howItWorksPatient => 'How it works for you';

  @override
  String get howLong => 'How long has it lasted?';

  @override
  String get howLongLast => 'How long did it last?';

  @override
  String get howRecordingWorks => 'How recording works';

  @override
  String get howStrong => 'How strong?';

  @override
  String get iAmFamily => 'I am a family member';

  @override
  String get iAmFamilySub =>
      'I record attacks for my family member and keep the archive.';

  @override
  String get iAmOk => 'I am OK now';

  @override
  String get iAmPatient => 'I am the patient';

  @override
  String get iAmPatientSub => 'I record my own attacks and check in daily.';

  @override
  String get learnGuide => 'Record a usable video — 60-second guide for family';

  @override
  String get learnGuideSub => 'How-to guide';

  @override
  String get learnNotices => 'Notices';

  @override
  String get learnNoticesSub => 'What this app does and does not do';

  @override
  String get learnRedFlags => 'Red flags — when to call emergency services';

  @override
  String get learnRedFlagsSub => 'Education, not triage';

  @override
  String get learnSafety => 'Staying safe during an attack';

  @override
  String get learnSafetySub => 'Fall prevention';

  @override
  String get learnTitle => 'Learn';

  @override
  String get mildTitle => 'A bit dizzy — 30-second note';

  @override
  String get monthSummary =>
      'This month: 2 attacks · 6 dizzy days · 24 check-ins\nTop triggers: getting up, poor sleep';

  @override
  String get newNote => 'New note';

  @override
  String get notDizzy => 'Not dizzy';

  @override
  String get noteBodyField =>
      'Write anything — symptoms, sleep, food, questions for the doctor…';

  @override
  String get noteCardSub =>
      'Felt pressure in the left ear after the flight. Slept badly two nights.';

  @override
  String get noteCardTitle => 'Note — Nov 6';

  @override
  String get noteLinkNote =>
      'Linked to: today\'s check-in (automatic, can be removed). Stored on this phone only.';

  @override
  String get noteSaved => 'Notiz gespeichert.';

  @override
  String get noteTitle => 'Note';

  @override
  String get noteTitleField => 'Title (optional)';

  @override
  String get notebook => 'Notebook';

  @override
  String get notesPrivacy =>
      'Free notes, kept on this phone only. Notes appear in the archive timeline; they are included in the doctor report only if you choose so when exporting.';

  @override
  String get notice1 =>
      'This app is a recording aid. It does not diagnose anything.';

  @override
  String get notice2 =>
      'If there are emergency warning signs (fainting, weakness, slurred speech, worst-ever dizziness), call emergency services first.';

  @override
  String get notice3 =>
      'During an attack: sit or lie down, do not drive, do not walk around filming.';

  @override
  String get notice4 =>
      'All videos and health notes stay on this phone only. No account, no cloud.';

  @override
  String get oneTimeSetup => 'One-time setup';

  @override
  String get otherSymptoms => 'Other symptoms?';

  @override
  String get pdfBody =>
      'Dizzy Today? — Visit report\n\nOverview: frequency curve, trigger mix, severity trend (page 1)\nThen: attack by attack — waveform + key frames + structured history\n\nEmergency info: diagnoses / regular medication / allergies / clinician';

  @override
  String get pdfTitle => 'Visit report (PDF preview)';

  @override
  String get pleaseNote => 'Please note';

  @override
  String get possibleTrigger => 'Possible trigger:';

  @override
  String get qcEyes => 'Eyes in frame';

  @override
  String get qcLight => 'Light OK';

  @override
  String get qcSteady => 'Steady';

  @override
  String get reRecord => 'Re-record';

  @override
  String get recFamily => 'Family';

  @override
  String get recSelf => 'Self';

  @override
  String get recordBaseline => 'Record my eyes now — baseline (30 s)';

  @override
  String get rerecordBaseline => 'Baseline erneut aufzeichnen';

  @override
  String get recordingCaregiver => 'Recording — caregiver mode';

  @override
  String recordingEllipsis(String time) {
    return 'Recording… $time  ·  Look straight… now left… now right…';
  }

  @override
  String get roleSwitchNote =>
      'You can switch roles anytime in Settings. Records always show who recorded them.';

  @override
  String get save => 'Save';

  @override
  String get saveNote => 'Save note';

  @override
  String get saveToArchive => 'Save to archive';

  @override
  String get savedArchive => 'Saved to your archive.';

  @override
  String get savedMild => 'Saved: a bit dizzy today.';

  @override
  String screeningMark(String tri) {
    return 'Screening mark: $tri · Beats: 14 · Fast phase: left';
  }

  @override
  String get setContacts => 'Emergency contacts';

  @override
  String get setContactsSub => '1–3 family members';

  @override
  String get setLanguage => 'Language';

  @override
  String get setLanguageSub => 'English (10 languages available)';

  @override
  String get setPause => 'Pause mode';

  @override
  String get setPauseSub => 'Pause check-ins while in hospital or travelling';

  @override
  String get setRole => 'Role';

  @override
  String get setRoleSub => 'Patient / Family member — tap to switch';

  @override
  String get setStorage => 'Storage';

  @override
  String get setStorageSub => 'All data on this device only';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get setVoiceGuide => 'Sprachführung';

  @override
  String get setVoiceGuideSub =>
      'Gesprochene Hinweise zur Bildausrichtung und Vibration während der Aufnahme';

  @override
  String get setPromptMode => 'Hinweisart';

  @override
  String get promptModeEn => 'Englische Kurzansagen';

  @override
  String get promptModeZh => 'Chinesische Stimme';

  @override
  String get promptModeVibration => 'Nur Vibration';

  @override
  String get promptModeOff => 'Aus';

  @override
  String get exportDiagnostics => 'Diagnosedaten exportieren';

  @override
  String get exportDiagnosticsSub =>
      'Nur Analysedaten und Speicherdateien - keine Videos';

  @override
  String exportMissingSidecars(int count) {
    return 'Hinweis: $count Datendatei(en) fehlten auf dem Gerät und sind in diesem Export nicht enthalten.';
  }

  @override
  String get cuePreviewSub =>
      'Tippen Sie auf eine Zeile, um den eingebauten Hinweiston zu hören.';

  @override
  String get cuePreviewTitle => 'Ansagen anhören';

  @override
  String get voiceAligned => 'Gesicht im Bild';

  @override
  String get voiceRecStarted => 'Aufnahme gestartet';

  @override
  String get voiceRecStopped => 'Aufnahme beendet';

  @override
  String severityOf(int sev, String tri, String trigger, String who) {
    return 'Severity $sev/5 · $trigger · Recorded by: $who\n$tri';
  }

  @override
  String get shareReport => 'Share report';

  @override
  String get shareSnack => 'Teilen ist gerade nicht verfügbar.';

  @override
  String get showDoctor => 'Show to my doctor';

  @override
  String get sosBody =>
      'Stay seated and rest. If you have not tapped “I am OK now” before the countdown ends, this page will alert you with strong vibration and offer a help message you can send to family through the share sheet. This app does not call emergency services for you — if it is an emergency, call your local emergency number first.';

  @override
  String get sosHint => 'SOS — long press if this attack is severe';

  @override
  String get sosSitDown => 'Sit or lie down somewhere safe.';

  @override
  String get sosSnack => 'Long-press to start the 20-minute safety countdown.';

  @override
  String get sosTitle => 'Safety countdown';

  @override
  String get start => 'START';

  @override
  String get startUsing => 'Start using Dizzy Today?';

  @override
  String get stop => 'STOP';

  @override
  String streak(int days) {
    return 'Check-in streak: $days days';
  }

  @override
  String get symEarFullness => 'Ear fullness';

  @override
  String get symHeadache => 'Headache';

  @override
  String get symHearingChange => 'Hearing change';

  @override
  String get symNausea => 'Nausea';

  @override
  String get symTinnitus => 'Tinnitus';

  @override
  String get tabArchive => 'Archive';

  @override
  String get tabHome => 'Home';

  @override
  String get tabLearn => 'Learn';

  @override
  String get tabNotes => 'Notes';

  @override
  String get tabSettings => 'Settings';

  @override
  String get triNoneSeen => 'No nystagmus seen';

  @override
  String get triSuspected => 'Suspected nystagmus';

  @override
  String get fastPhaseDirection => 'Richtung der schnellen Phase';

  @override
  String get dirLeft => 'nach links';

  @override
  String get dirRight => 'nach rechts';

  @override
  String get dirUp => 'nach oben';

  @override
  String get dirDown => 'nach unten';

  @override
  String get trigDiet => 'Diet';

  @override
  String get trigGettingUp => 'Getting up';

  @override
  String get trigHeadTurn => 'Head turn';

  @override
  String get trigPoorSleep => 'Poor sleep';

  @override
  String get trigSkippedMeal => 'Skipped meal';

  @override
  String get trigStress => 'Stress';

  @override
  String get trigWeather => 'Weather';

  @override
  String get voiceFollowsLanguage =>
      'Voice guidance will speak this language too.';

  @override
  String get welcome => 'Welcome';

  @override
  String get wfLabel =>
      'Eye-movement waveform (assisted record — not a diagnosis)';

  @override
  String get wfWellDay => 'Eye-movement waveform — well day';

  @override
  String get whatTrigger => 'What may have triggered it?';

  @override
  String get whoUsesPhone => 'Who will use this phone?';

  @override
  String get writeNote => 'Write a notebook note';

  @override
  String get headMotionLabel => 'Head motion (gyroscope)';

  @override
  String get headMotionBody =>
      'Mostly still · one head turn at 0:12 · the turn matches the reported trigger. Head movement is separated from eye movement before the waveform is read.';

  @override
  String get cameraOff => 'Kamera nicht verfügbar';

  @override
  String recSummary(int sec, int n) {
    return 'Recording saved · video ${sec}s · gyroscope $n samples · stored on this device';
  }

  @override
  String get qcDark => 'Too dark';

  @override
  String get qcBlurry => 'Blurry';

  @override
  String get qcShaky => 'Hold steadier';

  @override
  String get qcNoFace => 'Kein Gesicht gefunden';

  @override
  String get qcDetecting => 'Suche läuft';

  @override
  String get qcTooClose => 'Halten Sie das Telefon etwas weiter weg';

  @override
  String get qcTooFar => 'Zu weit — bitte näher kommen';

  @override
  String distApprox(int cm) {
    return '≈$cm cm';
  }

  @override
  String get distGood => 'Abstand gut';

  @override
  String get distFar => 'Zu weit';

  @override
  String get distClose => 'Zu nah';

  @override
  String get qcEyesClosed =>
      'Öffnen Sie die Augen und schauen Sie in die Kamera';

  @override
  String qcVerdict(String label) {
    return 'Quality: $label';
  }

  @override
  String get qcGood => 'good';

  @override
  String get qcMarginal => 'marginal';

  @override
  String get qcPoor => 'poor';

  @override
  String get lowLightOn => 'Low-light assist on — screen is lighting your eyes';

  @override
  String get seekCareTitle => 'Seek medical care promptly';

  @override
  String get seekCareBody =>
      'This app only records - it cannot diagnose or treat. If dizziness comes with weakness or numbness on one side, slurred speech, double vision, a severe headache, chest pain, fainting, or you cannot stand or walk, call emergency services now or go to hospital. Do not just record.';

  @override
  String get recordSeekCare =>
      'Red flags - weakness, slurred speech, severe headache, fainting? Call emergency services now. Do not just record.';

  @override
  String get learnTips => 'Knowledge bites';

  @override
  String get learnTipsSub => 'One-line tips for dizzy days and calm days';

  @override
  String get dailyTip => 'Tip of the day';

  @override
  String get learnDhi => 'Dizziness questionnaire (DHI)';

  @override
  String get learnDhiSub =>
      'A self-report record for your doctor - not a diagnosis';

  @override
  String get dhiIntro =>
      'Answer for your dizziness or unsteadiness over the past month. Answer every question: Yes, Sometimes or No.';

  @override
  String get dhiNote =>
      'Your answers and the total score are saved as a record and can be included in your visit report. This app does not interpret your score.';

  @override
  String get ansYes => 'Yes';

  @override
  String get ansSometimes => 'Sometimes';

  @override
  String get ansNo => 'No';

  @override
  String get dhiTotal => 'Total score';

  @override
  String get dhiHistory => 'Previous results';

  @override
  String get dhiSaved => 'Saved';

  @override
  String get learnRehab => 'Vestibular rehab, explained';

  @override
  String get learnRehabSub => 'What it is, exercise types, and safety first';

  @override
  String get savedTitle => 'Saved to your archive';

  @override
  String get savedBody =>
      'This record is kept on this phone only. You can view, compare and share it any time.';

  @override
  String get viewRecord => 'View this record';

  @override
  String get mostRecent => 'Most recent';

  @override
  String get severityLabel => 'Severity';

  @override
  String get triggerLabel => 'Trigger';

  @override
  String get recorderLabel => 'Recorded by';

  @override
  String get sendToDoctor => 'Send to my doctor';

  @override
  String shareMsg(String date, int sev, String trigger) {
    return 'Dizzy Today? attack record - $date\nSeverity: $sev/5 - Trigger: $trigger\nRecorded with the Dizzy Today? app (video attached if available).';
  }

  @override
  String get redoOnboarding => 'Replay the welcome guide';

  @override
  String get irisTestIntro =>
      'Hold the phone still, face it and look at the centre dot for 30 seconds. Test once in bright light and once in dim light, then share the results back.';

  @override
  String get irisTestStart => 'Start 30 s test';

  @override
  String get irisTestStop => 'Stop';

  @override
  String get irisTestShare => 'Share results';

  @override
  String get irisTestSigma => 'Iris jitter sigma';

  @override
  String get irisTestFps => 'Landmark frame rate';

  @override
  String get irisTestFaceRate => 'Face found';

  @override
  String get irisTestFrames => 'Frames';

  @override
  String get waveTitle => 'Eye waveform';

  @override
  String get waveBeats => 'Beats';

  @override
  String get waveInsufficient => 'Recording quality too low to judge';

  @override
  String get waveGatedFps =>
      'Nur Wellenform: die Bildrate lag unter dem für eine Auswertung nötigen Wert';

  @override
  String get waveGatedNoise =>
      'Nur Wellenform: das Bildzittern (Rauschen) lag über dem für eine Auswertung nötigen Wert';

  @override
  String get waveGatedCapture =>
      'Nur Wellenform: Die Aufnahmequalität war für eine Auswertung zu niedrig';

  @override
  String get waveAnalysisFailed =>
      'Analysis failed — no judgement was made. Reason:';

  @override
  String waveNoFaceFrames(int n) {
    return 'Extracted $n frames, but no face was found in any of them — no judgement was made.';
  }

  @override
  String get reanalyze => 'Re-analyze';

  @override
  String get reanalyzeFailed => 'Re-analysis cannot run on this device';

  @override
  String get trigNone => 'Not specified';

  @override
  String shareMsgNoSev(String date, String trigger) {
    return 'Dizzy Today? attack record - $date\nTrigger: $trigger\nRecorded with the Dizzy Today? app (video attached if available).';
  }

  @override
  String doctorLineNoSev(String date) {
    return '$date — severity not rated';
  }

  @override
  String get demoDataNote => 'Demo data — attacks you record will appear here.';

  @override
  String monthSummaryReal(int n, int dizzy, int checkins, String triggers) {
    return 'This month: $n attacks · $dizzy dizzy days · $checkins check-ins\nTop triggers: $triggers';
  }

  @override
  String doctorSummaryReal(int count) {
    return '$count recorded attacks';
  }

  @override
  String get notesEmpty => 'No notes yet. Tap + to write the first one.';

  @override
  String get waveFrames => 'Frames';

  @override
  String get waveValid => 'valid';

  @override
  String get repOverview => 'Overview';

  @override
  String repPeriod(String from, String to) {
    return 'Records from $from to $to';
  }

  @override
  String repCounts(int attacks, int checkins, int dizzy) {
    return 'Attacks: $attacks · Check-in days: $checkins · Dizzy days: $dizzy';
  }

  @override
  String get repList => 'Attack records';

  @override
  String get repWave => 'Representative attack waveform';

  @override
  String get repDhi => 'Dizziness Handicap Inventory (DHI)';

  @override
  String get repNotes => 'Attached notes';

  @override
  String get repDisclaimer =>
      'Patient-recorded aid for the treating clinician. It contains no diagnostic conclusion.';

  @override
  String get repEmpty => 'No records yet.';

  @override
  String get repNoteToggle => 'Include in report';

  @override
  String get saveFailed => 'Could not save — please try again.';

  @override
  String get recordDelete => 'Datensatz löschen';

  @override
  String get recordDeleteTitle => 'Diesen Datensatz löschen?';

  @override
  String get recordDeleteBody =>
      'Video und alle Daten dieses Datensatzes werden endgültig gelöscht. Das kann nicht rückgängig gemacht werden.';

  @override
  String get recordDeleteConfirm => 'Löschen';

  @override
  String get recordCancel => 'Abbrechen';

  @override
  String get recordDeleted => 'Datensatz gelöscht';

  @override
  String get recordDeleteFailed =>
      'Der Datensatz konnte nicht gelöscht werden.';

  @override
  String get recordRemarkEdit => 'Anmerkung bearbeiten';

  @override
  String get recordRemarkAdd => 'Anmerkung hinzufügen';

  @override
  String get recordRemarkTitle => 'Anmerkung zum Datensatz';

  @override
  String get recordRemarkHint =>
      'Eine Notiz zu diesem Datensatz (bleibt nur auf diesem Gerät; nie im Arztbericht)';

  @override
  String get recordRemarkClear => 'Leeren';

  @override
  String get baselineTitlePlain => 'Baseline recording';

  @override
  String get baselineNoneSub =>
      'No baseline yet — record one on a well day, so attacks can be compared against it';

  @override
  String get videoMissing => 'No video file for this recording';

  @override
  String get headMotionNone => 'No head-motion data for this recording';

  @override
  String get headPoseTitle => 'Kopfhaltung – Wiedergabe';

  @override
  String get headPoseBasisRelative => 'Relativ zur Ausgangsposition';

  @override
  String get headPoseBasisGravity =>
      'Drehung relativ zum Start · Neigen und Kippen an der Schwerkraft verankert';

  @override
  String get headPoseNeutral => 'Nahe der Ausgangshaltung';

  @override
  String headPoseTurnLeft(int deg) {
    return 'Links gedreht $deg°';
  }

  @override
  String headPoseTurnRight(int deg) {
    return 'Rechts gedreht $deg°';
  }

  @override
  String headPosePitchFwd(int deg) {
    return 'Nach vorn geneigt $deg°';
  }

  @override
  String headPosePitchBack(int deg) {
    return 'Nach hinten geneigt $deg°';
  }

  @override
  String headPoseTiltLeft(int deg) {
    return 'Nach links gekippt $deg°';
  }

  @override
  String headPoseTiltRight(int deg) {
    return 'Nach rechts gekippt $deg°';
  }

  @override
  String headMotionStats(String mean, String peak) {
    return 'Gyroscope record: average $mean rad/s · peak $peak rad/s';
  }

  @override
  String get monthSummaryEmpty =>
      'No records yet this month. Answer the daily question and record attacks as they happen — your monthly summary will appear here.';

  @override
  String get sosTimeUp => 'Time is up';

  @override
  String get sosSendHelp => 'Send a help message';

  @override
  String get sosHelpMsg =>
      'I am having a severe dizzy spell and need help. Please call me. (Prepared by the Dizzy Today? app)';

  @override
  String get noteEmpty => 'Write something first, then save.';

  @override
  String get repGenFailed => 'Report generation failed — please try again.';

  @override
  String get fontFailNote =>
      'The report font failed to load, so the PDF cannot be generated right now.';

  @override
  String storageUsed(String size) {
    return 'Storage used: $size';
  }

  @override
  String get modifyToday => 'Change today\'s answer';

  @override
  String get retakeDone => 'Discarded — ready to record again';

  @override
  String get analyzingVideo => 'Analyzing recording…';

  @override
  String analyzingExtract(int done, int total) {
    return 'Extracting frames $done/$total…';
  }

  @override
  String analyzingFrames(int done, int total) {
    return 'Analyzing frames $done/$total…';
  }

  @override
  String analyzingElapsed(int sec) {
    return 'Elapsed: $sec s';
  }

  @override
  String analyzingEta(int sec) {
    return 'about $sec s left';
  }

  @override
  String get stateAnalyzing => 'Analyse läuft';

  @override
  String get stateAnalysisIncomplete => 'Analyse unvollständig';

  @override
  String get analysisPendingHint =>
      'Der Bericht ist in etwa 2 Minuten fertig. Sie können diese Seite verlassen – der Fortschritt steht im Archiv.';

  @override
  String get waitForAnalysis => 'Auf die Analyse warten';

  @override
  String get backgroundAnalysis => 'Im Hintergrund analysieren';

  @override
  String get stillAnalyzing => 'Analyse läuft weiterhin…';

  @override
  String get savedAnalyzingTitle => 'Gespeichert · Analyse läuft';

  @override
  String get stateUnfinished => 'Nicht abgeschlossen';

  @override
  String get saveFailedTitle => 'Speichern fehlgeschlagen';

  @override
  String get saveFailedBody =>
      'Diese Aufnahme konnte nicht im Archiv gespeichert werden. Das Video ist noch auf diesem Gerät – tippe auf „Erneut speichern“. Schlägt es weiter fehl, exportiere deine Aufzeichnungen von der Archivseite.';

  @override
  String get recordFailedTitle => 'Aufnahme fehlgeschlagen';

  @override
  String get recordFailedBody =>
      'Es wurde kein Video aufgenommen, daher wurde nichts gespeichert. Bitte nimm erneut auf.';

  @override
  String get retrySave => 'Erneut speichern';

  @override
  String get viewInArchive => 'Im Archiv ansehen';

  @override
  String get plungeTitle => 'Aufzeichnungen fehlen';

  @override
  String plungeBody(int oldCount, int newCount) {
    return 'Beim letzten Öffnen der App enthielt das Archiv $oldCount Aufzeichnungen; jetzt sind es $newCount. Wenn du sie nicht selbst gelöscht hast, exportiere sofort eine Kopie, um die verbliebenen zu sichern.';
  }

  @override
  String get exportNow => 'Jetzt exportieren';

  @override
  String get gotIt => 'Verstanden';

  @override
  String get replayStepBack => 'Ein Bild zurück';

  @override
  String get replayStepForward => 'Ein Bild vor';

  @override
  String get replayFullscreen => 'Vollbild';

  @override
  String get replayExitFullscreen => 'Vollbild beenden';

  @override
  String get roiZoom => 'Augenbereich-Zoom';

  @override
  String get roiReset => 'Zur Augenansicht zurück';

  @override
  String get roiUnavailable =>
      'Für diese Aufnahme sind keine Augen-Landmarken gespeichert – Zoom nicht verfügbar';

  @override
  String get repTrendTitle => 'Trend (letzte 90 Tage)';

  @override
  String repTrendSummary(int attacks30, int attacks90, int dhi) {
    return 'Anfälle in den letzten 30 Tagen: $attacks30 · in den letzten 90 Tagen: $attacks90 · DHI-Einträge im Zeitraum: $dhi';
  }

  @override
  String get repTrendFreq => 'Anfälle pro Woche';

  @override
  String get repTrendDur => 'Anfallsdauer';

  @override
  String get repTrendDhi => 'DHI-Wert';

  @override
  String get repCompareTitle =>
      'Basislinie und Anfall: Wellenform (gleiche Skala)';

  @override
  String get attackRecordStart => 'Anfall — Aufnahme starten';

  @override
  String get todayTimeline => 'Heutiger Verlauf';

  @override
  String get todayNoEvents => 'Heute noch keine Einträge';

  @override
  String todaySummaryAttacks(int count) {
    return 'Anfälle heute: $count';
  }

  @override
  String todaySummaryLast(String time) {
    return 'zuletzt $time';
  }

  @override
  String todaySummaryCurrent(String state) {
    return 'Aktuell: $state';
  }

  @override
  String get undoCheckin => 'Rückgängig';

  @override
  String get timelineAttackRecord => 'Anfallsaufzeichnung';
}
