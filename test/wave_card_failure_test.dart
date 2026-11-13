// Build17 (appendix 3): the waveform card must distinguish
// "analysis FAILED" from "quality too low". Through build16 the
// sidecar's extract block was written but never read, so a failed
// or killed offline analysis rendered as a quality verdict over
// all-zero statistics and the real reason (extract.error) was
// invisible to the user. These tests pin the three card states:
// failed (reason shown verbatim, zero-stats line suppressed),
// no-face (frames extracted, none usable - its own sentence),
// and the unchanged normal rendering.
import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpCard(WidgetTester tester, WaveCard card) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: S.localizationsDelegates,
    supportedLocales: S.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: card)),
  ));
  await tester.pump();
}

void main() {
  group('parseWaveExtract', () {
    test('build16 sidecar shape (extracted, no extracted_count)', () {
      final info = parseWaveExtract({
        'extract': {
          'ok': false,
          'error': 'too_few_frames',
          'extracted': 0,
          'duration_ms': 0,
          'sample_fps': 0,
          'frames_used': 0,
        },
      });
      expect(info, isNotNull);
      expect(info!.failed, isTrue);
      expect(info.error, 'too_few_frames');
      expect(info.extractedCount, 0);
      expect(info.framesUsed, 0);
    });

    test('build17 shape: ok with zero usable frames = no-face', () {
      final info = parseWaveExtract({
        'extract': {'ok': true, 'extracted_count': 300, 'frames_used': 0},
      });
      expect(info!.failed, isFalse);
      expect(info.noFaceFrames, isTrue);
      expect(info.extractedCount, 300);
    });

    test('healthy block: neither failed nor no-face', () {
      final info = parseWaveExtract({
        'extract': {'ok': true, 'extracted_count': 300, 'frames_used': 287},
      });
      expect(info!.failed, isFalse);
      expect(info.noFaceFrames, isFalse);
    });

    test('no extract block (live-stream record) parses to null', () {
      expect(parseWaveExtract({'series': []}), isNull);
    });
  });

  group('WaveCard states', () {
    testWidgets('failed analysis: reason shown, zero stats hidden',
        (tester) async {
      await pumpCard(
        tester,
        WaveCard(
          wave: analyzeCapture(const []),
          extract: const WaveExtractInfo(
            ok: false,
            error: 'timeout: stage=infer done=30 total=300 limit_ms=180000',
          ),
        ),
      );
      expect(find.textContaining('分析失败'), findsOneWidget);
      expect(
          find.textContaining('timeout: stage=infer'), findsOneWidget);
      // The all-zero statistics line must NOT dress the failure
      // up as a measured quality verdict.
      expect(find.textContaining('节拍'), findsNothing);
      expect(find.textContaining('录制质量不足'), findsNothing);
    });

    testWidgets('no-face: extracted count sentence, no zero stats',
        (tester) async {
      await pumpCard(
        tester,
        WaveCard(
          wave: analyzeCapture(const []),
          extract: const WaveExtractInfo(
              ok: true, extractedCount: 300, framesUsed: 0),
        ),
      );
      expect(find.textContaining('已提取 300 帧'), findsOneWidget);
      expect(find.textContaining('节拍'), findsNothing);
      expect(find.textContaining('分析失败'), findsNothing);
    });

    testWidgets('no extract info: legacy rendering unchanged',
        (tester) async {
      await pumpCard(tester, WaveCard(wave: analyzeCapture(const [])));
      // Stats line present in the normal branch.
      expect(find.textContaining('节拍'), findsOneWidget);
      expect(find.textContaining('分析失败'), findsNothing);
    });
  });
}
