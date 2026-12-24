/// Zero Nube desde la app: de qué organización es quien entró (ADR 0038 de football-ai).
///
/// Las pantallas hablan con [ZeroCloud]; quien sale a internet es [HttpZeroCloud]. Un error trae un
/// código para la app y una frase en español para la persona, escrita por la nube.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:football_ai_capture/src/cloud/broadcast.dart';
import 'package:football_ai_capture/src/cloud/channel.dart';
import 'package:football_ai_capture/src/cloud/cloud_failure.dart';
import 'package:football_ai_capture/src/cloud/org_brand.dart';
import 'package:football_ai_capture/src/cloud/people.dart';
import 'package:football_ai_capture/src/constants.dart';

export 'package:football_ai_capture/src/cloud/broadcast.dart';
export 'package:football_ai_capture/src/cloud/channel.dart';
export 'package:football_ai_capture/src/cloud/cloud_failure.dart';
export 'package:football_ai_capture/src/cloud/org_brand.dart';
export 'package:football_ai_capture/src/cloud/people.dart';

/// Un cliente de Zero: un club, una liga.
class Org {
  const Org({required this.id, required this.name, required this.isOwner, this.brand = const OrgBrand()});

  factory Org.fromJson(Object? json) => switch (json) {
    {'id': final String id, 'name': final String name, 'role': final String role} => Org(
      id: id,
      name: name,
      isOwner: role == 'owner',
      brand: OrgBrand.fromJson(json['brand']),
    ),
    _ => throw const CloudFailure.unexpected(),
  };

  final String id;
  final String name;

  /// El dueño conecta los canales e invita a gente. El operador transmite.
  final bool isOwner;

  /// Con qué se pinta el gráfico de sus partidos.
  final OrgBrand brand;

  Org withBrand(OrgBrand brand) => Org(id: id, name: name, isOwner: isOwner, brand: brand);

  String get role => roleName(isOwner: isOwner);

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'role': isOwner ? 'owner' : 'operator',
    'brand': brand.toJson(),
  };
}

/// Todos los métodos lanzan [CloudFailure], y ninguna otra cosa.
abstract interface class ZeroCloud {
  /// Las organizaciones de quien entró.
  Future<List<Org>> orgs();

  /// Entra en una con el enlace que le mandaron.
  Future<Org> acceptInvitation(String link);

  /// Crea la suya: una por cuenta.
  Future<Org> createOrg(String name);

  /// Le cambia el nombre a [org]. Solo el dueño.
  Future<Org> renameOrg(String org, String name);

  /// Borra lo que la nube guarda de quien llama. Va antes de borrar la cuenta.
  Future<void> forgetMe();

  /// El logo de la organización [org], un PNG.
  Future<List<int>> logo(String org);

  /// Cambia sus colores, en ARGB; sin el primero, vuelven los de Zero. Solo el dueño.
  Future<OrgBrand> setColours(String org, int? primary, int? accent);

  /// Cambia su logo por un PNG ya preparado (`prepareLogo`), o lo quita. Solo el dueño.
  Future<OrgBrand> setLogo(String org, List<int>? png);

  /// Quién está en la organización [org].
  Future<List<Person>> people(String org);

  Future<void> changeRole(String org, String uid, {required bool owner});

  /// Un dueño saca a cualquiera; un operador, solo a sí mismo. Siempre queda un dueño.
  Future<void> removePerson(String org, String uid);

  /// Las que nadie aceptó todavía. Las ve y las hace el dueño.
  Future<List<Invitation>> invitations(String org);

  /// Vale siete días y solo para ese correo. La nube no lo manda: el enlace lo comparte quien invita.
  Future<Invitation> invite(String org, String email, {required bool owner});

  Future<void> cancelInvitation(String org, String invitation);

  /// Los canales de la organización [org]. Los conecta y los quita el dueño.
  Future<List<Channel>> channels(String org);

  Future<Channel> connectChannel(String org, ChannelPlatform platform, String name, ChannelTarget target);

  /// Las plataformas que se conectan con la cuenta del canal, sin clave que copiar.
  Future<Set<ChannelPlatform>> accountPlatforms(String org);

  /// La página donde el dueño del canal da el permiso. Vale una vez, y diez minutos.
  Future<String> startAccount(String org, ChannelPlatform platform);

  /// Cambia por el permiso lo que trajo la vuelta. El permiso se queda en la nube.
  Future<List<Channel>> finishAccount(String org, String state, String code);

  /// Cambia la clave: en TikTok es otra en cada directo.
  Future<Channel> changeTarget(String org, String channel, ChannelTarget target);

  /// Saluda a la plataforma con la clave guardada, sin abrir ningún directo.
  Future<ProbeResult> tryChannel(String org, String channel);

  Future<void> disconnectChannel(String org, String channel);

