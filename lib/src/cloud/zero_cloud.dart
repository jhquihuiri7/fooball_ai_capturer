/// Zero Nube desde la app: de qué organización es quien entró (ADR 0038 de football-ai).
///
/// Las pantallas hablan con [ZeroCloud]; quien sale a internet es [HttpZeroCloud]. Un error trae un
/// código para la app y una frase en español para la persona, escrita por la nube.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:football_ai_capture/src/constants.dart';

/// Un cliente de Zero: un club, una liga.
class Org {
  const Org({required this.id, required this.name, required this.isOwner});

  factory Org.fromJson(Object? json) => switch (json) {
    {'id': final String id, 'name': final String name, 'role': final String role} => Org(
      id: id,
      name: name,
      isOwner: role == 'owner',
    ),
    _ => throw const CloudFailure.unexpected(),
  };

  final String id;
  final String name;

  /// El dueño conecta los canales e invita a gente. El operador transmite.
  final bool isOwner;

  String get role => isOwner ? 'Dueño' : 'Operador';

  Map<String, Object?> toJson() => <String, Object?>{'id': id, 'name': name, 'role': isOwner ? 'owner' : 'operator'};
}

class CloudFailure implements Exception {
  const CloudFailure(this.code, this.message);

  const CloudFailure.offline()
    : this('offline', 'No hay conexión con Zero. Revisa internet y vuelve a intentarlo.');

  const CloudFailure.signedOut() : this('session_required', 'Inicia sesión para continuar.');

  const CloudFailure.unexpected()
    : this('unexpected', 'Zero no contestó bien. Prueba otra vez en unos minutos.');

  /// Para que decida la app.
  final String code;

  /// Para quien la usa.
  final String message;

  @override
  String toString() => 'CloudFailure($code)';
}

/// Todos los métodos lanzan [CloudFailure], y ninguna otra cosa.
abstract interface class ZeroCloud {
  /// Las organizaciones de quien entró.
  Future<List<Org>> orgs();

  /// Entra en una con el enlace que le mandaron.
  Future<Org> acceptInvitation(String link);

  /// Crea la suya. En el piloto hace falta el permiso de Zero.
  Future<Org> createOrg(String name);

  /// Borra lo que la nube guarda de quien llama. Va antes de borrar la cuenta.
  Future<void> forgetMe();
}

/// El permiso de la sesión; con [fresh], uno recién hecho. Lanza [CloudFailure].
typedef CloudToken = Future<String> Function({required bool fresh});

class HttpZeroCloud implements ZeroCloud {
  HttpZeroCloud(this._base, this._token);

  final Uri _base;
  final CloudToken _token;
  final HttpClient _client = HttpClient();

  /// Con estos, un permiso nuevo puede bastar: caducó, o es de antes de confirmar el correo.
  static const Set<String> _worthFreshToken = <String>{'session_required', 'email_not_verified'};

  @override
  Future<List<Org>> orgs() async => switch (await _ask('GET', '/v1/orgs')) {
    final List<Object?> found => found.map(Org.fromJson).toList(),
    _ => throw const CloudFailure.unexpected(),
  };

  @override
  Future<Org> acceptInvitation(String link) async =>
      Org.fromJson(await _ask('POST', '/v1/invitations/accept', <String, Object?>{'code': link.trim()}));

  @override
  Future<Org> createOrg(String name) async =>
      Org.fromJson(await _ask('POST', '/v1/orgs', <String, Object?>{'name': name.trim()}));

  @override
  Future<void> forgetMe() => _ask('DELETE', '/v1/me');

  Future<Object?> _ask(String method, String path, [Map<String, Object?>? body]) async {
    try {
      return await _send(method, path, body, await _token(fresh: false));
    } on CloudFailure catch (e) {
      if (!_worthFreshToken.contains(e.code)) rethrow;
    }
    return _send(method, path, body, await _token(fresh: true));
  }

  Future<Object?> _send(String method, String path, Map<String, Object?>? body, String token) async {
    HttpClientRequest? open;
    Future<(int, String)> exchange() async {
      final HttpClientRequest request = open = await _client.openUrl(method, _base.resolve(path));
      request
        // El permiso no viaja a ninguna otra dirección.
        ..followRedirects = false
        ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final HttpClientResponse response = await request.close();
      return (response.statusCode, await response.transform(utf8.decoder).join());
    }

    final Object? json;
    final int status;
    try {
      final (int code, String text) = await exchange().timeout(cloudRequestTimeout);
      status = code;
      json = text.isEmpty ? null : jsonDecode(text);
    } on TimeoutException {
      open?.abort();
      throw const CloudFailure.offline();
    } on IOException {
      throw const CloudFailure.offline();
    } on FormatException {
      throw const CloudFailure.unexpected();
    }
    if (status == HttpStatus.ok || status == HttpStatus.created || status == HttpStatus.noContent) {
      return json;
    }
    throw switch (json) {
      {'code': final String code, 'detail': final String detail} => CloudFailure(code, detail),
      _ => const CloudFailure.unexpected(),
    };
  }
}
