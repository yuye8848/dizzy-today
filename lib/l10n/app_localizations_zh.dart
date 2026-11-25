// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class SZh extends S {
  SZh([String locale = 'zh']) : super(locale);

  @override
  String get aBitDizzy => '有点晕';

  @override
  String get alsoRecordEyes => '顺便录一段现在的眼睛（30 秒）';

  @override
  String get appTitle => '晕了吗';

  @override
  String get archiveTitle => '发作档案';

  @override
  String get attack => '发作了！';

  @override
  String get backfillTitle => '补全这条记录（60 秒内）';

  @override
  String get baselineCardSub => '对照基线 · 记录人：本人 · 质量：好';

  @override
  String get baselineDetailBody =>
      '录制时状态：不晕 · 记录人：本人 · 质量：好\n这段录像是个人对照基线，发作波形将与它对比。';

  @override
  String get baselineDetailTitle => '基线';

  @override
  String get baselineHint => '好日子录的基线是发作视频的对照参照，建议大约每月录一次。';

  @override
  String get baselineIntro => '在平常日子录一小段您的眼睛，它将成为发作视频的对照基线。';

  @override
  String get baselineRecording => '基线录制';

  @override
  String get baselineSaved => '基线已保存';

  @override
  String get baselineSavedBody => '有了发作视频后，它的波形可以在档案和医生查看模式中与这条基线并排显示。';

  @override
  String get baselineSavedTitle => '这现在是您的对照基线。';

  @override
  String get baselineTraceNote => '这里不绘制基线波形——请到档案中打开基线查看。';

  @override
  String get cameraMock => '（无摄像头预览）\n请让双眼保持在取景框内';

  @override
  String get checkedInNotDizzy => '已打卡：今天不晕。';

  @override
  String get chooseLanguage => '选择语言';

  @override
  String get compareBaseline => '与我的基线对比';

  @override
  String get compareExplainer => '同一个人、同一部手机：上面的发作波形与您自己的好日子波形一比就显出来了。';

  @override
  String get continueBtn => '继续';

  @override
  String detailBody(int sev, String trigger, String who) {
    return '严重程度：$sev/5\n诱因：$trigger\n记录人：$who\n伴随症状：恶心、耳鸣\n当时用药：（已记录，未填写）';
  }

  @override
  String get dizzyTodayQ => '今天晕了吗？';

  @override
  String doctorLine(String date, int sev) {
    return '$date — 严重程度 $sev/5';
  }

  @override
  String get doctorPeriod => '近 3 个月';

  @override
  String doctorSub(String tri, String trigger, String who) {
    return '$trigger · $tri · $who记录';
  }

  @override
  String get doctorSummary => '9 次发作 · 21 个晕日 · 打卡依从率 92%';

  @override
  String get doctorTitle => '给医生看';

  @override
  String get done => '完成';

  @override
  String get dur1 => '< 1 分钟';

  @override
  String get dur2 => '1–5 分钟';

  @override
  String get dur3 => '5–20 分钟';

  @override
  String get dur4 => '> 20 分钟';

  @override
  String get durAllDay => '一整天';

  @override
  String get durHalfDay => '半天';

  @override
  String get durHour => '约一小时';

  @override
  String get durJustStarted => '刚开始';

  @override
  String get exportPdf => '导出就诊报告（PDF）';

  @override
  String get guidanceNote => '语音引导会带您完成注视步骤。';

  @override
  String get guideC1Sub => '正对患者，让双眼保持在取景框内。';

  @override
  String get guideC1Title => '把手机拿稳';

  @override
  String get guideC2Sub => '开始、停止、重录。应用会全程语音提示。';

  @override
  String get guideC2Title => '只有三个按钮';

  @override
  String get guideC3Sub => '一段 60 秒内的小表格补全记录。';

  @override
  String get guideC3Title => '录完之后';

  @override
  String get guideP1Sub => '一键：不晕 / 有点晕 / 发作了。';

  @override
  String get guideP1Title => '每天打卡';

  @override
  String get guideP2Sub => '点「发作了」立刻进入录制，先不填任何表。';

  @override
  String get guideP2Title => '发作开始时';

  @override
  String get guideP3Sub => '先坐下或躺下。感觉严重就长按 SOS。';

  @override
  String get guideP3Title => '注意安全';

  @override
  String get homeDate => '11 月 10 日，周二';

  @override
  String get howItWorksPatient => '为您说明使用方式';

  @override
  String get howLong => '已经持续多久了？';

  @override
  String get howLongLast => '持续了多长时间？';

  @override
  String get howRecordingWorks => '录制是怎样进行的';

  @override
  String get howStrong => '有多强？';

  @override
  String get iAmFamily => '我是家属';

  @override
  String get iAmFamilySub => '我替家人记录发作并保管档案。';

  @override
  String get iAmOk => '我没事了';

  @override
  String get iAmPatient => '我是患者本人';

  @override
  String get iAmPatientSub => '我记录自己的发作，每天打卡。';

  @override
  String get learnGuide => '录出可用的视频 — 给家属的 60 秒教学';

  @override
  String get learnGuideSub => '操作指南';

  @override
  String get learnNotices => '注意事项';

  @override
  String get learnNoticesSub => '这个应用能做什么、不能做什么';

  @override
  String get learnRedFlags => '这些情况要马上打急救电话';

  @override
  String get learnRedFlagsSub => '健康教育，不是分诊判定';

  @override
  String get learnSafety => '发作期间的安全';

  @override
  String get learnSafetySub => '防跌倒';

  @override
  String get learnTitle => '学习区';

  @override
  String get mildTitle => '有点晕 — 30 秒轻记录';

  @override
  String get monthSummary => '本月：2 次发作 · 6 个晕日 · 24 次打卡\n主要诱因：起身、没睡好';

  @override
  String get newNote => '新笔记';

  @override
  String get notDizzy => '不晕';

  @override
  String get noteBodyField => '随便写 — 症状、睡眠、饮食、想问医生的问题……';

  @override
  String get noteCardSub => '坐完飞机后左耳发闷，连着两晚没睡好。';

  @override
  String get noteCardTitle => '笔记 — 11 月 6 日';

  @override
  String get noteLinkNote => '已关联：今天的打卡（自动，可移除）。仅存于本机。';

  @override
  String get noteSaved => '笔记已保存。';

  @override
  String get noteTitle => '笔记';

  @override
  String get noteTitleField => '标题（可选）';

  @override
  String get notebook => '笔记本';

  @override
  String get notesPrivacy => '自由笔记，仅存于本机。笔记会出现在档案时间线中；导出医生报告时只有您勾选才会带上。';

  @override
  String get notice1 => '本应用是记录辅助工具，不做任何诊断。';

  @override
  String get notice2 => '出现急救警示症状（晕厥、肢体无力、言语不清、有生以来最重的眩晕）时，先拨打急救电话。';

  @override
  String get notice3 => '发作期间：坐下或躺下，不要开车，不要拿着手机边走边拍。';

  @override
  String get notice4 => '全部视频和健康笔记只存于这部手机，没有账号、没有云端。';

  @override
  String get oneTimeSetup => '一次性设置';

  @override
  String get otherSymptoms => '还有其他症状吗？';

  @override
  String get pdfBody =>
      '晕了吗 — 就诊报告\n\n总览：频次曲线、诱因构成、严重程度趋势（第 1 页）\n然后逐次发作：波形 + 关键帧 + 结构化病史\n\n紧急信息：已确诊疾病 / 常用药 / 过敏 / 主治医生';

  @override
  String get pdfTitle => '就诊报告（PDF 预览）';

  @override
  String get pleaseNote => '请注意';

  @override
  String get possibleTrigger => '可能的诱因：';

  @override
  String get qcEyes => '双眼在框内';

  @override
  String get qcLight => '光线可以';

  @override
  String get qcSteady => '拿得稳';

  @override
  String get reRecord => '重录';

  @override
  String get recFamily => '家属';

  @override
  String get recSelf => '本人';

  @override
  String get recordBaseline => '录一段我现在的眼睛 — 基线（30 秒）';

  @override
  String get rerecordBaseline => '重新录制基线';

  @override
  String get recordingCaregiver => '录制中 — 照护者模式';

  @override
  String recordingEllipsis(String time) {
    return '录制中… $time · 请正视前方……再看左边……再看右边……';
  }

  @override
  String get roleSwitchNote => '角色随时可在设置里切换。每条记录都会标注是谁记录的。';

  @override
  String get save => '保存';

  @override
  String get saveNote => '保存笔记';

  @override
  String get saveToArchive => '存入档案';

  @override
  String get savedArchive => '已存入档案。';

  @override
  String get savedMild => '已保存：今天有点晕。';

  @override
  String screeningMark(String tri) {
    return '筛查标记：$tri · 节拍数：14 · 快相方向：向左';
  }

  @override
  String get setContacts => '紧急联系人';

  @override
  String get setContactsSub => '1–3 位家人';

  @override
  String get setLanguage => '语言';

  @override
  String get setLanguageSub => '简体中文（共 10 种语言）';

  @override
  String get setPause => '暂停模式';

  @override
  String get setPauseSub => '住院或旅行时暂停打卡';

  @override
  String get setRole => '角色';

  @override
  String get setRoleSub => '患者 / 家属 — 点击切换';

  @override
  String get setStorage => '存储';

  @override
  String get setStorageSub => '全部数据仅存于本机';

  @override
  String get settingsTitle => '设置';

  @override
  String get setVoiceGuide => '语音引导';

  @override
  String get setVoiceGuideSub => '录制时播报取景提示并以震动辅助';

  @override
  String get setPromptMode => '提示方式';

  @override
  String get promptModeEn => '英文短句';

  @override
  String get promptModeZh => '中文语音';

  @override
  String get promptModeVibration => '仅震动';

  @override
  String get promptModeOff => '关闭';

  @override
  String get exportDiagnostics => '导出诊断数据';

  @override
  String get exportDiagnosticsSub => '仅含分析数据与记录，不含录像';

  @override
  String exportMissingSidecars(int count) {
    return '注意：有 $count 个记录文件在设备上缺失，未包含在本次导出中。';
  }

  @override
  String get cuePreviewSub => '点按任意一行，试听内置提示音。';

  @override
  String get cuePreviewTitle => '试听提示音';

  @override
  String get voiceAligned => '已对齐';

  @override
  String get voiceRecStarted => '开始录制';

  @override
  String get voiceRecStopped => '录制结束';

  @override
  String severityOf(int sev, String tri, String trigger, String who) {
    return '严重程度 $sev/5 · $trigger · 记录人：$who\n$tri';
  }

  @override
  String get shareReport => '分享报告';

  @override
  String get shareSnack => '分享暂时不可用。';

  @override
  String get showDoctor => '给医生看';

  @override
  String get sosBody =>
      '先坐稳休息。如果倒计时结束前你没有点「我缓过来了」，本页会强震提醒，并提供一条求助信息，你可以通过分享面板发给家人。本应用不会替你拨打急救电话——情况紧急时，请先拨打当地急救电话。';

  @override
  String get sosHint => 'SOS — 这次发作很严重时请长按';

  @override
  String get sosSitDown => '先在安全的地方坐下或躺下。';

  @override
  String get sosSnack => '长按启动 20 分钟安全倒计时。';

  @override
  String get sosTitle => '安全倒计时';

  @override
  String get start => '开始';

  @override
  String get startUsing => '开始使用晕了吗';

  @override
  String get stop => '停止';

  @override
  String streak(int days) {
    return '打卡连续 $days 天';
  }

  @override
  String get symEarFullness => '耳闷';

  @override
  String get symHeadache => '头痛';

  @override
  String get symHearingChange => '听力变化';

  @override
  String get symNausea => '恶心';

  @override
  String get symTinnitus => '耳鸣';

  @override
  String get tabArchive => '档案';

  @override
  String get tabHome => '首页';

  @override
  String get tabLearn => '学习';

  @override
  String get tabNotes => '笔记';

  @override
  String get tabSettings => '设置';

  @override
  String get triNoneSeen => '未见眼震';

  @override
  String get triSuspected => '疑似眼震';

  @override
  String get fastPhaseDirection => '快相方向';

  @override
  String get dirLeft => '向左';

  @override
  String get dirRight => '向右';

  @override
  String get dirUp => '向上';

  @override
  String get dirDown => '向下';

  @override
  String get trigDiet => '饮食';

  @override
  String get trigGettingUp => '起身';

  @override
  String get trigHeadTurn => '转头';

  @override
  String get trigPoorSleep => '没睡好';

  @override
  String get trigSkippedMeal => '没吃饭';

  @override
  String get trigStress => '压力大';

  @override
  String get trigWeather => '天气';

  @override
  String get voiceFollowsLanguage => '语音引导也会使用这种语言。';

  @override
  String get welcome => '欢迎';

  @override
  String get wfLabel => '眼动波形（辅助记录 — 不是诊断结论）';

  @override
  String get wfWellDay => '眼动波形 — 好日子';

  @override
  String get whatTrigger => '可能是什么诱发的？';

  @override
  String get whoUsesPhone => '这部手机由谁使用？';

  @override
  String get writeNote => '写一条笔记本笔记';

  @override
  String get headMotionLabel => '头位（陀螺仪）';

  @override
  String get headMotionBody =>
      '基本静止 · 0:12 有一次转头 · 与所报诱因吻合。判读波形前，先把头动从眼动中分离出去。';

  @override
  String get cameraOff => '摄像头不可用';

  @override
  String recSummary(int sec, int n) {
    return '录制已保存 · 视频 $sec 秒 · 陀螺仪 $n 个采样 · 存于本机';
  }

  @override
  String get qcDark => '太暗了';

  @override
  String get qcBlurry => '画面模糊';

  @override
  String get qcShaky => '请拿稳一点';

  @override
  String get qcNoFace => '没找到脸';

  @override
  String get qcDetecting => '检测中';

  @override
  String get qcTooClose => '请把手机拿远一点';

  @override
  String get qcTooFar => '太远了，请靠近一点';

  @override
  String distApprox(int cm) {
    return '约${cm}cm';
  }

  @override
  String get distGood => '距离正好';

  @override
  String get distFar => '太远';

  @override
  String get distClose => '太近';

  @override
  String get qcEyesClosed => '请睁开眼睛，看向镜头';

  @override
  String qcVerdict(String label) {
    return '质量：$label';
  }

  @override
  String get qcGood => '好';

  @override
  String get qcMarginal => '一般';

  @override
  String get qcPoor => '差';

  @override
  String get lowLightOn => '低光辅助已开 — 屏幕正在为眼睛补光';

  @override
  String get seekCareTitle => '请及时就医';

  @override
  String get seekCareBody =>
      '本应用只做记录，不能诊断、不能治疗。如果头晕同时出现一侧肢体无力或麻木、说话不清、看东西重影、剧烈头痛、胸痛、晕倒，或者站不稳、走不了路，请立即拨打 120 或前往医院，不要只顾着录制。';

  @override
  String get recordSeekCare => '出现肢体无力、说话不清、剧烈头痛、晕倒等情况？请立即拨打 120，不要只顾录制。';

  @override
  String get learnTips => '小讲堂';

  @override
  String get learnTipsSub => '一句话小知识，晕与不晕都能看';

  @override
  String get dailyTip => '每日一则';

  @override
  String get learnDhi => '头晕问卷（DHI）';

  @override
  String get learnDhiSub => '自填记录，给医生看，不做诊断';

  @override
  String get dhiIntro => '请按过去一个月头晕或站立不稳的情况回答，每题必答：是、有时或否。';

  @override
  String get dhiNote => '您的答案和总分只作为记录保存，可附入就诊报告。本应用不解读分数。';

  @override
  String get ansYes => '是';

  @override
  String get ansSometimes => '有时';

  @override
  String get ansNo => '否';

  @override
  String get dhiTotal => '总分';

  @override
  String get dhiHistory => '历次结果';

  @override
  String get dhiSaved => '已保存';

  @override
  String get learnRehab => '前庭康复讲解';

  @override
  String get learnRehabSub => '是什么、有哪些类型、安全须知';

  @override
  String get savedTitle => '已保存到档案';

  @override
  String get savedBody => '这条记录只保存在这部手机上，随时可以查看、对比和分享。';

  @override
  String get viewRecord => '查看这条记录';

  @override
  String get mostRecent => '最近一次';

  @override
  String get severityLabel => '严重程度';

  @override
  String get triggerLabel => '可能诱因';

  @override
  String get recorderLabel => '记录人';

  @override
  String get sendToDoctor => '发送给医生';

  @override
  String shareMsg(String date, int sev, String trigger) {
    return '「晕了吗」发作记录 — $date\n严重程度：$sev/5 · 可能诱因：$trigger\n由「晕了吗」app 记录（如有录像见附件）。';
  }

  @override
  String get redoOnboarding => '重看新手引导';

  @override
  String get irisTestIntro =>
      '拿稳手机、正对脸，注视屏幕中央的点 30 秒。先在明亮处测一次，再在昏暗处测一次，然后把结果分享回来。';

  @override
  String get irisTestStart => '开始 30 秒测量';

  @override
  String get irisTestStop => '停止';

  @override
  String get irisTestShare => '分享测量结果';

  @override
  String get irisTestSigma => '虹膜抖动 sigma';

  @override
  String get irisTestFps => '关键点帧率';

  @override
  String get irisTestFaceRate => '人脸检出率';

  @override
  String get irisTestFrames => '有效帧';

  @override
  String get waveTitle => '眼动波形';

  @override
  String get waveBeats => '节拍';

  @override
  String get waveInsufficient => '录制质量不足，未做判定';

  @override
  String get waveGatedFps => '仅展示波形：帧率未达到判定条件';

  @override
  String get waveGatedNoise => '仅展示波形：画面抖动（噪声）过大，未达到判定条件';

  @override
  String get waveGatedCapture => '仅展示波形：本次录制质量过低，未达到判定条件';

  @override
  String get waveAnalysisFailed => '分析失败，未做判定。原因：';

  @override
  String waveNoFaceFrames(int n) {
    return '已提取 $n 帧，但没有一帧检出人脸，未做判定。';
  }

  @override
  String get reanalyze => '重新分析';

  @override
  String get reanalyzeFailed => '本机无法执行重新分析';

  @override
  String get trigNone => '未填写';

  @override
  String shareMsgNoSev(String date, String trigger) {
    return '「晕了吗」发作记录 — $date\n可能诱因：$trigger\n由「晕了吗」app 记录（如有录像见附件）。';
  }

  @override
  String doctorLineNoSev(String date) {
    return '$date — 未评严重程度';
  }

  @override
  String get demoDataNote => '演示数据——你录下的发作会显示在这里。';

  @override
  String monthSummaryReal(int n, int dizzy, int checkins, String triggers) {
    return '本月：$n 次发作 · $dizzy 个晕日 · $checkins 次打卡\n主要诱因：$triggers';
  }

  @override
  String doctorSummaryReal(int count) {
    return '共 $count 次发作记录';
  }

  @override
  String get notesEmpty => '还没有笔记。点右上角写第一条。';

  @override
  String get waveFrames => '总帧数';

  @override
  String get waveValid => '有效';

  @override
  String get repOverview => '概览';

  @override
  String repPeriod(String from, String to) {
    return '记录期间：$from 至 $to';
  }

  @override
  String repCounts(int attacks, int checkins, int dizzy) {
    return '发作 $attacks 次 · 打卡 $checkins 天 · 晕日 $dizzy 天';
  }

  @override
  String get repList => '发作记录';

  @override
  String get repWave => '代表性发作波形';

  @override
  String get repDhi => '头晕障碍量表（DHI）记录';

  @override
  String get repNotes => '随附笔记';

  @override
  String get repDisclaimer => '本报告为患者自行记录的辅助材料，不含诊断结论。';

  @override
  String get repEmpty => '暂无记录。';

  @override
  String get repNoteToggle => '纳入就诊报告';

  @override
  String get saveFailed => '保存失败，请重试';

  @override
  String get recordDelete => '删除记录';

  @override
  String get recordDeleteTitle => '删除这条记录？';

  @override
  String get recordDeleteBody => '这条记录的视频和全部数据将被永久删除，无法恢复。';

  @override
  String get recordDeleteConfirm => '删除';

  @override
  String get recordCancel => '取消';

  @override
  String get recordDeleted => '记录已删除';

  @override
  String get recordDeleteFailed => '删除失败，这条记录未能删除。';

  @override
  String get recordRemarkEdit => '编辑备注';

  @override
  String get recordRemarkAdd => '添加备注';

  @override
  String get recordRemarkTitle => '记录备注';

  @override
  String get recordRemarkHint => '给这条记录写点备注（只存本机，永不进入医生报告）';

  @override
  String get recordRemarkClear => '清空';

  @override
  String get baselineTitlePlain => '基线录制';

  @override
  String get baselineNoneSub => '还没有基线记录——在不晕的时候录一条，之后发作时可以和它对比';

  @override
  String get videoMissing => '这条记录没有视频文件';

  @override
  String get headMotionNone => '这条记录没有头位数据';

  @override
  String get headPoseTitle => '头位回放';

  @override
  String get headPoseBasisRelative => '相对起始位置';

  @override
  String get headPoseBasisGravity => '转向相对起始 · 俯仰与侧倾相对重力';

  @override
  String get headPoseNeutral => '接近起始姿态';

  @override
  String headPoseTurnLeft(int deg) {
    return '向左转 $deg°';
  }

  @override
  String headPoseTurnRight(int deg) {
    return '向右转 $deg°';
  }

  @override
  String headPosePitchFwd(int deg) {
    return '前倾 $deg°';
  }

  @override
  String headPosePitchBack(int deg) {
    return '后仰 $deg°';
  }

  @override
  String headPoseTiltLeft(int deg) {
    return '向左侧倾 $deg°';
  }

  @override
  String headPoseTiltRight(int deg) {
    return '向右侧倾 $deg°';
  }

  @override
  String headMotionStats(String mean, String peak) {
    return '陀螺记录：平均 $mean rad/s · 峰值 $peak rad/s';
  }

  @override
  String get monthSummaryEmpty => '本月还没有记录。每天回答一次「晕了吗」，发作时录一条，月度小结就会出现在这里。';

  @override
  String get sosTimeUp => '时间到了';

  @override
  String get sosSendHelp => '发送求助信息';

  @override
  String get sosHelpMsg => '我现在头晕得很厉害，需要帮助，请给我打电话。（由「晕了吗」应用准备的求助信息）';

  @override
  String get noteEmpty => '先写点内容，再保存';

  @override
  String get repGenFailed => '报告生成失败，请重试';

  @override
  String get fontFailNote => '报告字体加载失败，暂时无法生成 PDF';

  @override
  String storageUsed(String size) {
    return '已占用空间：$size';
  }

  @override
  String get modifyToday => '修改今日状态';

  @override
  String get retakeDone => '已丢弃，可以重新录制';

  @override
  String get analyzingVideo => '正在分析录像…';

  @override
  String analyzingExtract(int done, int total) {
    return '正在抽帧 $done/$total…';
  }

  @override
  String analyzingFrames(int done, int total) {
    return '正在分析 $done/$total…';
  }

  @override
  String analyzingElapsed(int sec) {
    return '已用时：$sec 秒';
  }

  @override
  String analyzingEta(int sec) {
    return '预计还需约 $sec 秒';
  }

  @override
  String get stateAnalyzing => '分析中';

  @override
  String get stateAnalysisIncomplete => '分析未完成';

  @override
  String get analysisPendingHint => '报告约 2 分钟后生成，可先离开本页，进度可在档案里查看。';

  @override
  String get waitForAnalysis => '等待分析完成';

  @override
  String get backgroundAnalysis => '后台分析';

  @override
  String get stillAnalyzing => '仍在分析中…';

  @override
  String get savedAnalyzingTitle => '已保存 · 分析进行中';

  @override
  String get stateUnfinished => '未完成';

  @override
  String get saveFailedTitle => '保存失败';

  @override
  String get saveFailedBody => '这条记录没能存进档案。录像还在本机，请点「重试保存」。如果反复失败，请到档案页导出记录备份。';

  @override
  String get recordFailedTitle => '录制失败';

  @override
  String get recordFailedBody => '这次没有录到视频，所以没有保存任何记录。请重新录制。';

  @override
  String get retrySave => '重试保存';

  @override
  String get viewInArchive => '去档案查看';

  @override
  String get plungeTitle => '记录数量异常减少';

  @override
  String plungeBody(int oldCount, int newCount) {
    return '上次打开应用时档案里有 $oldCount 条记录，现在只有 $newCount 条。如果不是你自己删的，请立即导出一份，把剩下的记录先保住。';
  }

  @override
  String get exportNow => '立即导出';

  @override
  String get gotIt => '我知道了';

  @override
  String get replayStepBack => '后退一帧';

  @override
  String get replayStepForward => '前进一帧';

  @override
  String get replayFullscreen => '全屏';

  @override
  String get replayExitFullscreen => '退出全屏';

  @override
  String get roiZoom => '眼部放大';

  @override
  String get roiReset => '回到眼区';

  @override
  String get roiUnavailable => '这条记录没有保存眼部关键点，无法放大';

  @override
  String get repTrendTitle => '近 90 天趋势';

  @override
  String repTrendSummary(int attacks30, int attacks90, int dhi) {
    return '近 30 天发作 $attacks30 次 · 近 90 天发作 $attacks90 次 · 窗口内 DHI 记录 $dhi 份';
  }

  @override
  String get repTrendFreq => '每周发作次数';

  @override
  String get repTrendDur => '发作持续时间';

  @override
  String get repTrendDhi => 'DHI 评分';

  @override
  String get repCompareTitle => '基线与发作波形对比（同尺度）';

  @override
  String get attackRecordStart => '发作了，开始录制';

  @override
  String get todayTimeline => '今日时间线';

  @override
  String get todayNoEvents => '今天还没有记录';

  @override
  String todaySummaryAttacks(int count) {
    return '今天发作 $count 次';
  }

  @override
  String todaySummaryLast(String time) {
    return '最近一次 $time';
  }

  @override
  String todaySummaryCurrent(String state) {
    return '当前：$state';
  }

  @override
  String get undoCheckin => '撤销';

  @override
  String get timelineAttackRecord => '发作记录';
}

