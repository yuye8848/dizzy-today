// Multi-cell debug via the detector's QA hook.
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:flutter_test/flutter_test.dart';
import 'iris_sweep_v3_test.dart' as sw;

void main() {
  test('debug cells', () {
    void cell(double spv, double f, double sg, double fps, int seed) {
      // ignore: avoid_print
      print('=== SPV$spv @${f}Hz sigma$sg fps$fps seed$seed ===');
      irisV3Debug = (line) => print('  $line');
      final r = analyzeIrisSeriesV3(sw.synth2(
          dispH: sw.sawtoothUnits(f, spv), fps: fps, sigmaUnits: sg, seed: seed));
      irisV3Debug = null;
      // ignore: avoid_print
      print('  VERDICT ${r.horizontal.triState} beats=${r.horizontal.beatCount}');
    }

    cell(40, 3.5, 0.01, 20, 7);
    cell(80, 5, 0.03, 30, 8);
    cell(10, 1, 0.03, 20, 7);
  });
}
