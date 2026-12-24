import 'package:flutter/widgets.dart';

import 'package:football_ai_capture/src/cloud/zero_cloud.dart';

/// Lo que comparten las pantallas que piden algo a la nube: «Un momento…» mientras contesta, y por
/// qué no pudo.
mixin CloudAction<T extends StatefulWidget> on State<T> {
  bool busy = false;
  CloudFailure? failure;

  /// Lo que contesta la nube, o `null` si falló o ya se cerró la pantalla. Con lo que no contesta
  /// nada, se mira [failure].
  Future<R?> ask<R>(Future<R> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      failure = null;
    });
    R? answer;
    CloudFailure? why;
    try {
      answer = await action();
    } on CloudFailure catch (e) {
      why = e;
    }
    if (!mounted) return null;
    setState(() {
      busy = false;
      failure = why;
    });
    return answer;
  }
}