/// The translations for Chinese, using the Han script (`zh_Hant`).
class SZhHant extends SZh {
  SZhHant() : super('zh_Hant');

  @override
  String get aBitDizzy => '有點暈';

  @override
  String get alsoRecordEyes => '順便錄一段現在的眼睛（30 秒）';

  @override
  String get appTitle => '暈了嗎';

  @override
  String get archiveTitle => '發作檔案';

  @override
  String get attack => '發作了！';

  @override
  String get backfillTitle => '補全這條記錄（60 秒內）';

  @override
  String get baselineCardSub => '對照基線 · 記錄人：本人 · 質量：好';

  @override
  String get baselineDetailBody =>
      '錄製時狀態：不暈 · 記錄人：本人 · 質量：好\n這段錄像是個人對照基線，發作波形將與它對比。';

  @override
  String get baselineDetailTitle => '基線';

  @override
  String get baselineHint => '好日子錄的基線是發作視頻的對照參照，建議大約每月錄一次。';

  @override
  String get baselineIntro => '在平常日子錄一小段您的眼睛，它將成為發作視頻的對照基線。';

  @override
  String get baselineRecording => '基線錄製';

  @override
  String get baselineSaved => '基線已保存';

  @override
  String get baselineSavedBody => '有了發作影片後，它的波形可以在檔案和醫生查看模式中與這條基線並排顯示。';

