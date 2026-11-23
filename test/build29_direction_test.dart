// Build29 item 3: anatomical fast-phase direction presentation.
//
// The mapping was adjudicated on device 2026-11-23 (directed-
// gaze baseline matched the mirror audit's pre-registered
// prediction segment for segment). These tests pin the
// PRESENTATION contract:
//   * suspected records show the converted direction on the
//     waveform card and in the PDF line - horizontal flipped to
//     anatomy, vertical passed through;
//   * not-seen and insufficient records show NO direction
//     anywhere - including a qc=poor record whose stored raw
//     verdict says suspected (build26's invariant, now also on
//     the PDF path, which used to read tri_display raw);
//   * summaries written by older builds gain the direction from
//     their sidecar at READ time only - stored files are never
//     rewritten.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// --- synth fixtures (the build26 constructions, verbatim) ---

class Gauss {
  final math.Random _r;
  Gauss(this._r);
  double next() {
    final u1 = math.max(_r.nextDouble(), 1e-9);
    final u2 = _r.nextDouble();
    return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
  }
}

const double _lw = 0.12;

List<FrameLandmarks> synth({
  required double Function(double tSec) dispH,
  double durationSec = 30,
  double fps = 20,
  double sigmaUnits = 0.005,
  int seed = 7,
}) {
  final rnd = math.Random(seed);
  final g = Gauss(rnd);
  final frames = <FrameLandmarks>[];
  final n = (durationSec * fps).round();
  for (int i = 0; i < n; i++) {
    final t = i / fps;
    final dH = dispH(t);
    double nI() => g.next() * sigmaUnits * _lw;
    double nC() => g.next() * sigmaUnits * _lw * 0.5;
    frames.add(FrameLandmarks(
      tMs: (t * 1000).round(),
      irisL: Pt(0.36 + dH * _lw + nI(), 0.50 + nI()),
      irisR: Pt(0.66 + dH * _lw + nI(), 0.50 + nI()),
      canthusLi: Pt(0.30 + nC(), 0.50 + nC()),
      canthusLo: Pt(0.42 + nC(), 0.50 + nC()),
      canthusRi: Pt(0.60 + nC(), 0.50 + nC()),
      canthusRo: Pt(0.72 + nC(), 0.50 + nC()),
      confidence: 1.0,
    ));
  }
  return frames;
}

/// 2 Hz sawtooth: slow phase climbs, fast phase snaps back DOWN
/// the displacement axis - toward image LEFT.
double saw2(double t) {
  const period = 0.5, fastDur = 0.04;
  final ph = t % period;
  if (ph < period - fastDur) return -0.04 + 0.08 * ph / (period - fastDur);
  final k = (ph - (period - fastDur)) / fastDur;
  return 0.04 - 0.08 * k;
}

double stairs(double t) {
  if (t < 6) return 0.0;
  if (t < 12) return 0.22;
  if (t < 18) return -0.22;
  if (t < 24) return 0.0;
  return 0.22;
}

Future<S> _pumpS(WidgetTester tester, Locale locale) async {
  late S captured;
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    localizationsDelegates: S.localizationsDelegates,
    supportedLocales: S.supportedLocales,
    home: Builder(builder: (ctx) {
      captured = S.of(ctx);
      return const SizedBox.shrink();
    }),
  ));
  await tester.pump();
  return captured;
}

Future<void> _pumpCard(WidgetTester tester, CaptureAnalysis wave) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: S.localizationsDelegates,
    supportedLocales: S.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: WaveCard(wave: wave))),
  ));
  await tester.pump();
}

