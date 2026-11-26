// Layout-overflow audit (block 4), 2026-11-12.
// Audit-only file: it does NOT assert "no overflow" and never fails a
// page for overflowing — it records, prints and keeps going so every
// page gets a row. Results are read from the printed AUDIT lines
// (flutter test prints them; the parent agent parses them).
//
// Conditions (per task): logical width 360 dp, textScaler 1.5x,
// locale zh (the app's primary locale; the long Chinese labels are
// what the task's part B reviews). No real device data exists in the
// test environment: path_provider / SharedPreferences have no plugin
// implementation here, so every store load fails and the pages fall
// back to their empty / demo state exactly as the code does on a
// fresh install; that state is recorded per test. Pages that need
// data get it from in-memory constructors (StoredAttack /
// analyzeCapture on synthetic frames); nothing is written to disk.
// Text metrics are the flutter_test default font (Ahem): each glyph
// is 1 em wide, so overflow amounts are indicative, not device-exact.
import 'dart:math' as math;

import 'package:dizzy_today/content.dart';
import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _pageW = 360.0;
const _pageH = 800.0;

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
        textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
      ),
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.5)),
        child: c!,
      ),
      home: Scaffold(body: child),
    );

/// A page that is itself a Scaffold must not be double-wrapped in a
/// second Scaffold body (harmless for layout, but the AppBar would sit
/// inside a body). Use this variant for full pages.
Widget _wrapPage(Widget page) => MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
        textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
      ),
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.5)),
        child: c!,
      ),
      home: page,
    );

class _Collector {
  final overflows = <String>{};
  final others = <String>{};
  FlutterExceptionHandler? _prev;

  void install() {
    _prev = FlutterError.onError;
    FlutterError.onError = (details) {
      final msg = details.exceptionAsString();
      final m = RegExp(r'overflowed by ([\d.]+) pixels on the (\w+)')
          .firstMatch(msg);
      if (m != null) {
        final full = details.toString();
        final lines = full.split('\n');
        var widgetInfo = '';
        for (var i = 0; i < lines.length; i++) {
          if (lines[i].contains('error-causing widget')) {
            widgetInfo = lines
                .skip(i)
                .take(4)
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .join(' ');
            break;
          }
        }
        overflows.add('${m.group(2)} ${m.group(1)}px :: $widgetInfo');
      } else {
        others.add(msg.split('\n').first);
      }
    };
  }

  void drain(WidgetTester tester) {
    dynamic ex;
    do {
      ex = tester.takeException();
      if (ex == null) break;
      final msg = ex.toString();
      final m =
          RegExp(r'overflowed by ([\d.]+) pixels on the (\w+)').firstMatch(msg);
      if (m != null) {
        overflows.add('${m.group(2)} ${m.group(1)}px :: ${msg.split('\n').first}');
      } else {
        others.add(msg.split('\n').first);
      }
    } while (true);
  }

  void restore() {
    FlutterError.onError = _prev;
  }
}