  @override
  String get baselineSavedTitle => '這現在是您的對照基線。';

  @override
  String get baselineTraceNote => '這裡不繪製基線波形——請到檔案中開啟基線查看。';

  @override
  String get cameraMock => '（無攝影機預覽）\n請讓雙眼保持在取景框內';

  @override
  String get checkedInNotDizzy => '已打卡：今天不暈。';

  @override
  String get chooseLanguage => '選擇語言';

  @override
  String get compareBaseline => '與我的基線對比';

  @override
  String get compareExplainer => '同一個人、同一部手機：上面的發作波形與您自己的好日子波形一比就顯出來了。';

  @override
  String get continueBtn => '繼續';

  @override
  String detailBody(int sev, String trigger, String who) {
    return '嚴重程度：$sev/5\n誘因：$trigger\n記錄人：$who\n伴隨症狀：噁心、耳鳴\n當時用藥：（已記錄，未填寫）';
  }

  @override
  String get dizzyTodayQ => '今天暈了嗎？';

  @override
  String doctorLine(String date, int sev) {
    return '$date — 嚴重程度 $sev/5';
  }

  @override
  String get doctorPeriod => '近 3 個月';

  @override
  String doctorSub(String tri, String trigger, String who) {
    return '$trigger · $tri · $who記錄';
  }