  /// Las transmisiones de la organización, la más nueva primero.
  Future<List<Broadcast>> broadcasts(String org);

  Future<Broadcast> createBroadcast(String org, BroadcastPlan plan);

  /// Enciende su servidor. Repetirlo no enciende otro.
  Future<Broadcast> prepare(String org, String broadcast);

  Future<Broadcast> broadcast(String org, String broadcast);

  /// El acceso a su servidor: el mismo JSON que lleva el QR Soporte, para guardarlo tal cual.
  Future<String> access(String org, String broadcast);

  /// Otro servidor en lugar del que dejó de contestar. El acceso que ya tienen los iPhone sigue valiendo.
  Future<Broadcast> replaceServer(String org, String broadcast);

  /// Termina el partido, o cancela lo que se estaba preparando.
  Future<Broadcast> finish(String org, String broadcast);

  /// Una dirección que baja el partido entero, durante una hora y sin iniciar sesión.
  Future<String> recordingLink(String org, String broadcast);

  /// Solo un borrador.
  Future<void> deleteBroadcast(String org, String broadcast);

  Future<CloudUsage> usage(String org);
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
  Future<List<Org>> orgs() => _list('/v1/orgs', Org.fromJson);

  @override
  Future<Org> acceptInvitation(String link) async =>
      Org.fromJson(await _ask('POST', '/v1/invitations/accept', <String, Object?>{'code': link.trim()}));

  @override
  Future<Org> createOrg(String name) async =>
      Org.fromJson(await _ask('POST', '/v1/orgs', <String, Object?>{'name': name.trim()}));

  @override
  Future<Org> renameOrg(String org, String name) async =>
      Org.fromJson(await _ask('PATCH', '/v1/orgs/$org', <String, Object?>{'name': name.trim()}));

  @override
  Future<void> forgetMe() => _ask('DELETE', '/v1/me');

  static String _role(bool owner) => owner ? 'owner' : 'operator';

  @override
  Future<List<int>> logo(String org) => _bytes('GET', '/v1/orgs/$org/brand/logo');

  @override
  Future<OrgBrand> setColours(String org, int? primary, int? accent) async => OrgBrand.fromJson(
    await _ask('PUT', '/v1/orgs/$org/brand', <String, Object?>{
      'primary': OrgBrand.hex(primary),
      'accent': OrgBrand.hex(accent),
    }),
  );

  @override
  Future<OrgBrand> setLogo(String org, List<int>? png) async =>
      OrgBrand.fromJson(await _ask(png == null ? 'DELETE' : 'PUT', '/v1/orgs/$org/brand/logo', png));

  @override
  Future<List<Person>> people(String org) => _list('/v1/orgs/$org/members', Person.fromJson);

  @override
  Future<void> changeRole(String org, String uid, {required bool owner}) =>
      _ask('PATCH', '/v1/orgs/$org/members/$uid', <String, Object?>{'role': _role(owner)});

  @override
  Future<void> removePerson(String org, String uid) => _ask('DELETE', '/v1/orgs/$org/members/$uid');

  @override
  Future<List<Invitation>> invitations(String org) => _list('/v1/orgs/$org/invitations', Invitation.fromJson);

  @override
  Future<Invitation> invite(String org, String email, {required bool owner}) async => Invitation.fromJson(
    await _ask('POST', '/v1/orgs/$org/invitations', <String, Object?>{'email': email.trim(), 'role': _role(owner)}),
  );

  @override
  Future<void> cancelInvitation(String org, String invitation) =>
      _ask('DELETE', '/v1/orgs/$org/invitations/$invitation');

  @override
  Future<List<Channel>> channels(String org) => _list('/v1/orgs/$org/channels', Channel.fromJson);

  @override
  Future<Channel> connectChannel(String org, ChannelPlatform platform, String name, ChannelTarget target) async =>
      Channel.fromJson(
        await _ask('POST', '/v1/orgs/$org/channels', <String, Object?>{
          'platform': platform.name,
          'name': name.trim(),
          ...target.toJson(),
        }),
      );

  @override
  Future<Set<ChannelPlatform>> accountPlatforms(String org) async =>
      switch (await _ask('GET', '/v1/orgs/$org/channels/accounts')) {
        {'platforms': final List<Object?> found} => <ChannelPlatform>{
          for (final ChannelPlatform platform in ChannelPlatform.values)
            if (found.contains(platform.name)) platform,
        },
        _ => throw const CloudFailure.unexpected(),
      };

  @override
  Future<String> startAccount(String org, ChannelPlatform platform) async =>
      switch (await _ask('POST', '/v1/orgs/$org/channels/accounts', <String, Object?>{'platform': platform.name})) {
        {'url': final String url} => url,
        _ => throw const CloudFailure.unexpected(),
      };