Future<void> _settle(WidgetTester tester, {int n = 16}) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _scrollThrough(WidgetTester tester, _Collector col) async {
  final scrollables = find.byType(Scrollable);
  if (scrollables.evaluate().isEmpty) return;
  for (var i = 0; i < 10; i++) {
    try {
      await tester.drag(scrollables.first, const Offset(0, -420));
    } catch (_) {
      break;
    }
    await _settle(tester, n: 2);
    col.drain(tester);
  }
  // Scroll back to the top so a later tap (if any) finds its target.
  for (var i = 0; i < 10; i++) {
    try {
      await tester.drag(scrollables.first, const Offset(0, 420));
    } catch (_) {
      break;
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
  await _settle(tester, n: 4);
}

/// Pump [page], settle, scroll through it, collect overflow errors,
/// print one machine-readable line, unmount (kills SOS's timer etc.).
Future<void> _auditPage(
  WidgetTester tester,
  String name,
  String dataState,
  Widget page, {
  bool scroll = true,
  bool isScaffoldPage = true,
  Future<void> Function(WidgetTester tester, _Collector col)? afterPump,
}) async {
  tester.view.physicalSize = const Size(_pageW, _pageH);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  localeNotifier.value = const Locale('zh');
  final col = _Collector();
  col.install();
  String? crash;
  try {
    await tester.pumpWidget(isScaffoldPage ? _wrapPage(page) : _wrap(page));
    await _settle(tester);
    col.drain(tester);
    if (afterPump != null) await afterPump(tester, col);
    if (scroll) await _scrollThrough(tester, col);
    col.drain(tester);
  } catch (e) {
    crash = e.toString().split('\n').first;
  } finally {
    col.restore();
  }
  // Unmount so periodic timers (SOS) do not fail the test teardown.
  try {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  } catch (_) {}
  debugPrint('AUDIT|$name|$dataState|overflow=${col.overflows.length}'
      '|other_errors=${col.others.length}'
      '|crash=${crash ?? 'none'}');
  for (final o in col.overflows) {
    debugPrint('AUDIT-OVERFLOW|$name|$o');
  }
  for (final o in col.others) {
    debugPrint('AUDIT-OTHER|$name|$o');
  }
}

// ---------- shared test data ----------

StoredAttack _stored({int severity = 5}) => StoredAttack(
      stamp: 1762900000000,
      startedAt: DateTime(2026, 11, 12, 7, 15),
      recordedSeconds: 30,
      mode: 'attack',
      recorderKey: 'family',
      durationKey: 'dur4',
      triggerKey: 'poorSleep',
      symptomKeys: const ['tinnitus', 'earFullness', 'nausea', 'headache'],
      severity: severity,
      qcCode: 'good',
      waveSummary: const {
        'gate': 'ok',
        'tri_display': 'suspectedNystagmus',
        'beats_h': 14,
        'beats_v': 2,
        'fps': 29.5,
        'sigma_u_h': 0.0112,
        'frames': 60,
      },
    );

/// 60 synthetic frames, 33 ms apart (~30 fps), smooth sinusoidal
/// horizontal iris motion — enough for analyzeCapture to produce a
/// real WaveCard (not the insufficient-data branch).
CaptureAnalysis _syntheticWave() {
  final frames = <FrameLandmarks>[];
  for (var i = 0; i < 60; i++) {
    final x = 0.5 + 0.03 * math.sin(i / 3.0);
    frames.add(FrameLandmarks(
      tMs: i * 33,
      irisL: Pt(x, 0.5),
      irisR: Pt(x, 0.5),
      canthusLi: const Pt(0.30, 0.5),
      canthusLo: const Pt(0.70, 0.5),
      canthusRi: const Pt(0.30, 0.5),
      canthusRo: const Pt(0.70, 0.5),
      confidence: 1.0,
    ));
  }
  return analyzeCapture(frames);
}

Future<void> _tapContinue(WidgetTester tester, _Collector col) async {
  await tester.tap(find.text('继续'));
  await _settle(tester);
  col.drain(tester);
}

void main() {
  testWidgets('audit onboarding guide (step 1)', (tester) async {
    await _auditPage(tester, 'onboarding_guide', '空/初始（第1页）',
        const Onboarding(), scroll: false);
  });

  testWidgets('audit onboarding notices (step 2)', (tester) async {
    await _auditPage(tester, 'onboarding_notices', '空/初始（第2页）',
        const Onboarding(), scroll: false,
        afterPump: (t, c) async => _tapContinue(t, c));
  });

  testWidgets('audit onboarding setup (step 3)', (tester) async {
    await _auditPage(tester, 'onboarding_setup', '空/初始（第3页）',
        const Onboarding(), scroll: false, afterPump: (t, c) async {
      await _tapContinue(t, c);
      await _tapContinue(t, c);
    });
  });

  testWidgets('audit home shell (tabs + home)', (tester) async {
    await _auditPage(tester, 'home_shell', '空（存储加载失败→打卡未填，今日三态按钮）',
        const HomeShell());
  });

  testWidgets('audit home mild-log bottom sheet', (tester) async {
    await _auditPage(tester, 'home_mild_sheet', '空（首页“有点晕”弹出的轻记录表）',
        const HomePage(), scroll: false, afterPump: (t, c) async {
      await t.tap(find.text('有点晕'));
      await _settle(t);
      c.drain(t);
    });
  });

  testWidgets('audit archive (empty)', (tester) async {
    // Build24 (item G): the demo-list fallback is gone - an empty
    // store renders the honest empty archive.
    await _auditPage(tester, 'archive', '空存储→空档案（build24 起无演示回退）',
        const ArchivePage());
  });

  testWidgets('audit attack detail (demo)', (tester) async {
    // The demo Attack is constructed inline now (kAttacks was
    // deleted with the fallback in build24); stored=null exercises
    // the detail page's labelled defensive branches.
    await _auditPage(tester, 'attack_detail_demo', '构造演示 Attack（stored=null）',
        AttackDetail(
            attack: const Attack('Oct 28, 09:12', 4, 'gettingUp', 'family', 'suspected')));
  });

  testWidgets('audit attack detail (stored, constructed)', (tester) async {
    await _auditPage(tester, 'attack_detail_stored',
        '构造数据（StoredAttack：严重度5、4症状、dur4、家人记录；.wave.json缺失→波形质量不足卡）',
        AttackDetail(attack: attackFromStored(_stored())));
  });

  testWidgets('audit doctor view (empty)', (tester) async {
    await _auditPage(tester, 'doctor_view', '空存储→真实计数 0、无列表（build24 起无演示回退）',
        const DoctorView());
  });

  testWidgets('audit pdf preview (empty)', (tester) async {
    await _auditPage(tester, 'pdf_preview', '空存储（无发作/打卡/笔记/DHI，空报告）',
        const PdfPreview());
  });

  testWidgets('audit SOS page', (tester) async {
    await _auditPage(tester, 'sos', '空（倒计时20:00初始态）', const SosPage(),
        scroll: false);
  });

  testWidgets('audit learn page', (tester) async {
    await _auditPage(tester, 'learn', '空（静态列表，7条）', const LearnPage());
  });

  testWidgets('audit tips page', (tester) async {
    await _auditPage(tester, 'tips', '有数据（content.dart tips 全量90条）',
        const TipsPage());
  });

  testWidgets('audit rehab page + article', (tester) async {
    await _auditPage(tester, 'rehab', '有数据（rehabArticles 12篇列表）',
        const RehabPage());
    await _auditPage(tester, 'rehab_article', '有数据（rehabArticles[0]，4段正文）',
        ArticlePage(article: rehabArticles.first));
  });

  testWidgets('audit DHI page (unanswered)', (tester) async {
    await _auditPage(tester, 'dhi_unanswered', '空（25题未答，历史为空）',
        const DhiPage());
  });

  testWidgets('audit DHI page (with history)', (tester) async {
    dhiResults.insert(
        0, (at: DateTime(2026, 11, 11, 9, 0), total: 42, answers: List.filled(25, 2)));
    try {
      await _auditPage(tester, 'dhi_history',
          '有数据（内存历史1条，总分42；25题未答）', const DhiPage());
    } finally {
      dhiResults.clear();
    }
  });

  testWidgets('audit notes page (empty)', (tester) async {
    await _auditPage(tester, 'notes_empty', '空存储（无笔记）', const NotesPage());
  });

  testWidgets('audit note editor', (tester) async {
    await _auditPage(tester, 'note_editor', '空（新建笔记，标题+正文空字段）',
        const NoteEditorPage(), scroll: false);
  });

  testWidgets('audit settings page', (tester) async {
    await _auditPage(tester, 'settings', '空（静态6条设置项）', const SettingsPage());
  });

  testWidgets('audit saved page + WaveCard (synthetic wave)', (tester) async {
    await _auditPage(tester, 'saved_page',
        '构造数据（StoredAttack严重度5 + 60帧合成波形，tri门控通过/疑似眼震）',
        SavedPage(
            summary: '已录制 30 秒 · 120 个陀螺仪样本',
            wave: _syntheticWave(),
            record: _stored()));
  });

  testWidgets('audit WaveCard (insufficient data)', (tester) async {
    await _auditPage(tester, 'wavecard_insufficient',
        '构造数据（analyzeCapture([])，insufficientData分支）',
        WaveCard(wave: analyzeCapture(const [])),
        isScaffoldPage: false);
  });

  testWidgets('audit WaveCard (synthetic wave, gated verdict)', (tester) async {
    await _auditPage(tester, 'wavecard_synthetic',
        '构造数据（60帧合成波形，门控通过）',
        WaveCard(wave: _syntheticWave()),
        isScaffoldPage: false);
  });

  testWidgets('audit record page (attack)', (tester) async {
    await _auditPage(tester, 'record_attack',
        '空（测试环境无相机→模拟预览文案，未开始录制）', const RecordPage(),
        scroll: false);
  });

  testWidgets('audit record page (baseline)', (tester) async {
    await _auditPage(tester, 'record_baseline',
        '空（测试环境无相机→模拟预览文案，基线模式）',
        const RecordPage(mode: 'baseline'), scroll: false);
  });

  testWidgets('audit backfill page', (tester) async {
    await _auditPage(tester, 'backfill',
        '构造数据（draft=StoredAttack严重度5；选项未选）',
        BackfillPage(
            summary: '已录制 30 秒 · 120 个陀螺仪样本', draft: _stored()));
  });

  testWidgets('audit baseline done page', (tester) async {
    await _auditPage(tester, 'baseline_done', '空（summary为一段长文案）',
        const BaselineDonePage(summary: '已录制 30 秒 · 120 个陀螺仪样本 · 质量一般'));
  });

  testWidgets('audit baseline done page (save failed, build24)', (tester) async {
    await _auditPage(tester, 'baseline_done_failed',
        '保存失败阻断态（saved=false，重试回调恒失败）',
        BaselineDonePage(
            summary: '已录制 30 秒 · 120 个陀螺仪样本',
            saved: false,
            onRetrySave: () async => false));
  });

  testWidgets('audit baseline detail page', (tester) async {
    await _auditPage(
        tester,
        'baseline_detail',
        '构造（真实基线记录、无视频文件→videoMissing 分支＋波形加载态）',
        BaselineDetailPage(
            baseline: StoredAttack(
                stamp: 1762900700000,
                startedAt: DateTime.fromMillisecondsSinceEpoch(1762900700000),
                recordedSeconds: 30,
                mode: 'baseline',
                recorderKey: 'self',
                qcCode: 'good')));
  });
}