  @override
  String get doctorSummary => '9 次發作 · 21 個暈日 · 打卡依從率 92%';

  @override
  String get doctorTitle => '給醫生看';

  @override
  String get done => '完成';

  @override
  String get dur1 => '< 1 分鐘';

  @override
  String get dur2 => '1–5 分鐘';

  @override
  String get dur3 => '5–20 分鐘';

  @override
  String get dur4 => '> 20 分鐘';

  @override
  String get durAllDay => '一整天';

  @override
  String get durHalfDay => '半天';

  @override
  String get durHour => '約一小時';

  @override
  String get durJustStarted => '剛開始';

  @override
  String get exportPdf => '導出就診報告（PDF）';

  @override
  String get guidanceNote => '語音引導會帶您完成注視步驟。';

  @override
  String get guideC1Sub => '正對患者，讓雙眼保持在取景框內。';

  @override
  String get guideC1Title => '把手機拿穩';

  @override
  String get guideC2Sub => '開始、停止、重錄。應用會全程語音提示。';

  @override
  String get guideC2Title => '只有三個按鈕';

  @override
  String get guideC3Sub => '一段 60 秒內的小表格補全記錄。';

  @override
  String get guideC3Title => '錄完之後';

  @override
  String get guideP1Sub => '一鍵：不暈 / 有點暈 / 發作了。';

