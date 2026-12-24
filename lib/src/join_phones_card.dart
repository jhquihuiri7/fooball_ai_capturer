/// Juntar los dos iPhone del soporte en la cancha, sin Mac (D-01). Son dos cosas y se hacen seguidas: el
/// secreto que comparten (acercándolos, o con un QR) y el emparejado de Wi-Fi Aware, que lo pide iOS.
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountMessage;
import 'package:football_ai_capture/src/cloud/cloud_page.dart' show CloudText;
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

/// Lo que falta para que este iPhone se enlace con el otro.
enum PhonesJoin {
  /// El nativo no ha contestado.
  unknown,

  /// Todo.
  apart,

  /// Solo el emparejado de iOS.
  half,
  joined,
}

/// [enrolled]: si este iPhone tiene el secreto. [paired]: con quién está emparejado en iOS, vacío si
/// con nadie. Los dos, `null` hasta que conteste el nativo.
PhonesJoin phonesJoin({required bool? enrolled, required String? paired, required LinkMode mode}) => switch (enrolled) {
  null => PhonesJoin.unknown,
  false => PhonesJoin.apart,
  // Por router o por cable no hace falta el emparejado de iOS.
  true when mode != LinkMode.aware => PhonesJoin.joined,
  true => switch (paired) {
    null => PhonesJoin.unknown,
    '' => PhonesJoin.half,
    _ => PhonesJoin.joined,
  },
};

class JoinPhonesCard extends StatelessWidget {
  const JoinPhonesCard({
    required this.state,
    required this.proximity,
    required this.onJoin,
    this.peer = '',
    this.busy = false,
    this.problem,
    this.onReverse,
    super.key,
  });

  final PhonesJoin state;

  /// Si este iPhone puede hacerlo acercándolo (UWB); si no, con el QR.
  final bool proximity;

  /// Lo que falte; con los dos ya juntos, otra vez entero.
  final VoidCallback onJoin;

  /// El nombre del otro, si iOS lo sabe.
  final String peer;
  final bool busy;
  final String? problem;

  /// El emparejado de iOS con el código en el otro lado, si no salió a la primera.
  final VoidCallback? onReverse;

  static const String _code = 'el de la izquierda enseña un código y se escribe en el de la derecha.';

  String get _text => switch (state) {
    PhonesJoin.unknown => 'Comprobando…',
    PhonesJoin.apart when proximity =>
      'Se hace una sola vez. Abre esta pantalla en los dos, elige el lado de cada uno y toca el botón en los dos. '
          'Acércalos hasta que vibren y confirma que enseñan el mismo número. Después, $_code',
    PhonesJoin.apart =>
      'Se hace una sola vez. Abre esta pantalla en los dos, elige el lado de cada uno y toca el botón en los dos: el '
          'de la izquierda enseña un QR y el de la derecha lo lee. Después, $_code',
    PhonesJoin.half => 'Falta un paso. Toca el botón en los dos: $_code',
    PhonesJoin.joined => 'Este iPhone ya conoce al otro${peer.isEmpty ? '' : ' ($peer)'}. No hay que repetirlo.',
  };

  @override
  Widget build(BuildContext context) => ZeroCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ZeroSectionHeader(
          'Los dos iPhone',
          trailing: switch (state) {
            PhonesJoin.unknown => null,
            PhonesJoin.joined => const ZeroChip.accent('JUNTOS'),
            _ => const ZeroChip.danger('SIN JUNTAR'),
          },
        ),
        CloudText(_text),
        if (problem case final String problem) ...<Widget>[
          const SizedBox(height: 14),
          AccountMessage(problem, bad: true),
        ],
        if (state != PhonesJoin.unknown) ...<Widget>[
          const SizedBox(height: 14),
          ZeroButton.secondary(
            label: busy
                ? 'Un momento…'
                : state == PhonesJoin.joined
                ? 'Cambiar de iPhone'
                : 'Juntar los dos iPhone',
            onPressed: busy ? null : onJoin,
          ),
        ],
        if (onReverse != null && !busy) ...<Widget>[
          const SizedBox(height: 8),
          ZeroButton.secondary(label: 'Probar al revés', onPressed: onReverse),
        ],
      ],
    ),
  );
}
