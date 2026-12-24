import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/rig_calibration.dart';

void main() {
  RigCalibration de(String json) => RigCalibration.fromJson(json);
  final DateTime cuando = DateTime(2026, 12, 24, 9, 5);
  final int ms = cuando.millisecondsSinceEpoch;

  test('sin calibrar nunca no hay frase: mandan los pasos', () {
    final RigCalibration c = de('{}');
    expect((c.step, c.text, c.ready, c.running), (CalibrationStep.idle, null, false, false));
  });

  test('calibrada otro día: dice cuándo', () {
    final RigCalibration c = de('{"saved_ms":$ms}');
    expect(c.ready, isTrue);
    expect(c.text, startsWith('Calibradas el 24/12 a las 9:05.'));
  });

  test('mientras va, ni está lista ni se puede pedir otra', () {
    for (final String paso in <String>['photos', 'uploading', 'solving']) {
      final RigCalibration c = de('{"state":"$paso","detail":"x","saved_ms":$ms}');
      expect((c.running, c.ready), (true, false), reason: paso);
      expect(c.text, isNotEmpty);
    }
  });

  test('si no sale, dice por qué y que sigue la de antes, si la había', () {
    const String fallo = '"state":"failed","detail":"sin internet"';
    expect(de('{$fallo}').text, 'No salió: sin internet.');
    final RigCalibration c = de('{$fallo,"saved_ms":$ms}');
    expect(c.text, 'No salió: sin internet. Sigue la del 24/12 a las 9:05.');
    expect(c.ready, isFalse);
    const String pocos = '"state":"failed","detail":"no se pudo calibrar: 13 puntos en común"';
    expect(de('{$pocos}').text, 'No salió: 13 puntos en común.');
  });

  test('al acabar bien queda lista', () {
    final RigCalibration c = de('{"state":"done","detail":"67 puntos","saved_ms":$ms}');
    expect((c.ready, c.detail), (true, '67 puntos'));
  });

  test('un paso que esta versión no conoce no la rompe', () {
    expect(de('{"state":"otro"}').step, CalibrationStep.idle);
  });

  test('el ángulo solo se pide con la lente principal', () {
    expect(calibrationSteps(1).first, contains('55°'));
    expect(calibrationSteps(0.5).first, isNot(contains('°')));
  });
}
