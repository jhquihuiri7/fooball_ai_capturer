import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/server/api_server.dart';
import 'package:football_ai_capture/src/server/match_engine.dart' show OrderError;
import 'package:football_ai_capture/src/tunnel/tunnel_v1.dart';
import 'package:football_ai_capture/src/tunnel/vps_tunnel.dart';

import 'fake_hub.dart';

const Map<String, Object?> _hello = <String, Object?>{
  'rig_id': 'rig_norte_01',
  'match_id': 'm_1',
  'role': 'master',
  'side': 'left',
  'device_id': 'iphone-izq',
  'term': 1,
  'app_version': 'zero',
  'boot': 'k3v9q2m7x1',
  'rev': 0,
  'calib': <String, Object?>{'rig': null, 'pitch': null, 'band_left': null, 'band_right': null},
};

void main() {
  late FakeHub hub;
  final List<VpsTunnel> abiertos = <VpsTunnel>[];

  setUp(() async => hub = await FakeHub.start());
  tearDown(() async {
    for (final VpsTunnel t in abiertos) {
      t.close();
    }
    abiertos.clear();
    await hub.close();
  });

  VpsTunnel tunel({
    Future<CommandReply> Function(ApiRequest)? onCommand,
    void Function(String, Map<String, Object?>)? onMessage,
    Duration silence = const Duration(seconds: 10),
  }) {
    final VpsTunnel t = VpsTunnel(
      url: hub.url,
      token: 'token.secreto',
      role: TunnelSender.master,
      hello: () => _hello,
      rigMs: () => 5400001,
      state: () => <String, Object?>{'rev': 7},
      onCommand: onCommand,
      onMessage: onMessage,
      retryUnit: const Duration(milliseconds: 5),
      silence: silence,
    );
    abiertos.add(t);
    return t..open();
  }

  test('saluda, espera el welcome y manda el partido; el token va en la cabecera y con compresión', () async {
    final VpsTunnel t = tunel();
    final HubPeer p = await hub.next();
    final TunnelMessage saludo = await p.next('hello');
    expect(saludo.data, _hello);
    expect(p.authorization, 'Bearer token.secreto');
    expect(p.extensions, contains('permessage-deflate'));
    expect(t.isUp, isFalse, reason: 'hasta el welcome no vale');

    p.send('welcome', <String, Object?>{'role': 'master', 'term': 4}, replyTo: saludo.id);
    expect((await p.next('state')).data, <String, Object?>{'rev': 7});
    expect(t.isUp, isTrue);
    expect(t.hubTerm, 4);
  });

  test('contesta a cada ping con su pong', () async {
    tunel();
    final HubPeer p = await hub.welcome();
    final String id = p.send('ping', const <String, Object?>{});
    expect((await p.next('pong')).replyTo, id);
  });

  test('una orden se atiende y el partido nuevo sale antes que la respuesta', () async {
    late ApiRequest vista;
    tunel(
      onCommand: (ApiRequest r) async {
        vista = r;
        return CommandReply(<String, Object?>{'rev': 8}, ApiResponse.json(<String, Object?>{'rev': 8}));
      },
    );
    final HubPeer p = await hub.welcome();
    await p.next('state');
    final String id = p.send('command', <String, Object?>{
      'method': 'POST',
      'path': '/api/v1/match/goal',
      'headers': <String, Object?>{'x-zero-device': 'Panel'},
      'principal': 'operator',
      'body': <String, Object?>{'team': 'home', 'delta': 1, 'expect': 0},
    });
    final TunnelMessage primero = await p.next();
    final TunnelMessage segundo = await p.next();
    expect(primero.type, 'state');
    expect(primero.data['rev'], 8);
    expect(segundo.type, 'response');
    expect(segundo.replyTo, id);
    expect(segundo.data['status'], 200);
    expect(vista.principal, ApiPrincipal.operator);
    expect(vista.path, '/api/v1/match/goal');
  });

  test('si el maestro falla con una orden, contesta 500 y el túnel sigue', () async {
    final VpsTunnel t = tunel(onCommand: (_) async => throw StateError('roto'));
    final HubPeer p = await hub.welcome();
    await p.next('state');
    p.send('command', <String, Object?>{
      'method': 'GET',
      'path': '/api/v1/match',
      'headers': <String, Object?>{},
      'principal': 'operator',
      'body': null,
    });
    expect((await p.next('response')).data['status'], 500);
    expect(t.isUp, isTrue);
  });

  test('un mensaje que no se entiende se contesta con error, y lo demás llega', () async {
    final List<String> vistos = <String>[];
    tunel(onMessage: (String tipo, _) => vistos.add(tipo));
    final HubPeer p = await hub.welcome();
    await p.next('state');
    p.raw('{"v":1,"type":"publisher","id":"h:9","data":{}}');
    final TunnelMessage e = await p.next('error');
    expect(e.data['code'], 'unknown_type');
    expect(e.replyTo, 'h:9');
    p
      ..send('subscribe', <String, Object?>{'thumbs': <Object?>[]})
      ..send('ping', const <String, Object?>{});
    await p.next('pong');
    expect(vistos, <String>['subscribe']);
  });

  test('el relé: sin túnel es 503; con él, vale la respuesta del VPS', () async {
    final VpsTunnel t = tunel();
    await expectLater(t.relay('start'), throwsA(isA<OrderError>().having((OrderError e) => e.status, 'status', 503)));
    final HubPeer p = await hub.welcome();
    // El partido sale al recibir el welcome: desde aquí el túnel está arriba.
    await p.next('state');
    final Future<void> bien = t.relay('start');
    final TunnelMessage orden = await p.next('relay_command');
    expect(orden.data, <String, Object?>{'action': 'start'});
    p.respond(orden.id, 200, const <String, Object?>{});
    await bien;

    final Future<void> mal = t.relay('stop');
    p.respond((await p.next('relay_command')).id, 409, const <String, Object?>{'detail': 'sin destinos'});
    await expectLater(
      mal,
      throwsA(
        isA<OrderError>()
            .having((OrderError e) => e.status, 'status', 409)
            .having((OrderError e) => e.message, 'message', 'sin destinos'),
      ),
    );

    final Future<void> cortada = t.relay('stop');
    await p.next('relay_command');
    unawaited(p.close(1001));
    await expectLater(cortada, throwsA(isA<OrderError>().having((OrderError e) => e.status, 'status', 503)));
  });

  test('tras un corte vuelve solo y manda el partido vigente', () async {
    final VpsTunnel t = tunel();
    final HubPeer uno = await hub.welcome();
    unawaited(uno.close(1001));
    final HubPeer dos = await hub.welcome();
    await dos.next('state');
    expect(t.isUp, isTrue);
  });

  test('si el VPS calla, la conexión se da por muerta y se abre otra', () async {
    tunel(silence: const Duration(milliseconds: 80));
    await hub.welcome();
    await hub.welcome();
  });

  for (final int codigo in <int>[
    TunnelClose.token,
    TunnelClose.scope,
    TunnelClose.term,
    TunnelClose.matchClosed,
  ]) {
    test('tras un $codigo no insiste', () async {
      final VpsTunnel t = tunel();
      final HubPeer p = await hub.next();
      await p.next('hello');
      await p.close(codigo, codigo == TunnelClose.term ? termReason(6) : null);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(t.phase, TunnelPhase.rejected);
      expect(t.rejectedBy, codigo);
      expect(hub.connections, 1);
      if (codigo == TunnelClose.term) {
        expect(t.hubTerm, 6);
      }
    });
  }

  test('un 401 al abrir es un token que no vale; un 503 se reintenta', () async {
    hub.refuse = <int>[HttpStatus.serviceUnavailable, HttpStatus.unauthorized];
    final VpsTunnel t = tunel();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(hub.refuse, isEmpty);
    expect(t.rejectedBy, TunnelClose.token);
  });

  test('cerrado, no vuelve', () async {
    final VpsTunnel t = tunel();
    await hub.welcome();
    t.close();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(hub.connections, 1);
    expect(t.phase, TunnelPhase.off);
  });

  test('lo que el v1 no admite no sale, y se anota sin el contenido', () async {
    final VpsTunnel t = tunel();
    final HubPeer p = await hub.welcome();
    await p.next('state');
    t.sendState(<String, Object?>{'scopes': <String>['match'], 'secreto': 'clave-larga'});
    p.send('ping', const <String, Object?>{});
    expect((await p.next()).type, 'pong');
    expect(t.lastError, contains('data.scopes'));
    expect(t.lastError, isNot(contains('clave-larga')));
    expect(jsonEncode(t.lastError), isNot(contains('token.secreto')));
  });
}