  @override
  Future<List<Channel>> finishAccount(String org, String state, String code) async =>
      _each(
        await _ask('POST', '/v1/orgs/$org/channels/accounts/finish', <String, Object?>{'state': state, 'code': code}),
        Channel.fromJson,
      );

  @override
  Future<Channel> changeTarget(String org, String channel, ChannelTarget target) async =>
      Channel.fromJson(await _ask('PUT', '/v1/orgs/$org/channels/$channel/target', target.toJson()));

  @override
  Future<ProbeResult> tryChannel(String org, String channel) async =>
      ProbeResult.fromJson(await _ask('POST', '/v1/orgs/$org/channels/$channel/probe'));

  @override
  Future<void> disconnectChannel(String org, String channel) => _ask('DELETE', '/v1/orgs/$org/channels/$channel');

  static String _of(String org, [String? broadcast]) =>
      '/v1/orgs/$org/broadcasts${broadcast == null ? '' : '/$broadcast'}';

  @override
  Future<List<Broadcast>> broadcasts(String org) => _list(_of(org), Broadcast.fromJson);

  @override
  Future<Broadcast> createBroadcast(String org, BroadcastPlan plan) async =>
      Broadcast.fromJson(await _ask('POST', _of(org), plan.toJson()));

  @override
  Future<Broadcast> prepare(String org, String broadcast) async =>
      Broadcast.fromJson(_json(await _bytes('POST', '${_of(org, broadcast)}/prepare', null, cloudPrepareTimeout)));

  @override
  Future<Broadcast> broadcast(String org, String broadcast) async =>
      Broadcast.fromJson(await _ask('GET', _of(org, broadcast)));

  @override
  Future<String> access(String org, String broadcast) async =>
      jsonEncode(await _ask('GET', '${_of(org, broadcast)}/access'));

  @override
  Future<Broadcast> replaceServer(String org, String broadcast) async =>
      Broadcast.fromJson(await _ask('POST', '${_of(org, broadcast)}/replace'));

  @override
  Future<Broadcast> finish(String org, String broadcast) async =>
      Broadcast.fromJson(await _ask('POST', '${_of(org, broadcast)}/finish'));

  @override
  Future<String> recordingLink(String org, String broadcast) async =>
      switch (await _ask('GET', '${_of(org, broadcast)}/recording')) {
        {'url': final String url} => url,
        _ => throw const CloudFailure.unexpected(),
      };

  @override
  Future<void> deleteBroadcast(String org, String broadcast) => _ask('DELETE', _of(org, broadcast));

  @override
  Future<CloudUsage> usage(String org) async => CloudUsage.fromJson(await _ask('GET', '/v1/orgs/$org/usage'));

  Future<List<T>> _list<T>(String path, T Function(Object?) read) async => _each(await _ask('GET', path), read);

  static List<T> _each<T>(Object? json, T Function(Object?) read) => switch (json) {
    final List<Object?> found => found.map(read).toList(),
    _ => throw const CloudFailure.unexpected(),
  };

  /// [body] es un objeto para mandar en JSON, o los bytes de un PNG.
  Future<Object?> _ask(String method, String path, [Object? body]) async =>
      _json(await _bytes(method, path, body));

  static Object? _json(List<int> bytes) {
    try {
      return bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const CloudFailure.unexpected();
    }
  }

  Future<List<int>> _bytes(
    String method,
    String path, [
    Object? body,
    Duration timeout = cloudRequestTimeout,
  ]) async {
    try {
      return await _send(method, path, body, await _token(fresh: false), timeout);
    } on CloudFailure catch (e) {
      if (!_worthFreshToken.contains(e.code)) rethrow;
    }
    return _send(method, path, body, await _token(fresh: true), timeout);
  }

  Future<List<int>> _send(String method, String path, Object? body, String token, Duration timeout) async {
    HttpClientRequest? open;
    Future<(int, List<int>)> exchange() async {
      final HttpClientRequest request = open = await _client.openUrl(method, _base.resolve(path));
      request
        // El permiso no viaja a ninguna otra dirección.
        ..followRedirects = false
        ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body is List<int>) {
        request.headers.contentType = ContentType('image', 'png');
        request.add(body);
      } else if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final HttpClientResponse response = await request.close();
      return (response.statusCode, <int>[for (final List<int> part in await response.toList()) ...part]);
    }

    final int status;
    final List<int> found;
    try {
      (status, found) = await exchange().timeout(timeout);
    } on TimeoutException {
      open?.abort();
      throw const CloudFailure.offline();
    } on IOException {
      throw const CloudFailure.offline();
    }
    if (status == HttpStatus.ok || status == HttpStatus.created || status == HttpStatus.noContent) {
      return found;
    }
    throw switch (_json(found)) {
      {'code': final String code, 'detail': final String detail} => CloudFailure(code, detail),
      _ => const CloudFailure.unexpected(),
    };
  }
}