  @override
  String get guideP1Title => '每天打卡';

  @override
  String get guideP2Sub => '點「發作了」立刻進入錄製，先不填任何表。';

  @override
  String get guideP2Title => '發作開始時';

  @override
  String get guideP3Sub => '先坐下或躺下。感覺嚴重就長按 SOS。';

  @override
  String get guideP3Title => '注意安全';

  @override
  String get homeDate => '11 月 10 日，週二';

  @override
  String get howItWorksPatient => '為您說明使用方式';

  @override
  String get howLong => '已經持續多久了？';

  @override
  String get howLongLast => '持續了多長時間？';

  @override
  String get howRecordingWorks => '錄製是怎樣進行的';

  @override
  String get howStrong => '有多強？';

  @override
  String get iAmFamily => '我是家屬';

  @override
  String get iAmFamilySub => '我替家人記錄發作並保管檔案。';

  @override
  String get iAmOk => '我沒事了';

  @override
  String get iAmPatient => '我是患者本人';

  @override
  String get iAmPatientSub => '我記錄自己的發作，每天打卡。';

  @override
  String get learnGuide => '錄出可用的視頻 — 給家屬的 60 秒教學';

  @override
  String get learnGuideSub => '操作指南';

  @override
  String get learnNotices => '注意事項';

  @override
  String get learnNoticesSub => '這個應用能做什麼、不能做什麼';

  @override
  String get learnRedFlags => '這些情況要馬上打急救電話';

  @override
  String get learnRedFlagsSub => '健康教育，不是分診判定';

  @override
  String get learnSafety => '發作期間的安全';

  @override
  String get learnSafetySub => '防跌倒';

  @override
  String get learnTitle => '學習區';

  @override
  String get mildTitle => '有點暈 — 30 秒輕記錄';

  @override
  String get monthSummary => '本月：2 次發作 · 6 個暈日 · 24 次打卡\n主要誘因：起身、沒睡好';

  @override
  String get newNote => '新筆記';

  @override
  String get notDizzy => '不暈';

  @override
  String get noteBodyField => '隨便寫 — 症狀、睡眠、飲食、想問醫生的問題……';

  @override
  String get noteCardSub => '坐完飛機後左耳發悶，連著兩晚沒睡好。';

  @override
  String get noteCardTitle => '筆記 — 11 月 6 日';

  @override
  String get noteLinkNote => '已關聯：今天的打卡（自動，可移除）。僅存於本機。';

  @override
  String get noteSaved => '筆記已儲存。';

  @override
  String get noteTitle => '筆記';

  @override
  String get noteTitleField => '標題（可選）';

  @override
  String get notebook => '筆記本';

  @override
  String get notesPrivacy => '自由筆記，僅存於本機。筆記會出現在檔案時間線中；導出醫生報告時只有您勾選才會帶上。';

  @override
  String get notice1 => '本應用是記錄輔助工具，不做任何診斷。';

  @override
  String get notice2 => '出現急救警示症狀（暈厥、肢體無力、言語不清、有生以來最重的眩暈）時，先撥打急救電話。';

  @override
  String get notice3 => '發作期間：坐下或躺下，不要開車，不要拿著手機邊走邊拍。';

