/// El cliente de Zero Nube contra una nube de mentira en el propio test.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/event_kind.dart';

typedef Answer = (int status, Object? body);

/// Contesta lo que se le dice, en orden, y apunta lo que le piden.
class FakeCloudServer {
  FakeCloudServer._(this._server, this.answers) {
    _server.listen((HttpRequest request) async {
      final String text = await utf8.decodeStream(request);
      asked.add('${request.method} ${request.uri.path} ${request.headers.value('authorization')} $text'.trim());
      final (int status, Object? body) = answers.removeAt(0);
      request.response.statusCode = status;
      if (status == HttpStatus.found) request.response.headers.set('location', '/otro-sitio');
      request.response.write(body is String ? body : jsonEncode(body));
      await request.response.close();
    });
  }

  static Future<FakeCloudServer> start(List<Answer> answers) async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    return FakeCloudServer._(server, answers);
  }

  final HttpServer _server;
  final List<Answer> answers;
  final List<String> asked = <String>[];

  ZeroCloud client() => HttpZeroCloud(
    Uri.parse('http://127.0.0.1:${_server.port}'),
    ({required bool fresh}) async => fresh ? 'nuevo' : 'permiso',
  );
}

Matcher falla(String code, [String? message]) => throwsA(
  isA<CloudFailure>()
      .having((CloudFailure e) => e.code, 'code', code)
      .having((CloudFailure e) => e.message, 'message', message ?? isNotEmpty),
);

const Map<String, Object?> liga = <String, Object?>{'id': 'a1', 'name': 'Liga', 'role': 'owner'};
Map<String, Object?> problema(String code) => <String, Object?>{'code': code, 'detail': 'La frase de la nube.'};

