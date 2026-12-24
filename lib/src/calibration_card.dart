/// Calibrar las dos cámaras desde el propio iPhone, sin Mac y sin otro aparato para el mando (D-01).
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountMessage;
import 'package:football_ai_capture/src/cloud/cloud_page.dart' show CloudText;
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/generated/rig_api.g.dart';
import 'package:football_ai_capture/src/rig_calibration.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

/// Solo en el principal, con dos cámaras y antes de emitir.
class CalibrationCard extends StatefulWidget {
  const CalibrationCard({required this.linked, required this.lens, this.api, super.key});

  /// Si el otro iPhone está enlazado: sin él no hay nada que unir.
  final bool linked;

  /// La lente de los dos, en la escala de la app Cámara.
  final double lens;

  final RigHostApi? api;

  @override
  State<CalibrationCard> createState() => _CalibrationCardState();
}

class _CalibrationCardState extends State<CalibrationCard> {
  late final RigHostApi _api = widget.api ?? RigHostApi();
  late final Timer _refresh = Timer.periodic(statusRefreshInterval, (_) => unawaited(_look()));

  RigCalibration _now = const RigCalibration();

  /// Entre el toque y la primera noticia del nativo.
  bool _asking = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _refresh;
    unawaited(_look());
  }

  @override
  void dispose() {
    _refresh.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    try {
      final RigCalibration now = RigCalibration.fromJson(await _api.calibration());
      if (mounted) setState(() => _now = now);
    } on Exception {
      // El nativo no contestó: se queda como estaba.
    }
  }

  Future<void> _calibrate() async {
    setState(() {
      _asking = true;
      _problem = null;
    });
    String problem;
    try {
      final CameraFraming? answer = await _api.cameraOrder(
        CameraOrder(kind: 'calibrate', values: const <double>[], cut: false),
      );
      problem = answer?.error ?? 'espera a que las dos cámaras estén enlazadas';
    } on Exception {
      problem = 'la cámara no contesta';
    }
    await _look();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _problem = problem.isEmpty ? null : 'No se pudo empezar: $problem.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool running = _asking || _now.running;
    final String? text = _now.text;
    return ZeroCard(
      padding: ZeroMetrics.dataCardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ZeroSectionHeader(
            'Las dos cámaras',
            trailing: running
                ? const ZeroChip.mutedOnCard('CALIBRANDO')
                : _now.ready
                ? const ZeroChip.accent('LISTAS')
                : const ZeroChip.danger('SIN CALIBRAR'),
          ),
          if (text != null)
            CloudText(text)
          else ...<Widget>[
            const CloudText('Para que hagan una sola imagen hay que calibrarlas una vez:'),
            for (final String step in calibrationSteps(widget.lens)) ...<Widget>[
              const SizedBox(height: 8),
              CloudText(step),
            ],
          ],
          if (_now.step == CalibrationStep.done && _now.detail.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _now.detail,
              style: ZeroType.data(size: 11, weight: FontWeight.w400, color: ZeroColors.inkTertiary, height: 1.5),
            ),
          ],
          if (_problem case final String problem) ...<Widget>[
            const SizedBox(height: 14),
            AccountMessage(problem, bad: true),
          ],
          const SizedBox(height: 14),
          if (!widget.linked)
            const CloudText('Falta el otro iPhone: ábrele la cámara y espera a que se enlacen.')
          else
            ZeroButton.secondary(
              label: running
                  ? 'Un momento…'
                  : _now.savedAt == null
                  ? 'Calibrar'
                  : 'Calibrar otra vez',
              onPressed: running ? null : _calibrate,
            ),
        ],
      ),
    );
  }
}