  @override
  String get notice4 => '全部視頻和健康筆記只存於這部手機，沒有賬號、沒有云端。';

  @override
  String get oneTimeSetup => '一次性設置';

  @override
  String get otherSymptoms => '還有其他症狀嗎？';

  @override
  String get pdfBody =>
      '暈了嗎 — 就診報告\n\n總覽：頻次曲線、誘因構成、嚴重程度趨勢（第 1 頁）\n然後逐次發作：波形 + 關鍵幀 + 結構化病史\n\n緊急信息：已確診疾病 / 常用藥 / 過敏 / 主治醫生';

  @override
  String get pdfTitle => '就診報告（PDF 預覽）';

  @override
  String get pleaseNote => '請注意';

  @override
  String get possibleTrigger => '可能的誘因：';

  @override
  String get qcEyes => '雙眼在框內';

  @override
  String get qcLight => '光線可以';

  @override
  String get qcSteady => '拿得穩';

  @override
  String get reRecord => '重錄';

  @override
  String get recFamily => '家屬';

  @override
  String get recSelf => '本人';

  @override
  String get recordBaseline => '錄一段我現在的眼睛 — 基線（30 秒）';

  @override
  String get rerecordBaseline => '重新錄製基線';

  @override
  String get recordingCaregiver => '錄製中 — 照護者模式';

  @override
  String recordingEllipsis(String time) {
    return '錄製中… $time · 請正視前方……再看左邊……再看右邊……';
  }

  @override
  String get roleSwitchNote => '角色隨時可在設置裡切換。每條記錄都會標註是誰記錄的。';

  @override
  String get save => '保存';

  @override
  String get saveNote => '保存筆記';

  @override
  String get saveToArchive => '存入檔案';

  @override
  String get savedArchive => '已存入檔案。';

  @override
  String get savedMild => '已保存：今天有點暈。';

  @override
  String screeningMark(String tri) {
    return '篩查標記：$tri · 節拍數：14 · 快相方向：向左';
  }

  @override
  String get setContacts => '緊急聯繫人';

  @override
  String get setContactsSub => '1–3 位家人';

  @override
  String get setLanguage => '語言';

  @override
  String get setLanguageSub => '簡體中文（共 10 種語言）';

  @override
  String get setPause => '暫停模式';

  @override
  String get setPauseSub => '住院或旅行時暫停打卡';

  @override
  String get setRole => '角色';

  @override
  String get setRoleSub => '患者 / 家屬 — 點擊切換';

  @override
  String get setStorage => '存儲';

  @override
  String get setStorageSub => '全部數據僅存於本機';

  @override
  String get settingsTitle => '設置';

  @override
  String get setVoiceGuide => '語音引導';

  @override
  String get setVoiceGuideSub => '錄製時播報取景提示並以震動輔助';

  @override
  String get setPromptMode => '提示方式';

  @override
  String get promptModeEn => '英文短句';

  @override
  String get promptModeZh => '中文語音';

  @override
  String get promptModeVibration => '僅震動';

  @override
  String get promptModeOff => '關閉';

  @override
  String get exportDiagnostics => '匯出診斷資料';

  @override
  String get exportDiagnosticsSub => '僅含分析資料與記錄，不含錄影';

  @override
  String exportMissingSidecars(int count) {
    return '注意：有 $count 個記錄文件在設備上缺失，未包含在本次導出中。';
  }

  @override
  String get cuePreviewSub => '點按任意一行，試聽內置提示音。';

  @override
  String get cuePreviewTitle => '試聽提示音';

  @override
  String get voiceAligned => '已對齊';

  @override
  String get voiceRecStarted => '開始錄製';

  @override
  String get voiceRecStopped => '錄製結束';

  @override
  String severityOf(int sev, String tri, String trigger, String who) {
    return '嚴重程度 $sev/5 · $trigger · 記錄人：$who\n$tri';
  }

  @override
  String get shareReport => '分享報告';

  @override
  String get shareSnack => '分享暫時不可用。';

  @override
  String get showDoctor => '給醫生看';

  @override
  String get sosBody =>
      '先坐穩休息。如果倒計時結束前你沒有點「我緩過來了」，本頁會強震提醒，並提供一條求助信息，你可以通過分享面板發給家人。本應用不會替你撥打急救電話——情況緊急時，請先撥打當地急救電話。';

  @override
  String get sosHint => 'SOS — 這次發作很嚴重時請長按';

  @override
  String get sosSitDown => '先在安全的地方坐下或躺下。';

  @override
  String get sosSnack => '長按啟動 20 分鐘安全倒計時。';

  @override
  String get sosTitle => '安全倒計時';

  @override
  String get start => '開始';

  @override
  String get startUsing => '開始使用暈了嗎';

  @override
  String get stop => '停止';

  @override
  String streak(int days) {
    return '打卡連續 $days 天';
  }

  @override
  String get symEarFullness => '耳悶';

  @override
  String get symHeadache => '頭痛';

  @override
  String get symHearingChange => '聽力變化';

  @override
  String get symNausea => '噁心';

  @override
  String get symTinnitus => '耳鳴';

  @override
  String get tabArchive => '檔案';

  @override
  String get tabHome => '首頁';

  @override
  String get tabLearn => '學習';

  @override
  String get tabNotes => '筆記';

  @override
  String get tabSettings => '設置';

  @override
  String get triNoneSeen => '未見眼震';

  @override
  String get triSuspected => '疑似眼震';

  @override
  String get fastPhaseDirection => '快相方向';

  @override
  String get dirLeft => '向左';

  @override
  String get dirRight => '向右';

  @override
  String get dirUp => '向上';

  @override
  String get dirDown => '向下';

  @override
  String get trigDiet => '飲食';

  @override
  String get trigGettingUp => '起身';

  @override
  String get trigHeadTurn => '轉頭';

  @override
  String get trigPoorSleep => '沒睡好';

  @override
  String get trigSkippedMeal => '沒吃飯';

  @override
  String get trigStress => '壓力大';

  @override
  String get trigWeather => '天氣';

  @override
  String get voiceFollowsLanguage => '語音引導也會使用這種語言。';

  @override
  String get welcome => '歡迎';

  @override
  String get wfLabel => '眼動波形（輔助記錄 — 不是診斷結論）';

  @override
  String get wfWellDay => '眼動波形 — 好日子';

  @override
  String get whatTrigger => '可能是什麼誘發的？';

  @override
  String get whoUsesPhone => '這部手機由誰使用？';

  @override
  String get writeNote => '寫一條筆記本筆記';

  @override
  String get headMotionLabel => '頭位（陀螺儀）';

  @override
  String get headMotionBody =>
      '基本靜止 · 0:12 有一次轉頭 · 與所報誘因吻合。判讀波形前，先把頭動從眼動中分離出去。';

  @override
  String get cameraOff => '攝影機不可用';

