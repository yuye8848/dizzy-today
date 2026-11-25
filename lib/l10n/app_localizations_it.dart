// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class SIt extends S {
  SIt([String locale = 'it']) : super(locale);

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
      'Quando esiste un video di una crisi, la sua forma d\'onda può essere mostrata accanto a questa baseline nell\'archivio e nella vista del medico.';

  @override
  String get baselineSavedTitle => 'This is now your comparison baseline.';

  @override
  String get baselineTraceNote =>
      'La forma d\'onda di base non è disegnata qui: apri la baseline dall\'archivio per vederla.';

  @override
  String get cameraMock =>
      '(nessuna anteprima fotocamera)\nTieni entrambi gli occhi nell\'inquadratura';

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
  String get noteSaved => 'Nota salvata.';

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
  String get rerecordBaseline => 'Registra di nuovo la baseline';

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
  String get setVoiceGuide => 'Guida vocale';

  @override
  String get setVoiceGuideSub =>
      'Indicazioni vocali di inquadratura e vibrazione durante la registrazione';

  @override
  String get setPromptMode => 'Modalità avvisi';

  @override
  String get promptModeEn => 'Frasi brevi in inglese';

  @override
  String get promptModeZh => 'Voce in cinese';

  @override
  String get promptModeVibration => 'Solo vibrazione';

  @override
  String get promptModeOff => 'Spento';

  @override
  String get exportDiagnostics => 'Esporta dati diagnostici';

  @override
  String get exportDiagnosticsSub =>
      'Solo dati di analisi e registri, niente video';

  @override
  String exportMissingSidecars(int count) {
    return 'Nota: $count file di registrazione mancavano sul dispositivo e non sono inclusi in questa esportazione.';
  }

  @override
  String get cuePreviewSub =>
      'Tocca una riga per ascoltare l\'avviso integrato.';

  @override
  String get cuePreviewTitle => 'Ascolta gli avvisi';

  @override
  String get voiceAligned => 'Volto inquadrato';

  @override
  String get voiceRecStarted => 'Registrazione avviata';

  @override
  String get voiceRecStopped => 'Registrazione terminata';

  @override
  String severityOf(int sev, String tri, String trigger, String who) {
    return 'Severity $sev/5 · $trigger · Recorded by: $who\n$tri';
  }

  @override
  String get shareReport => 'Share report';

  @override
  String get shareSnack => 'La condivisione non è disponibile al momento.';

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
  String get fastPhaseDirection => 'Direzione della fase rapida';

  @override
  String get dirLeft => 'Sinistra';

  @override
  String get dirRight => 'Destra';

  @override
  String get dirUp => 'Su';

  @override
  String get dirDown => 'Giù';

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
  String get cameraOff => 'Fotocamera non disponibile';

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
  String get qcNoFace => 'Nessun volto trovato';

  @override
  String get qcDetecting => 'Rilevamento in corso';

  @override
  String get qcTooClose => 'Allontani un po\' il telefono';

  @override
  String get qcTooFar => 'Troppo lontano — avvicinati';

  @override
  String distApprox(int cm) {
    return '≈$cm cm';
  }

  @override
  String get distGood => 'Distanza buona';

  @override
  String get distFar => 'Troppo lontano';

  @override
  String get distClose => 'Troppo vicino';

  @override
  String get qcEyesClosed => 'Apra gli occhi e guardi la fotocamera';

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
      'Solo forma d\'onda: la frequenza dei fotogrammi non ha raggiunto il livello necessario per una lettura';

  @override
  String get waveGatedNoise =>
      'Solo forma d\'onda: il tremolio dell\'immagine (rumore) superava il livello necessario per una lettura';

  @override
  String get waveGatedCapture =>
      'Solo forma d\'onda: la qualità della registrazione era troppo bassa per una lettura';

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
  String get recordDelete => 'Elimina registrazione';

  @override
  String get recordDeleteTitle => 'Eliminare questa registrazione?';

  @override
  String get recordDeleteBody =>
      'Il video e tutti i dati di questa registrazione verranno eliminati per sempre. L\'operazione non può essere annullata.';

  @override
  String get recordDeleteConfirm => 'Elimina';

  @override
  String get recordCancel => 'Annulla';

  @override
  String get recordDeleted => 'Registrazione eliminata';

  @override
  String get recordDeleteFailed =>
      'Impossibile eliminare questa registrazione.';

  @override
  String get recordRemarkEdit => 'Modifica nota';

  @override
  String get recordRemarkAdd => 'Aggiungi nota';

  @override
  String get recordRemarkTitle => 'Nota della registrazione';

  @override
  String get recordRemarkHint =>
      'Una nota su questa registrazione (resta solo su questo dispositivo; mai nel referto medico)';

  @override
  String get recordRemarkClear => 'Cancella testo';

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
  String get headPoseTitle => 'Riproduzione della posizione della testa';

  @override
  String get headPoseBasisRelative => 'Relativo alla posizione iniziale';

  @override
  String get headPoseBasisGravity =>
      'Rotazione relativa all\'inizio · inclinazione ancorata alla gravità';

  @override
  String get headPoseNeutral => 'Vicino alla postura iniziale';

  @override
  String headPoseTurnLeft(int deg) {
    return 'Ruotato a sinistra $deg°';
  }

  @override
  String headPoseTurnRight(int deg) {
    return 'Ruotato a destra $deg°';
  }

  @override
  String headPosePitchFwd(int deg) {
    return 'Inclinato in avanti $deg°';
  }

  @override
  String headPosePitchBack(int deg) {
    return 'Inclinato indietro $deg°';
  }

  @override
  String headPoseTiltLeft(int deg) {
    return 'Piegato a sinistra $deg°';
  }

  @override
  String headPoseTiltRight(int deg) {
    return 'Piegato a destra $deg°';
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
  String get stateAnalyzing => 'Analisi in corso';

  @override
  String get stateAnalysisIncomplete => 'Analisi incompleta';

  @override
  String get analysisPendingHint =>
      'Il rapporto sarà pronto tra circa 2 minuti. Puoi lasciare questa pagina: l\'avanzamento è mostrato nell\'archivio.';

  @override
  String get waitForAnalysis => 'Attendi il completamento dell\'analisi';

  @override
  String get backgroundAnalysis => 'Analizza in background';

  @override
  String get stillAnalyzing => 'Analisi ancora in corso…';

  @override
  String get savedAnalyzingTitle => 'Salvato · Analisi in corso';

  @override
  String get stateUnfinished => 'Non completato';

  @override
  String get saveFailedTitle => 'Salvataggio non riuscito';

  @override
  String get saveFailedBody =>
      'Questa registrazione non è stata salvata nell\'archivio. Il video è ancora su questo dispositivo: tocca «Riprova a salvare». Se continua a fallire, esporta le registrazioni dalla pagina dell\'archivio.';

  @override
  String get recordFailedTitle => 'Registrazione non riuscita';

  @override
  String get recordFailedBody =>
      'Nessun video è stato acquisito, quindi non è stato salvato nulla. Registra di nuovo.';

  @override
  String get retrySave => 'Riprova a salvare';

  @override
  String get viewInArchive => 'Vedi nell\'archivio';

  @override
  String get plungeTitle => 'Mancano delle registrazioni';

  @override
  String plungeBody(int oldCount, int newCount) {
    return 'L\'ultima volta che hai aperto l\'app, l\'archivio conteneva $oldCount registrazioni; ora ne contiene $newCount. Se non le hai eliminate tu, esporta subito una copia per proteggere quelle rimaste.';
  }

  @override
  String get exportNow => 'Esporta ora';

  @override
  String get gotIt => 'Ho capito';

  @override
  String get replayStepBack => 'Un fotogramma indietro';

  @override
  String get replayStepForward => 'Un fotogramma avanti';

  @override
  String get replayFullscreen => 'Schermo intero';

  @override
  String get replayExitFullscreen => 'Esci da schermo intero';

  @override
  String get roiZoom => 'Zoom sulla zona degli occhi';

  @override
  String get roiReset => 'Torna agli occhi';

  @override
  String get roiUnavailable =>
      'Per questa registrazione non sono salvati punti degli occhi; zoom non disponibile';

  @override
  String get repTrendTitle => 'Andamento (ultimi 90 giorni)';

  @override
  String repTrendSummary(int attacks30, int attacks90, int dhi) {
    return 'Crisi negli ultimi 30 giorni: $attacks30 · negli ultimi 90 giorni: $attacks90 · registrazioni DHI nel periodo: $dhi';
  }

  @override
  String get repTrendFreq => 'Crisi per settimana';

  @override
  String get repTrendDur => 'Durata delle crisi';

  @override
  String get repTrendDhi => 'Punteggio DHI';

  @override
  String get repCompareTitle => 'Basale e crisi: tracciati (stessa scala)';

  @override
  String get attackRecordStart => 'Attacco: avvia registrazione';

  @override
  String get todayTimeline => 'Cronologia di oggi';

  @override
  String get todayNoEvents => 'Ancora nessuna registrazione oggi';

  @override
  String todaySummaryAttacks(int count) {
    return 'Attacchi oggi: $count';
  }

  @override
  String todaySummaryLast(String time) {
    return 'ultimo $time';
  }

  @override
  String todaySummaryCurrent(String state) {
    return 'Ora: $state';
  }

  @override
  String get undoCheckin => 'Annulla';

  @override
  String get timelineAttackRecord => 'Registrazione attacco';
}
