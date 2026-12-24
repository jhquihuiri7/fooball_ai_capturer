import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/server/master_host.dart';
import 'package:football_ai_capture/src/server/replica.dart';
import 'package:football_ai_capture/src/tunnel/rig_tunnel.dart';
import 'package:football_ai_capture/src/tunnel/tunnel_v1.dart';
import 'package:football_ai_capture/src/tunnel/vps_tunnel.dart';
import 'package:football_ai_capture/src/vps_pairing.dart';

import 'fake_hub.dart';

/// Un QR Soporte bueno, de los casos compartidos con RigCore.
VpsPairing _pairing() {
  final Map<String, Object?> doc =
      jsonDecode(File('ios/ZeroKit/Tests/RigCoreTests/Fixtures/vps_pairing_cases.json').readAsStringSync())
          as Map<String, Object?>;
  final Map<String, Object?> bueno = (doc['cases']! as List<Object?>).cast<Map<String, Object?>>().firstWhere(
    (Map<String, Object?> c) => (c['expected']! as Map<String, Object?>).containsKey('ok'),
  );
  return VpsPairing.parse(bueno['qr']! as String);
}

void main() {
  late Directory dir;
  late FakeHub hub;
  late MasterHost host;
  RigTunnel? tunnel;
  bool esclavo = false;
  bool enlace = true;
  bool emite = false;
  StateReplica? pizarra;
  final List<String> llegadas = <String>[];

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('ios65');
    hub = await FakeHub.start();
    esclavo = false;
    enlace = true;
    emite = false;
    pizarra = null;
    llegadas.clear();
    host = MasterHost(
      directory: dir,
      controlSecret: (_) async => 'secreto-derivado-de-prueba-0123456789',
      announceMatch: (_) async {},
      peerAddress: () async => '',
      operatorPin: () async => '',
      addresses: () async => <String>[],
      port: 0,
      replicaSink: (String j) async => tunnel?.sendReplica(j),
    );
  });
  tearDown(() async {
    tunnel?.dispose();
    tunnel = null;
    await host.stepDown();
    await hub.close();
    dir.deleteSync(recursive: true);
  });

  RigTunnel abre({VpsPairing? Function()? pairing, Duration lostAfter = serverLostAfter}) => tunnel = RigTunnel(
    host: host,
    camera: CameraRole.left,
    isSlave: () => esclavo,
    linkUp: () => enlace,
    term: () => 0,
    time: (nowMs: () => 5000, refresh: () async {}),
    pairing: () async => (pairing ?? _pairing)(),
    deviceId: () async => 'z-prueba',
    replica: () => pizarra,
    onReplica: llegadas.add,
    telemetry: () => <String, Object?>{'battery_pct': 80},
    emitting: () => emite,
    connect: (_, Map<String, String> h) => WebSocket.connect('${hub.url}', headers: h),
    retryUnit: const Duration(milliseconds: 5),
    lostAfter: lostAfter,
  );

  test('el maestro se presenta, atiende al panel remoto y sabe del relé', () async {
    final RigTunnel t = abre();
    await host.becomeMaster('m_1');
    final HubPeer p = await hub.welcome();
    expect(p.hello['role'], 'master');
    expect(p.hello['match_id'], 'm_1');
    expect(p.hello['term'], 1, reason: 'el que arranca solo aún no negoció');
    expect(p.hello['device_id'], 'z-prueba');
    expect(p.authorization, 'Bearer ${_pairing().rigKey}');
    expect((await p.next('state')).data['can_stream'], isFalse);
    expect(t.reading?.$1, 'conectado');

    p.send('relay_state', <String, Object?>{'streaming': true, 'can_stream': true, 'destinations': <Object?>[]});
    final TunnelMessage conRele = await p.next('state');
    expect((conRele.data['streaming'], conRele.data['can_stream']), (true, true));

    final String id = p.send('command', <String, Object?>{
      'method': 'POST',
      'path': '/api/v1/match/goal',
      'headers': <String, Object?>{'content-type': 'application/json'},
      'principal': 'operator',
      'body': <String, Object?>{'team': 'home', 'delta': 1, 'expect': 0},
    });
    final TunnelMessage r = await p.next('response');
    expect((r.replyTo, r.data['status']), (id, 200));
    expect(host.engine!.homeGoals, 1);

    // Un gol puesto en la LAN llega solo al VPS.
    host.engine!.apply('match/goal', <String, Object?>{'team': 'away', 'delta': 1, 'expect': 0});
    expect(((await p.next('state')).data['away']! as Map<String, Object?>)['goals'], 1);
  });

  group('EMITIR y la salida al aire (NUBE-21)', () {
    Map<String, Object?> rele({required bool alAire}) =>
        <String, Object?>{'streaming': alAire, 'can_stream': true, 'destinations': <Object?>[]};

    test('EMITIR lo pone al aire en cuanto el VPS dice que tiene relé, y PARAR lo quita', () async {
      final RigTunnel t = abre();
      await host.becomeMaster('m_1');
      final HubPeer p = await hub.welcome();
      emite = true;
      t.update();
      p.send('relay_state', rele(alAire: false));
      TunnelMessage orden = await p.next('relay_command');
      expect(orden.data['action'], 'start');

      // Si el VPS no puede, se repite solo.
      p.respond(orden.id, 503, <String, Object?>{'status': 503, 'detail': 'el relé no corre'});
      orden = await p.next('relay_command');
      expect(orden.data['action'], 'start');
      p
        ..send('relay_state', rele(alAire: true))
        ..respond(orden.id, 200, rele(alAire: true))
        // Alguien lo quita desde un mando: así se queda. Lo siguiente es el PARAR.
        ..send('relay_state', rele(alAire: false));
      await Future<void>.delayed(tunnelTelemetryInterval * 1.5);
      emite = false;
      t.update();
      expect((await p.next('relay_command')).data['action'], 'stop');
    });

    test('un PARAR sin respuesta se repite: si no, la tarjeta de espera seguiría al aire', () async {
      final RigTunnel t = abre();
      await host.becomeMaster('m_1');
      final HubPeer p = await hub.welcome();
      p.send('relay_state', rele(alAire: true));
      await p.next('state');
      emite = true;
      t.update();
      p.respond((await p.next('relay_command')).id, 200, rele(alAire: true));
      await Future<void>.delayed(tunnelTelemetryInterval * 1.5);
      emite = false;
      t.update();
      for (final int status in <int>[503, 200]) {
        final TunnelMessage orden = await p.next('relay_command');
        expect(orden.data['action'], 'stop');
        p.respond(orden.id, status, rele(alAire: false));
      }
    });

    test('PARAR lo quita antes de cortar el programa, y no lo pide otra vez', () async {
      final RigTunnel t = abre();
      await host.becomeMaster('m_1');
      final HubPeer p = await hub.welcome();
      p.send('relay_state', rele(alAire: true));
      await p.next('state');
      emite = true;
      t.update();
      p.respond((await p.next('relay_command')).id, 200, rele(alAire: true));
      await Future<void>.delayed(tunnelTelemetryInterval * 1.5);

      final Future<void> fuera = t.goOffAir();
      final TunnelMessage orden = await p.next('relay_command');
      expect(orden.data['action'], 'stop');
      p.respond(orden.id, 200, rele(alAire: false));
      await fuera;
      emite = false;
      t.update();
      // Lo siguiente que pide es el EMITIR de después.
      emite = true;
      t.update();
      expect((await p.next('relay_command')).data['action'], 'start');
    });

    test('sin internet, PARAR no espera: la orden sale cuando vuelve', () async {
      final RigTunnel t = abre();
      await host.becomeMaster('m_1');
      await t.goOffAir().timeout(const Duration(milliseconds: 200));
      final HubPeer p = await hub.welcome();
      p.send('relay_state', rele(alAire: true));
      expect((await p.next('relay_command')).data['action'], 'stop');
    });

    test('dice cómo va cada canal, y sin el VPS no enseña un «Al aire» viejo', () async {
      final RigTunnel t = abre();
      Future<void> hasta(bool Function() listo) async {
        final Completer<void> hecho = Completer<void>();
        void mira() => listo() && !hecho.isCompleted ? hecho.complete() : null;
        t.addListener(mira);
        await hecho.future.timeout(FakeHub.patience);
        t.removeListener(mira);
      }

      await host.becomeMaster('m_1');
      final HubPeer p = await hub.welcome();
      final Future<void> llega = hasta(() => t.channels.isNotEmpty);
      p.send('relay_state', <String, Object?>{
        ...rele(alAire: true),
        'destinations': <Object?>[
          <String, Object?>{
            'name': 'youtube',
            'label': 'rtmps://a.rtmps.youtube.com/live2/****',
            'on_air': true,
            'status': 'emitiendo',
          },
        ],
      });
      await llega;
      expect((t.channels.single.title, t.channels.single.text), ('YouTube', 'Al aire'));
      final Future<void> seVa = hasta(() => t.channels.isEmpty);
      await p.close();
      await seVa;
    });

    test('un esclavo que toma el relevo no vuelve a poner al aire lo que se quitó', () async {
      final RigTunnel t = abre();
      emite = true; // el esclavo también graba su parte
      t.update();
      await host.becomeMaster('m_1');
      final HubPeer p = await hub.welcome();
      p.send('relay_state', rele(alAire: false));
      await Future<void>.delayed(tunnelTelemetryInterval * 1.5);
      emite = false;
      t.update();
      expect((await p.next('relay_command')).data['action'], 'stop');
    });
  });

  test('con el túnel, el QR Mando lleva también la dirección del VPS; sin él, no', () async {
    abre();
    await host.becomeMaster('m_1');
    expect(await host.pairingText(), isNull, reason: 'sin LAN ni VPS no hay por dónde entrar');
    final HubPeer p = await hub.welcome();
    await p.next('state');
    expect(await host.pairingText(), contains(_pairing().domain));
  });

  test('manda la pizarra con el contrato del VPS, y la telemetría cada segundo', () async {
    abre();
    await host.becomeMaster('m_1');
    final HubPeer p = await hub.welcome();
    await p.next('state');
    await host.sendReplica();
    final TunnelMessage r = await p.next('replica');
    expect(r.data['match_id'], 'm_1');
    expect(r.data.containsKey('version'), isFalse);
    final TunnelMessage m = await p.next('telemetry');
    expect(m.data['snapshot'], <String, Object?>{'battery_pct': 80, 'side': 'left', 'role': 'master'});
  });

  test('al dejar de dirigir se cierra, y el relé ya no contesta', () async {
    final RigTunnel t = abre();
    await host.becomeMaster('m_1');
    final HubPeer p = await hub.welcome();
    await p.next('state');
    await host.stepDown();
    expect(t.tunnel, isNull);
    expect(host.vpsUrl, isNull);
    expect(t.reading, isNull);
  });

  test('un rato sin servidor es que se perdió; si contesta para decir que no, no', () async {
    const Duration rato = Duration(milliseconds: 400);
    final RigTunnel t = abre(lostAfter: rato);
    await host.becomeMaster('m_1');
    final HubPeer p = await hub.welcome();
    await p.next('state');
    await Future<void>.delayed(rato * 1.5);
    expect(t.serverLost, isFalse, reason: 'conectado');

    hub.refuse = List<int>.filled(500, 503, growable: true);
    await p.close(1001);
    await Future<void>.delayed(rato * 0.5);
    expect(t.serverLost, isFalse, reason: 'acaba de caer');
    await Future<void>.delayed(rato);
    expect(t.serverLost, isTrue);

    hub.refuse = <int>[];
    final HubPeer otra = await hub.welcome();
    await otra.next('state');
    expect(t.serverLost, isFalse);
    await otra.close(TunnelClose.token);
    await Future<void>.delayed(rato * 1.5);
    expect(t.tunnel!.phase, TunnelPhase.rejected);
    expect(t.serverLost, isFalse);
  });

  test('sin QR Soporte no se llama a nadie y se dice', () async {
    final RigTunnel t = abre(pairing: () => null);
    await host.becomeMaster('m_1');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(hub.connections, 0);
    expect(t.reading?.$1, contains('solo se graba en este iPhone'));
  });

  group('el esclavo', () {
    Future<StateReplica> replica() async {
      await host.becomeMaster('m_1');
      final StateReplica r = StateReplica.fromEngine(
        host.engine!,
        term: 3,
        seq: 5,
        rigMs: 4000,
        clockDomain: 'soporte1',
      );
      await host.stepDown();
      return r;
    }

    test('abre el suyo al conocer el partido y guarda la pizarra que manda el VPS', () async {
      final StateReplica r = await replica();
      final RigTunnel t = abre();
      esclavo = true;
      t.update();
      expect(t.tunnel, isNull, reason: 'todavía no sabe qué partido es');
      pizarra = r;
      t.update();
      final HubPeer p = await hub.welcome();
      expect((p.hello['role'], p.hello['match_id'], p.hello['term']), ('slave', 'm_1', 3));

      p.send('replica', <String, Object?>{
        ...r.toJson()..remove('version'),
        'seq': 6,
        'director': <String, Object?>{},
        'ads': <String, Object?>{},
        'ai': false,
      });
      p.send('ping', const <String, Object?>{});
      await p.next('pong');
      expect(StateReplica.decode(llegadas.single)!.fresherThan(r), isTrue);
    });

    test('avisa solo si el maestro falta en el enlace Y en el VPS', () async {
      pizarra = await replica();
      esclavo = true;
      final RigTunnel t = abre()..update();
      final HubPeer p = await hub.welcome();
      Future<void> dice(String estado, int ms) async {
        p.send('master_status', <String, Object?>{'state': estado, 'term': 3, 'device_id': 'otro', 'for_ms': ms});
        p.send('ping', const <String, Object?>{});
        await p.next('pong');
      }

      await dice('lost', 60000);
      expect(t.masterLost, isFalse, reason: 'el enlace sigue arriba');
      enlace = false;
      t.update();
      expect(t.masterLost, isFalse, reason: 'acaba de caer');
      await Future<void>.delayed(masterLostLinkDown + const Duration(milliseconds: 100));
      expect(t.masterLost, isTrue);
      await dice('up', 0);
      expect(t.masterLost, isFalse, reason: 'el VPS lo sigue oyendo: solo falló el enlace');
      await dice('lost', 60000);
      t.tunnel!.close();
      expect(t.masterLost, isFalse, reason: 'sin túnel, el aislado puede ser este');
      expect(t.tunnel!.phase, TunnelPhase.off);
    });
  });
}
