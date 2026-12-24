/// Cómo va la calibración de las dos cámaras, para quien está junto al soporte (D-01).
library;

import 'dart:convert';

enum CalibrationStep { idle, photos, uploading, solving, done, failed }

class RigCalibration {
  const RigCalibration({this.step = CalibrationStep.idle, this.detail = '', this.savedAt});

  /// `{"state", "detail", "saved_ms"}`, tal como lo dice el nativo (`RigHostApi.calibration`).
  factory RigCalibration.fromJson(String json) {
    final Map<String, Object?> o = jsonDecode(json) as Map<String, Object?>;
    final Object? ms = o['saved_ms'];
    return RigCalibration(
      step: CalibrationStep.values.asNameMap()[o['state']] ?? CalibrationStep.idle,
      detail: o['detail'] as String? ?? '',
      savedAt: ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null,
    );
  }

  final CalibrationStep step;

  /// Lo que añade el nativo: los puntos y el error si salió, o por qué no salió.
  final String detail;

  /// De cuándo es la que se usa con la lente abierta, o `null` si nunca se calibró con ella.
  final DateTime? savedAt;

  bool get running => switch (step) {
    CalibrationStep.photos || CalibrationStep.uploading || CalibrationStep.solving => true,
    _ => false,
  };

  /// Si las dos cámaras hacen una sola imagen tal como están.
  bool get ready => !running && step != CalibrationStep.failed && savedAt != null;

  /// En una frase, o `null` si no se ha calibrado nunca: entonces manda [calibrationSteps].
  String? get text => switch (step) {
    CalibrationStep.photos => 'Haciendo las fotos. No toques el soporte.',
    CalibrationStep.uploading => 'Subiendo las fotos.',
    CalibrationStep.solving => 'Calculando cómo se unen. Falta poco.',
    CalibrationStep.done => 'Las dos cámaras ya hacen una sola imagen. Sirve mientras un iPhone no se mueva respecto al otro.',
    CalibrationStep.failed =>
      // El nativo ya empieza por «no se pudo calibrar: », que aquí diría lo mismo dos veces.
      'No salió: ${detail.replaceFirst('no se pudo calibrar: ', '')}.'
          '${savedAt == null ? '' : ' Sigue la del ${_when(savedAt!)}.'}',
    CalibrationStep.idle when savedAt != null =>
      'Calibradas el ${_when(savedAt!)}. Sirve mientras un iPhone no se mueva respecto al otro.',
    CalibrationStep.idle => null,
  };

  static String _when(DateTime d) =>
      '${d.day}/${d.month} a las ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
}

/// Lo que hay que hacer antes de calibrar. El ángulo es el de la lente principal: a 0,5× se solapan
/// con cualquiera de los que da el soporte.
List<String> calibrationSteps(double lens) => <String>[
  '1. Fija los dos iPhone al soporte${lens == 1 ? ', a unos 55° entre ellos' : ''}. Desde ahí, ninguno puede moverse '
      'respecto al otro.',
  '2. Apúntalos a la cancha. En el centro tiene que verse algo lejano y con detalle: gradas, vallas o árboles.',
  '3. Que no haya nadie a menos de 20 metros. Tarda un minuto, y los dos necesitan internet.',
  'Se puede hacer con el trípode bajo, antes de subirlo.',
];