void main() {
  test('pide las organizaciones con el permiso de la sesión', () async {
    final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[
      (200, <Object?>[liga, <String, Object?>{'id': 'b2', 'name': 'Club', 'role': 'operator', 'nuevo': 1}]),
    ]);
    final List<Org> orgs = await nube.client().orgs();
    expect(orgs.map((Org o) => '${o.id} ${o.name} ${o.role}'), <String>['a1 Liga Dueño', 'b2 Club Operador']);
    expect(nube.asked, <String>['GET /v1/orgs Bearer permiso']);
  });

  test('manda lo que se escribió, sin espacios alrededor', () async {
    const List<Answer> contesta = <Answer>[(200, liga), (201, liga), (200, liga), (204, '')];
    final FakeCloudServer nube = await FakeCloudServer.start(contesta.toList());
    final ZeroCloud cliente = nube.client();
    await cliente.acceptInvitation(' https://zero.ejemplo/invitacion#x ');
    await cliente.createOrg(' Liga ');
    await cliente.renameOrg('a1', ' Liga ');
    await cliente.forgetMe();
    expect(nube.asked, <String>[
      'POST /v1/invitations/accept Bearer permiso {"code":"https://zero.ejemplo/invitacion#x"}',
      'POST /v1/orgs Bearer permiso {"name":"Liga"}',
      'PATCH /v1/orgs/a1 Bearer permiso {"name":"Liga"}',
      'DELETE /v1/me Bearer permiso',
    ]);
  });

  test('los colores vienen con la organización, y el logo se baja tal cual', () async {
    final Map<String, Object?> marca = <String, Object?>{
      'primary': '#0a1f5c',
      'accent': null,
      'logo': '00112233445566aa',
    };
    final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[
      (200, <Object?>[<String, Object?>{...liga, 'brand': marca}, liga]),
      (200, 'PNG'),
      (404, problema('not_found')),
    ]);
    final ZeroCloud cliente = nube.client();
    final List<Org> orgs = await cliente.orgs();
    expect(orgs.first.brand, const OrgBrand(primary: 0xFF0A1F5C, logo: '00112233445566aa'));
    expect(orgs.first.toJson()['brand'], marca, reason: 'se guarda para abrir sin internet');
    expect(orgs.last.brand, const OrgBrand(), reason: 'una nube que aún no la tiene');
    expect(await cliente.logo('a1'), utf8.encode('PNG'));
    await expectLater(cliente.logo('a1'), falla('not_found'));
    expect(nube.asked.last, 'GET /v1/orgs/a1/brand/logo Bearer permiso');
  });

  test('manda los colores en su formato y el logo sin tocarlo', () async {
    final Map<String, Object?> puesta = <String, Object?>{'primary': '#0a1f5c', 'accent': null, 'logo': null};
    final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[(200, puesta), (200, puesta), (200, puesta)]);
    final ZeroCloud cliente = nube.client();
    expect((await cliente.setColours('a1', 0xFF0A1F5C, null)).primary, 0xFF0A1F5C);
    await cliente.setLogo('a1', utf8.encode('PNG'));
    await cliente.setLogo('a1', null);
    expect(nube.asked, <String>[
      'PUT /v1/orgs/a1/brand Bearer permiso {"primary":"#0a1f5c","accent":null}',
      'PUT /v1/orgs/a1/brand/logo Bearer permiso PNG',
      'DELETE /v1/orgs/a1/brand/logo Bearer permiso',
    ]);
  });

  for (final String code in <String>['session_required', 'email_not_verified']) {
    test('con $code prueba una vez más con un permiso nuevo', () async {
      final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[
        (401, problema(code)),
        (200, <Object?>[liga]),
        (401, problema(code)),
        (401, problema(code)),
      ]);
      final ZeroCloud cliente = nube.client();
      expect(await cliente.orgs(), hasLength(1));
      expect(nube.asked, <String>['GET /v1/orgs Bearer permiso', 'GET /v1/orgs Bearer nuevo']);
      await expectLater(cliente.orgs(), falla(code));
      expect(nube.answers, isEmpty, reason: 'no insiste más');
    });
  }

  test('los canales: verlos, probarlos y quitarlos', () async {
    const Map<String, Object?> tiktok = <String, Object?>{
      'id': 'c1',
      'platform': 'tiktok',
      'name': 'TikTok de la liga',
      'host': 'push.ejemplo',
      'changed_at': '2026-12-24T04:00:00.123456Z',
    };
    final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[
      (200, <Object?>[tiktok, <String, Object?>{...tiktok, 'platform': 'una-nueva'}]),
      (200, <String, Object?>{'result': 'accepted', 'detail': 'Bien.'}),
      (200, <String, Object?>{'result': 'rejected', 'detail': 'Mal.'}),
      (204, ''),
      (200, <Object?>[<String, Object?>{...tiktok, 'changed_at': 'ayer'}]),
    ]);
    final ZeroCloud cliente = nube.client();
    final List<Channel> canales = await cliente.channels('a1');
    expect(canales.map((Channel c) => c.platform), <ChannelPlatform>[ChannelPlatform.tiktok, ChannelPlatform.other]);
    expect(canales.first.keySince.toUtc(), DateTime.utc(2026, 12, 24, 4, 0, 0, 123, 456));
    expect((await cliente.tryChannel('a1', 'c1')).ok, isTrue);
    expect((await cliente.tryChannel('a1', 'c1')).ok, isFalse);
    await cliente.disconnectChannel('a1', 'c1');
    await expectLater(cliente.channels('a1'), falla('unexpected'));
    expect(nube.asked.take(4), <String>[
      'GET /v1/orgs/a1/channels Bearer permiso',
      'POST /v1/orgs/a1/channels/c1/probe Bearer permiso',
      'POST /v1/orgs/a1/channels/c1/probe Bearer permiso',
      'DELETE /v1/orgs/a1/channels/c1 Bearer permiso',
    ]);
  });

  test('conectar un canal y cambiar su clave manda solo lo que hace falta', () async {
    const Map<String, Object?> canal = <String, Object?>{
      'id': 'c1',
      'platform': 'youtube',
      'name': 'Canal',
      'host': 'a.ejemplo',
      'changed_at': '2026-12-24T04:00:00Z',
    };
    final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[(201, canal), (200, canal)]);
    final ZeroCloud cliente = nube.client();
    const ChannelTarget solo = ChannelTarget(key: ' k1 ');
    await cliente.connectChannel('a1', ChannelPlatform.youtube, ' Canal ', solo);
    await cliente.changeTarget('a1', 'c1', const ChannelTarget(key: 'k2', url: 'rtmp://x/y'));
    expect(nube.asked, <String>[
      'POST /v1/orgs/a1/channels Bearer permiso {"platform":"youtube","name":"Canal","key":"k1"}',
      'PUT /v1/orgs/a1/channels/c1/target Bearer permiso {"key":"k2","url":"rtmp://x/y"}',
    ]);
    expect('$solo', isNot(contains('k1')));
  });

  test('conectar un canal con su cuenta, y saber si perdió el permiso', () async {
    const Map<String, Object?> canal = <String, Object?>{
      'id': 'c1',
      'platform': 'youtube',
      'name': 'Liga',
      'host': '',
      'changed_at': '2026-12-24T04:00:00Z',
      'by_account': true,
      'lost': false,
    };
    final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[
      (200, <String, Object?>{
        'platforms': <String>['youtube', 'una-nueva'],
      }),
      (200, <String, Object?>{'url': 'https://plataforma.ejemplo/permiso?state=e1'}),
      (200, <Object?>[canal]),
      (200, <Object?>[<String, Object?>{...canal, 'lost': true}]),
      (409, problema('connect_expired')),
    ]);
    final ZeroCloud cliente = nube.client();
    expect(await cliente.accountPlatforms('a1'), <ChannelPlatform>{ChannelPlatform.youtube});
    expect(
      await cliente.startAccount('a1', ChannelPlatform.youtube),
      'https://plataforma.ejemplo/permiso?state=e1',
    );
    final Channel nuevo = (await cliente.finishAccount('a1', 'e1', '4/0A')).single;
    final DateTime hoy = DateTime.now();
    expect((nuevo.byAccount, nuevo.lost, nuevo.isUsable(hoy)), (true, false, true));
    final Channel perdido = (await cliente.channels('a1')).single;
    expect((perdido.byAccount, perdido.lost, perdido.isUsable(hoy)), (true, true, false));
    await expectLater(cliente.finishAccount('a1', 'e1', '4/0A'), falla('connect_expired', 'La frase de la nube.'));
    expect(nube.asked.take(3), <String>[
      'GET /v1/orgs/a1/channels/accounts Bearer permiso',
      'POST /v1/orgs/a1/channels/accounts Bearer permiso {"platform":"youtube"}',
      'POST /v1/orgs/a1/channels/accounts/finish Bearer permiso {"state":"e1","code":"4/0A"}',
    ]);
  });

  test('una transmisión, de principio a fin', () async {
    Map<String, Object?> partido(String state) => <String, Object?>{
      'id': 't1',
      'title': 'Final',
      'kind': 'volleyball',
      'cameras': 2,
      'channels': <String>['c1'],
      'state': state,
    };
    final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[
      (201, partido('draft')),
      (200, <String, Object?>{
        ...partido('preparing'),
        'privacy': 'unlisted',
        'links': <String, Object?>{'c1': 'https://y.ejemplo/1', 'c2': null},
      }),
      (200, partido('ready')),
      (200, <String, Object?>{'v': 1, 'rig_id': 't1'}),
      (200, <String, Object?>{...partido('live'), 'server': 'replacing'}),
      (200, <String, Object?>{
        ...partido('ended'),
        'live_at': '2026-12-24T20:00:00Z',
        'closed_by': 'idle',
        'recording': <String, Object?>{'size': 4200000000, 'until': '2026-12-31T23:30:00.123456Z'},
      }),
      (200, <String, Object?>{'url': 'https://bucket.ejemplo/p.mp4'}),
      (204, ''),
      (200, <Object?>[partido('algo-nuevo'), partido('live')..remove('kind')]),
      (200, <String, Object?>{'running': 0, 'at_once': 1, 'matches': 2, 'matches_per_month': 4, 'hours_per_match': 3}),
    ]);
    final ZeroCloud cliente = nube.client();
    const List<String> uno = <String>['c1'];
    const BroadcastPlan plan = BroadcastPlan(title: ' Final ', kind: EventKind.volleyball, cameras: 2, channels: uno);
    expect((await cliente.createBroadcast('a1', plan)).plan.kind, EventKind.volleyball);
    final Broadcast pedida = await cliente.prepare('a1', 't1');
    expect((pedida.isRunning, pedida.plan.privacy), (true, BroadcastPrivacy.unlisted));
    expect(pedida.links, <String, String>{'c1': 'https://y.ejemplo/1'});
    final Broadcast lista = await cliente.broadcast('a1', 't1');
    expect((lista.isReady, lista.plan.privacy, lista.links.isEmpty), (true, BroadcastPrivacy.public, true));
    expect(await cliente.access('a1', 't1'), '{"v":1,"rig_id":"t1"}');
    final Broadcast otro = await cliente.replaceServer('a1', 't1');
    expect((otro.isReady, otro.server, otro.isWaiting), (true, BroadcastServer.replacing, true));
    final Broadcast hecho = await cliente.finish('a1', 't1');
    expect((hecho.isRunning, hecho.closedBy, hecho.recording?.bytes), (false, 'idle', 4200000000));
    expect(hecho.liveAt, DateTime.utc(2026, 12, 24, 20).toLocal());
    expect(hecho.recording?.until.toUtc().day, 31);
    expect(await cliente.recordingLink('a1', 't1'), 'https://bucket.ejemplo/p.mp4');
    await cliente.deleteBroadcast('a1', 't1');
    final List<Broadcast> todas = await cliente.broadcasts('a1');
    expect(todas.map((Broadcast b) => b.isRunning), <bool>[false, true]);
    expect(todas.last.plan.kind, EventKind.football);
    expect((await cliente.usage('a1')).matches, 2);
    expect(nube.asked, <String>[
      'POST /v1/orgs/a1/broadcasts Bearer permiso '
          '{"title":"Final","kind":"volleyball","cameras":2,"channels":["c1"]}',
      'POST /v1/orgs/a1/broadcasts/t1/prepare Bearer permiso',
      'GET /v1/orgs/a1/broadcasts/t1 Bearer permiso',
      'GET /v1/orgs/a1/broadcasts/t1/access Bearer permiso',
      'POST /v1/orgs/a1/broadcasts/t1/replace Bearer permiso',
      'POST /v1/orgs/a1/broadcasts/t1/finish Bearer permiso',
      'GET /v1/orgs/a1/broadcasts/t1/recording Bearer permiso',
      'DELETE /v1/orgs/a1/broadcasts/t1 Bearer permiso',
      'GET /v1/orgs/a1/broadcasts Bearer permiso',
      'GET /v1/orgs/a1/usage Bearer permiso',
    ]);
  });

  test('la gente y las invitaciones, con el papel en el idioma de la nube', () async {
    const Map<String, Object?> invitacion = <String, Object?>{'id': 'i1', 'email': 'eva@ejemplo.com', 'role': 'owner'};
    final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[
      (200, <Object?>[
        <String, Object?>{'uid': 'u1', 'name': null, 'email': 'luis@ejemplo.com', 'role': 'operator'},
        <String, Object?>{'uid': 'u2', 'name': 'Ana', 'email': null, 'role': 'owner'},
      ]),
      (200, <String, Object?>{}),
      (204, ''),
      (201, <String, Object?>{...invitacion, 'link': 'https://zero/x'}),
      (200, <Object?>[invitacion]),
      (204, ''),
    ]);
    final ZeroCloud cliente = nube.client();
    final List<Person> gente = await cliente.people('a1');
    expect(gente.map((Person p) => (p.label, p.isOwner)), <(String, bool)>[('luis@ejemplo.com', false), ('Ana', true)]);
    await cliente.changeRole('a1', 'u1', owner: true);
    await cliente.removePerson('a1', 'u1');
    expect((await cliente.invite('a1', ' eva@ejemplo.com ', owner: true)).link, 'https://zero/x');
    expect((await cliente.invitations('a1')).single.link, isEmpty);
    await cliente.cancelInvitation('a1', 'i1');
    expect(nube.asked, <String>[
      'GET /v1/orgs/a1/members Bearer permiso',
      'PATCH /v1/orgs/a1/members/u1 Bearer permiso {"role":"owner"}',
      'DELETE /v1/orgs/a1/members/u1 Bearer permiso',
      'POST /v1/orgs/a1/invitations Bearer permiso {"email":"eva@ejemplo.com","role":"owner"}',
      'GET /v1/orgs/a1/invitations Bearer permiso',
      'DELETE /v1/orgs/a1/invitations/i1 Bearer permiso',
    ]);
  });

  test('la clave se cuenta en días del calendario, y la de TikTok es de un día', () {
    Channel canal(ChannelPlatform platform) =>
        Channel(id: 'c1', platform: platform, name: 'x', host: 'x', keySince: DateTime(2026, 12, 23, 23, 50));
    final DateTime esaNoche = DateTime(2026, 12, 23, 23, 59), despues = DateTime(2026, 12, 24, 0, 5);
    expect(canal(ChannelPlatform.tiktok).keyDays(esaNoche), 0);
    expect(canal(ChannelPlatform.tiktok).keyDays(despues), 1);
    expect(canal(ChannelPlatform.tiktok).isStale(esaNoche), isFalse);
    expect(canal(ChannelPlatform.tiktok).isStale(despues), isTrue);
    expect(canal(ChannelPlatform.youtube).isStale(DateTime(2027)), isFalse);
  });

  test('un error trae el código y la frase de la nube, y no se repite', () async {
    final FakeCloudServer nube = await FakeCloudServer.start(<Answer>[(409, problema('one_per_account'))]);
    await expectLater(nube.client().createOrg('Liga'), falla('one_per_account', 'La frase de la nube.'));
    expect(nube.asked, hasLength(1));
  });

  test('lo que no se entiende se dice sin inventar', () async {
    const List<Answer> raras = <Answer>[
      (200, '<html>'),
      (200, <String, Object?>{'id': 'a1'}),
      (200, <Object?>[<String, Object?>{'id': 1, 'name': 'Liga', 'role': 'owner'}]),
      (502, 'Bad gateway'),
      (500, <String, Object?>{'detail': 'sin código'}),
      // Una redirección no se sigue: el permiso no viaja a otra dirección.
      (302, ''),
    ];
    final FakeCloudServer nube = await FakeCloudServer.start(raras.toList());
    final ZeroCloud cliente = nube.client();
    for (int i = 0; i < raras.length; i++) {
      await expectLater(cliente.orgs(), falla('unexpected'), reason: '${raras[i]}');
    }
    expect(nube.asked, hasLength(raras.length));
  });

  test('sin conexión lo dice', () async {
    final HttpServer cerrado = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final Uri donde = Uri.parse('http://127.0.0.1:${cerrado.port}');
    await cerrado.close(force: true);
    await expectLater(HttpZeroCloud(donde, ({required bool fresh}) async => 'x').orgs(), falla('offline'));
  });
}
