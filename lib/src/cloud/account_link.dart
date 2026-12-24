/// Conectar un canal con la cuenta de la plataforma, sin clave que copiar (C-03, ADR 0040 de football-ai).
///
/// Por aquí pasa un código que vale una vez y que solo la nube puede cambiar por el permiso. El permiso
/// no llega nunca al iPhone.
library;

import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/constants.dart';

/// Abre la página de la plataforma y da la dirección con la que vuelve, o vacía si la cerraron.
typedef OpenSignIn = Future<String> Function(String url, String scheme);

/// Los canales que quedaron conectados: ninguno si la persona lo dejó. Lanza [CloudFailure].
Future<List<Channel>> linkAccount(ZeroCloud cloud, String org, ChannelPlatform platform, OpenSignIn open) async {
  final String page = await cloud.startAccount(org, platform);
  final String back;
  try {
    back = await open(page, signInScheme);
  } on Exception {
    throw const CloudFailure('sign_in', 'No se pudo abrir la página. Prueba otra vez.');
  }
  final Map<String, String> said = Uri.tryParse(back)?.queryParameters ?? const <String, String>{};
  if (said case {'state': final String state, 'code': final String code}) {
    return cloud.finishAccount(org, state, code);
  }
  // Cerró la página, o dijo que no.
  if (back.isEmpty || said['error'] == 'access_denied') return const <Channel>[];
  throw CloudFailure('sign_in', '${platform.label} no dejó conectar el canal. Prueba otra vez.');
}
