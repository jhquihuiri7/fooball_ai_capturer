/// El servidor del partido dejó de contestar: pedir otro sin salir de donde se está (ADR 0038 §2 de
/// football-ai). El nuevo lleva el mismo nombre y las mismas claves, así que los iPhone vuelven solos.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountMessage;
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart' show CloudText;
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

class ServerLostCard extends StatefulWidget {
  const ServerLostCard({required this.replace, super.key});

  /// Lanza [CloudFailure] si la nube no quiere: el servidor sí contesta, o no hay internet.
  final Future<void> Function() replace;

  @override
  State<ServerLostCard> createState() => _ServerLostCardState();
}

class _ServerLostCardState extends State<ServerLostCard> with CloudAction<ServerLostCard> {
  /// Ya se pidió. Pasado un rato, si sigue aquí es que el nuevo tampoco contesta.
  Timer? _asked;

  bool get _waiting => _asked?.isActive ?? false;

  Future<void> _replace() async {
    await ask(widget.replace);
    if (!mounted || failure != null) return;
    setState(() => _asked = Timer(serverReplaceWait, () => setState(() {})));
  }

  @override
  void dispose() {
    _asked?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ZeroCard(
    border: ZeroColors.alarm,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const ZeroSectionHeader('El servidor no contesta'),
        CloudText(
          _waiting
              ? 'Encendiendo otro. Suele tardar unos dos minutos. No toques nada: los iPhone y los canales vuelven '
                    'solos.'
              : 'Lleva más de dos minutos callado y el partido no sale. Si este iPhone tiene internet, enciende otro: '
                    'tarda unos dos minutos.',
        ),
        if (failure case final CloudFailure problem) ...<Widget>[
          const SizedBox(height: 14),
          AccountMessage(problem.message, bad: true),
        ],
        if (!_waiting) ...<Widget>[
          const SizedBox(height: 14),
          ZeroButton.secondary(
            label: busy ? 'Un momento…' : 'Encender otro servidor',
            onPressed: busy ? null : _replace,
          ),
        ],
      ],
    ),
  );
}