  @override
  String recSummary(int sec, int n) {
    return '錄製已保存 · 視頻 $sec 秒 · 陀螺儀 $n 個採樣 · 存於本機';
  }

  @override
  String get qcDark => '太暗了';

  @override
  String get qcBlurry => '畫面模糊';

  @override
  String get qcShaky => '請拿穩一點';

  @override
  String get qcNoFace => '沒找到臉';

  @override
  String get qcDetecting => '檢測中';

  @override
  String get qcTooClose => '請把手機拿遠一點';

  @override
  String get qcTooFar => '太遠了，請靠近一點';

  @override
  String distApprox(int cm) {
    return '約${cm}cm';
  }

  @override
  String get distGood => '距離正好';

  @override
  String get distFar => '太遠';

  @override
  String get distClose => '太近';

  @override
  String get qcEyesClosed => '請睜開眼睛，看向鏡頭';

  @override
  String qcVerdict(String label) {
    return '質量：$label';
  }

  @override
  String get qcGood => '好';

  @override
  String get qcMarginal => '一般';

  @override
  String get qcPoor => '差';

  @override
  String get lowLightOn => '低光輔助已開 — 屏幕正在為眼睛補光';

  @override
  String get seekCareTitle => '請及時就醫';

  @override
  String get seekCareBody =>
      '本應用只做記錄，不能診斷、不能治療。如果頭暈同時出現一側肢體無力或麻木、說話不清、看東西重影、劇烈頭痛、胸痛、暈倒，或者站不穩、走不了路，請立即撥打 120 或前往醫院，不要只顧著錄製。';

  @override
  String get recordSeekCare => '出現肢體無力、說話不清、劇烈頭痛、暈倒等情況？請立即撥打 120，不要只顧錄製。';

  @override
  String get learnTips => '小講堂';

  @override
  String get learnTipsSub => '一句話小知識，暈與不暈都能看';

  @override
  String get dailyTip => '每日一則';

  @override
  String get learnDhi => '頭暈問卷（DHI）';

  @override
  String get learnDhiSub => '自填記錄，給醫生看，不做診斷';

  @override
  String get dhiIntro => '請按過去一個月頭暈或站立不穩的情況回答，每題必答：是、有時或否。';

  @override
  String get dhiNote => '您的答案和總分只作為記錄保存，可附入就診報告。本應用不解讀分數。';

  @override
  String get ansYes => '是';

  @override
  String get ansSometimes => '有時';

  @override
  String get ansNo => '否';

  @override
  String get dhiTotal => '總分';

  @override
  String get dhiHistory => '歷次結果';

  @override
  String get dhiSaved => '已保存';

  @override
  String get learnRehab => '前庭康復講解';

  @override
  String get learnRehabSub => '是什麼、有哪些類型、安全須知';

  @override
  String get savedTitle => '已保存到檔案';

  @override
  String get savedBody => '這條記錄只保存在這部手機上，隨時可以查看、對比和分享。';

  @override
  String get viewRecord => '查看這條記錄';

  @override
  String get mostRecent => '最近一次';

  @override
  String get severityLabel => '嚴重程度';

  @override
  String get triggerLabel => '可能誘因';

  @override
  String get recorderLabel => '記錄人';

  @override
  String get sendToDoctor => '發送給醫生';

  @override
  String shareMsg(String date, int sev, String trigger) {
    return '「暈了嗎」發作記錄 — $date\n嚴重程度：$sev/5 · 可能誘因：$trigger\n由「暈了嗎」app 記錄（如有錄像見附件）。';
  }

  @override
  String get redoOnboarding => '重看新手引導';

  @override
  String get irisTestIntro =>
      '拿穩手機、正對臉，注視屏幕中央的點 30 秒。先在明亮處測一次，再在昏暗處測一次，然後把結果分享回來。';

  @override
  String get irisTestStart => '開始 30 秒測量';

  @override
  String get irisTestStop => '停止';

  @override
  String get irisTestShare => '分享測量結果';

  @override
  String get irisTestSigma => '虹膜抖動 sigma';

  @override
  String get irisTestFps => '關鍵點幀率';

  @override
  String get irisTestFaceRate => '人臉檢出率';

  @override
  String get irisTestFrames => '有效幀';

  @override
  String get waveTitle => '眼動波形';

  @override
  String get waveBeats => '節拍';

  @override
  String get waveInsufficient => '錄製質量不足，未做判定';

  @override
  String get waveGatedFps => '僅展示波形：幀率未達到判定條件';

  @override
  String get waveGatedNoise => '僅展示波形：畫面抖動（噪聲）過大，未達到判定條件';

  @override
  String get waveGatedCapture => '僅展示波形：本次錄製品質過低，未達到判定條件';

  @override
  String get waveAnalysisFailed => '分析失敗，未做判定。原因：';

  @override
  String waveNoFaceFrames(int n) {
    return '已提取 $n 幀，但沒有一幀檢出人臉，未做判定。';
  }

  @override
  String get reanalyze => '重新分析';

  @override
  String get reanalyzeFailed => '本機無法執行重新分析';

  @override
  String get trigNone => '未填寫';

  @override
  String shareMsgNoSev(String date, String trigger) {
    return '「暈了嗎」發作記錄 — $date\n可能誘因：$trigger\n由「暈了嗎」app 記錄（如有錄像見附件）。';
  }

  @override
  String doctorLineNoSev(String date) {
    return '$date — 未評嚴重程度';
  }

  @override
  String get demoDataNote => '演示數據——你錄下的發作會顯示在這裡。';

  @override
  String monthSummaryReal(int n, int dizzy, int checkins, String triggers) {
    return '本月：$n 次發作 · $dizzy 個暈日 · $checkins 次打卡\n主要誘因：$triggers';
  }

  @override
  String doctorSummaryReal(int count) {
    return '共 $count 次發作記錄';
  }

  @override
  String get notesEmpty => '還沒有筆記。點右上角寫第一條。';

  @override
  String get waveFrames => '總幀數';

  @override
  String get waveValid => '有效';

  @override
  String get repOverview => '概覽';

  @override
  String repPeriod(String from, String to) {
    return '記錄期間：$from 至 $to';
  }

  @override
  String repCounts(int attacks, int checkins, int dizzy) {
    return '發作 $attacks 次 · 打卡 $checkins 天 · 暈日 $dizzy 天';
  }

  @override
  String get repList => '發作記錄';

  @override
  String get repWave => '代表性發作波形';

  @override
  String get repDhi => '頭暈障礙量表（DHI）記錄';

  @override
  String get repNotes => '隨附筆記';

  @override
  String get repDisclaimer => '本報告為患者自行記錄的輔助材料，不含診斷結論。';

  @override
  String get repEmpty => '暫無記錄。';

  @override
  String get repNoteToggle => '納入就診報告';