void main() {
  group('anatomicalFastPhaseDirections (pure mapping)', () {
    test('horizontal flips, vertical passes through, H first', () {
      expect(
          anatomicalFastPhaseDirections(dirHImage: 'left', dirVImage: 'down'),
          ['right', 'down']);
      expect(
          anatomicalFastPhaseDirections(dirHImage: 'right', dirVImage: 'up'),
          ['left', 'up']);
    });

    test('single-axis and absent cases', () {
      expect(anatomicalFastPhaseDirections(dirHImage: 'right'), ['left']);
      expect(anatomicalFastPhaseDirections(dirVImage: 'up'), ['up']);
      expect(anatomicalFastPhaseDirections(), isEmpty);
    });
  });

  group('presentation text', () {
    testWidgets('zh: label + anatomical words, axes joined', (tester) async {
      final s = await _pumpS(tester, const Locale('zh'));
      expect(fastPhaseDirectionText(s, ['right']), '快相方向: 向右');
      expect(fastPhaseDirectionText(s, ['right', 'down']), '快相方向: 向右 · 向下');
      expect(fastPhaseDirectionText(s, ['left', 'up']), '快相方向: 向左 · 向上');
    });

    testWidgets('en: label + words', (tester) async {
      final s = await _pumpS(tester, const Locale('en'));
      expect(fastPhaseDirectionText(s, ['left']), 'Fast-phase direction: Left');
      expect(fastPhaseDirectionText(s, ['right', 'up']),
          'Fast-phase direction: Right · Up');
    });
  });

  group('WaveCard', () {
    testWidgets('suspected: image-left fast phase reads 向右 (anatomical)',
        (tester) async {
      final a = analyzeCapture(synth(dispH: saw2),
          source: FrameSource.offlineFrames);
      expect(a.displayTri.name, 'suspectedNystagmus',
          reason: 'fixture must be a genuine suspected verdict');
      expect(a.result.horizontal.fastPhaseDirection, 'left',
          reason: 'saw2 fast phase is toward image left');
      await _pumpCard(tester, a);
      expect(find.text('快相方向: 向右'), findsOneWidget);
    });

    testWidgets('not seen: no direction line', (tester) async {
      final a = analyzeCapture(synth(dispH: stairs),
          source: FrameSource.offlineFrames);
      expect(a.displayTri.name, 'notSeen');
      await _pumpCard(tester, a);
      expect(find.textContaining('快相方向'), findsNothing);
    });

    testWidgets('qc=poor suspected: gated to insufficient, no direction',
        (tester) async {
      final a = analyzeCapture(synth(dispH: saw2),
          source: FrameSource.offlineFrames, captureQc: 'poor');
      expect(a.result.combined.name, 'suspectedNystagmus',
          reason: 'raw verdict stays suspected');
      expect(a.displayTri.name, 'insufficientQuality',
          reason: 'the gate owns the display');
      await _pumpCard(tester, a);
      expect(find.textContaining('快相方向'), findsNothing);
    });
  });

  group('reportWaveLine (PDF)', () {
    StoredAttack rec({
      String qc = 'good',
      Map<String, dynamic>? wave,
    }) =>
        StoredAttack(
          stamp: 1762900000000,
          startedAt: DateTime(2026, 11, 12, 7, 15),
          recordedSeconds: 24,
          mode: 'attack',
          recorderKey: 'self',
          qcCode: qc,
          waveSummary: wave ??
              const {
                'gate': 'ok',
                'tri_display': 'suspectedNystagmus',
                'beats_h': 18,
                'beats_v': 0,
                'fps': 20.0,
                'sigma_u_h': 0.011,
                'frames': 590,
                'dir_h_image': 'left',
                'dir_v_image': null,
              },
        );

    testWidgets('suspected: line gains the anatomical direction',
        (tester) async {
      final s = await _pumpS(tester, const Locale('zh'));
      final line = reportWaveLine(s, rec());
      expect(line, contains('快相方向: 向右'));
      expect(line, startsWith(s.triSuspected));
    });

    testWidgets('qc=poor with stored suspected: insufficient, no direction',
        (tester) async {
      final s = await _pumpS(tester, const Locale('zh'));
      final line = reportWaveLine(s, rec(qc: 'poor'));
      expect(line, startsWith(s.waveInsufficient));
      expect(line, isNot(contains('快相方向')));
    });

    testWidgets('not seen: no direction segment', (tester) async {
      final s = await _pumpS(tester, const Locale('zh'));
      final line = reportWaveLine(
          s,
          rec(wave: const {
            'gate': 'ok',
            'tri_display': 'notSeen',
            'beats_h': 0,
            'beats_v': 0,
            'fps': 20.0,
            'sigma_u_h': 0.011,
            'frames': 590,
            'dir_h_image': 'left',
          }));
      expect(line, startsWith(s.triNoneSeen));
      expect(line, isNot(contains('快相方向')));
    });
  });

  group('stored summaries: projections and read-time merge', () {
    test('meta record without dir keys gains them from the sidecar; '
        'the stored files are not rewritten', () async {
      final dir = await Directory.systemTemp.createTemp('b29dir');
      try {
        final r = StoredAttack(
          stamp: 1762900000000,
          startedAt: DateTime(2026, 11, 12, 7, 15),
          recordedSeconds: 24,
          mode: 'attack',
          recorderKey: 'self',
          qcCode: 'good',
          waveSummary: const {
            'gate': 'ok',
            'tri_display': 'suspectedNystagmus',
            'beats_h': 18,
          },
        );
        final metaFile = File('${dir.path}/${r.stamp}.meta.json');
        await metaFile.writeAsString(jsonEncode(r.toJson()));
        final metaBytes = await metaFile.readAsBytes();
        await File('${dir.path}/${r.stamp}.wave.json')
            .writeAsString(jsonEncode({
          'tri_display': 'suspectedNystagmus',
          'dir_h_image': 'right',
          'dir_v_image': 'down',
        }));
        final loaded = await loadAttacksFrom(dir);
        expect(loaded, hasLength(1));
        expect(loaded.single.waveSummary?['dir_h_image'], 'right');
        expect(loaded.single.waveSummary?['dir_v_image'], 'down');
        expect(await metaFile.readAsBytes(), metaBytes,
            reason: 'read-time merge must not rewrite stored files');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('orphan record: the sidecar projection carries the dir keys',
        () async {
      final dir = await Directory.systemTemp.createTemp('b29orphan');
      try {
        const stamp = 1762900000001;
        await File('${dir.path}/$stamp.mp4').writeAsBytes(const [0]);
        await File('${dir.path}/$stamp.gyro.json')
            .writeAsString(jsonEncode({'mode': 'attack', 'samples': []}));
        await File('${dir.path}/$stamp.wave.json')
            .writeAsString(jsonEncode({
          'gate': 'ok',
          'tri_display': 'suspectedNystagmus',
          'beats_h': 9,
          'dir_h_image': 'left',
          'dir_v_image': null,
        }));
        final loaded = await loadAttacksFrom(dir);
        expect(loaded, hasLength(1));
        expect(loaded.single.waveSummary?['dir_h_image'], 'left');
        expect(loaded.single.waveSummary?['dir_v_image'], isNull);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