  @override
  String get saveFailed => '保存失敗，請重試';

  @override
  String get recordDelete => '刪除記錄';

  @override
  String get recordDeleteTitle => '刪除這條記錄？';

  @override
  String get recordDeleteBody => '這條記錄的影片和全部資料將被永久刪除，無法復原。';

  @override
  String get recordDeleteConfirm => '刪除';

  @override
  String get recordCancel => '取消';

  @override
  String get recordDeleted => '記錄已刪除';

  @override
  String get recordDeleteFailed => '刪除失敗，這條記錄未能刪除。';

  @override
  String get recordRemarkEdit => '編輯備註';

  @override
  String get recordRemarkAdd => '新增備註';

  @override
  String get recordRemarkTitle => '記錄備註';

  @override
  String get recordRemarkHint => '給這條記錄寫點備註（只存本機，永不進入醫生報告）';

  @override
  String get recordRemarkClear => '清空';

  @override
  String get baselineTitlePlain => '基線錄製';

  @override
  String get baselineNoneSub => '還沒有基線記錄——在不暈的時候錄一條，之後發作時可以和它對比';

  @override
  String get videoMissing => '這條記錄沒有視頻文件';

  @override
  String get headMotionNone => '這條記錄沒有頭位數據';

  @override
  String get headPoseTitle => '頭位回放';

  @override
  String get headPoseBasisRelative => '相對起始位置';

  @override
  String get headPoseBasisGravity => '轉向相對起始 · 俯仰與側傾相對重力';

  @override
  String get headPoseNeutral => '接近起始姿態';

  @override
  String headPoseTurnLeft(int deg) {
    return '向左轉 $deg°';
  }

  @override
  String headPoseTurnRight(int deg) {
    return '向右轉 $deg°';
  }

  @override
  String headPosePitchFwd(int deg) {
    return '前傾 $deg°';
  }

  @override
  String headPosePitchBack(int deg) {
    return '後仰 $deg°';
  }

  @override
  String headPoseTiltLeft(int deg) {
    return '向左側傾 $deg°';
  }

  @override
  String headPoseTiltRight(int deg) {
    return '向右側傾 $deg°';
  }

  @override
  String headMotionStats(String mean, String peak) {
    return '陀螺記錄：平均 $mean rad/s · 峰值 $peak rad/s';
  }

  @override
  String get monthSummaryEmpty => '本月還沒有記錄。每天回答一次「暈了嗎」，發作時錄一條，月度小結就會出現在這裡。';

  @override
  String get sosTimeUp => '時間到了';

  @override
  String get sosSendHelp => '發送求助信息';

  @override
  String get sosHelpMsg => '我現在頭暈得很厲害，需要幫助，請給我打電話。（由「暈了嗎」應用準備的求助信息）';

  @override
  String get noteEmpty => '先寫點內容，再保存';

  @override
  String get repGenFailed => '報告生成失敗，請重試';

  @override
  String get fontFailNote => '報告字體加載失敗，暫時無法生成 PDF';

  @override
  String storageUsed(String size) {
    return '已佔用空間：$size';
  }

  @override
  String get modifyToday => '修改今日狀態';

  @override
  String get retakeDone => '已丟棄，可以重新錄製';

  @override
  String get analyzingVideo => '正在分析錄像…';

  @override
  String analyzingExtract(int done, int total) {
    return '正在抽幀 $done/$total…';
  }

  @override
  String analyzingFrames(int done, int total) {
    return '正在分析 $done/$total…';
  }

  @override
  String analyzingElapsed(int sec) {
    return '已用時：$sec 秒';
  }

  @override
  String analyzingEta(int sec) {
    return '預計還需約 $sec 秒';
  }

  @override
  String get stateAnalyzing => '分析中';

  @override
  String get stateAnalysisIncomplete => '分析未完成';

  @override
  String get analysisPendingHint => '報告約 2 分鐘後產生，可先離開本頁，進度可在檔案裡查看。';

  @override
  String get waitForAnalysis => '等待分析完成';

  @override
  String get backgroundAnalysis => '背景分析';

  @override
  String get stillAnalyzing => '仍在分析中…';

  @override
  String get savedAnalyzingTitle => '已儲存 · 分析進行中';

  @override
  String get stateUnfinished => '未完成';

  @override
  String get saveFailedTitle => '儲存失敗';

  @override
  String get saveFailedBody => '這條記錄未能存入檔案。錄影還在本機，請點「重試儲存」。若反覆失敗，請到檔案頁匯出記錄備份。';

  @override
  String get recordFailedTitle => '錄製失敗';

  @override
  String get recordFailedBody => '這次沒有錄到影片，所以沒有儲存任何記錄。請重新錄製。';

  @override
  String get retrySave => '重試儲存';

  @override
  String get viewInArchive => '去檔案查看';

  @override
  String get plungeTitle => '記錄數量異常減少';

  @override
  String plungeBody(int oldCount, int newCount) {
    return '上次開啟應用程式時檔案裡有 $oldCount 條記錄，現在只有 $newCount 條。如果不是你自己刪的，請立即匯出一份，把剩下的記錄先保住。';
  }

  @override
  String get exportNow => '立即匯出';

  @override
  String get gotIt => '我知道了';

  @override
  String get replayStepBack => '後退一幀';

  @override
  String get replayStepForward => '前進一幀';

  @override
  String get replayFullscreen => '全螢幕';

  @override
  String get replayExitFullscreen => '退出全螢幕';

  @override
  String get roiZoom => '眼部放大';

  @override
  String get roiReset => '回到眼區';

  @override
  String get roiUnavailable => '這條記錄沒有保存眼部關鍵點，無法放大';

  @override
  String get repTrendTitle => '近 90 天趨勢';

  @override
  String repTrendSummary(int attacks30, int attacks90, int dhi) {
    return '近 30 天發作 $attacks30 次 · 近 90 天發作 $attacks90 次 · 窗口內 DHI 記錄 $dhi 份';
  }

  @override
  String get repTrendFreq => '每週發作次數';

  @override
  String get repTrendDur => '發作持續時間';

  @override
  String get repTrendDhi => 'DHI 評分';

  @override
  String get repCompareTitle => '基線與發作波形對比（同尺度）';

  @override
  String get attackRecordStart => '發作了，開始錄製';

  @override
  String get todayTimeline => '今日時間線';

  @override
  String get todayNoEvents => '今天還沒有記錄';

  @override
  String todaySummaryAttacks(int count) {
    return '今天發作 $count 次';
  }

  @override
  String todaySummaryLast(String time) {
    return '最近一次 $time';
  }

  @override
  String todaySummaryCurrent(String state) {
    return '目前：$state';
  }

  @override
  String get undoCheckin => '撤銷';

  @override
  String get timelineAttackRecord => '發作記錄';
}
