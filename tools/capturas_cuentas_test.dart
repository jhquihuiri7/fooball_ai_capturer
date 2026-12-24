/// Dibuja las pantallas de la cuenta para verlas sin un iPhone. No compara nada:
/// `flutter test --update-goldens tools/capturas_cuentas_test.dart` → `tools/capturas/`.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/about/about_page.dart';
import 'package:football_ai_capture/src/account/account_page.dart';
import 'package:football_ai_capture/src/account/login_page.dart';
import 'package:football_ai_capture/src/account/start_gate.dart' show AccountScope;
import 'package:football_ai_capture/src/calibration_card.dart';
import 'package:football_ai_capture/src/capture_labels.dart';
import 'package:football_ai_capture/src/cloud/brand_page.dart';
import 'package:football_ai_capture/src/cloud/broadcast_desk.dart';
import 'package:football_ai_capture/src/cloud/broadcast_page.dart';
import 'package:football_ai_capture/src/cloud/channel_form.dart';
import 'package:football_ai_capture/src/cloud/channels_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/matches_page.dart';
import 'package:football_ai_capture/src/cloud/org_page.dart';
import 'package:football_ai_capture/src/cloud/people_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/event_kind.dart';
import 'package:football_ai_capture/src/event_page.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart' show CameraRole;
import 'package:football_ai_capture/src/graphics/brand_skin.dart';
import 'package:football_ai_capture/src/graphics/gala_brand.dart';
import 'package:football_ai_capture/src/preflight.dart';
import 'package:football_ai_capture/src/role_page.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';
import 'package:football_ai_capture/src/tunnel/relay_channel.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/account/fake_account_service.dart';
import '../test/cloud/fake_zero_cloud.dart';
import '../test/cloud/match_fixture.dart';
import '../test/fake_capture_api.dart';
import '../test/fake_rig_api.dart';
import '../test/zero_fonts.dart';

FakeAccountService ana() => FakeAccountService(signedIn: FakeAccountService.ana);
CloudSession sesion(FakeAccountService account, [List<Org> orgs = const <Org>[]]) =>
    CloudSession(account, FakeZeroCloud(orgs));
FakeZeroCloud canales() => FakeZeroCloud()
  ..connected = <Channel>[
    for (final (ChannelPlatform platform, int days) in <(ChannelPlatform, int)>[
      (ChannelPlatform.youtube, 12),
      (ChannelPlatform.facebook, 0),
      (ChannelPlatform.tiktok, 2),
    ])
      Channel(
        id: platform.name,
        platform: platform,
        name: '${platform.label} de la liga',
        host: '${platform.name}.ejemplo',
        keySince: DateTime.now().subtract(Duration(days: days)),
      ),
  ];

/// Uno conectado con su cuenta y otro que perdió el permiso.
List<Channel> conCuenta() => <Channel>[
  for (final (String name, bool lost) in <(String, bool)>[('Liga en vivo', false), ('YouTube', true)])
    Channel(
      id: name,
      platform: ChannelPlatform.youtube,
      name: name,
      host: '',
      keySince: DateTime.now(),
      byAccount: true,
      lost: lost,
    ),
];

/// La de la captura en curso: mientras prepara, pregunta cada poco y hay que cerrarla.
BroadcastDesk? mesa;

Widget transmision(List<Broadcast> matches, [List<Channel>? channels]) {
  final FakeZeroCloud cloud = nubeConCanales(matches);
  if (channels != null) cloud.connected = channels;
  final BroadcastDesk desk = mesa = BroadcastDesk(cloud, FakeZeroCloud.liga);
  return BroadcastPage(
    cloud: cloud,
    org: FakeZeroCloud.liga,
    desk: desk,
    kind: EventKind.football,
    api: FakeCaptureApi(),
    openCamera: (_, _) {},
  );
}

/// Lo que va debajo de EMITIR en la cámara: la cámara de verdad no se puede dibujar aquí.
Widget camara(String boton, String titulo, List<CaptureReading> filas) => Scaffold(
  body: SafeArea(
    child: ListView(
      padding: const EdgeInsets.all(ZeroMetrics.gutter),
      children: <Widget>[
        ZeroButton.primary(label: boton, onPressed: () {}, height: ZeroMetrics.recordHeight),
        const SizedBox(height: ZeroMetrics.cardGap),
        ZeroCard(
          padding: ZeroMetrics.dataCardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ZeroSectionHeader(titulo, bottomGap: 8),
              for (final CaptureReading r in filas) ZeroDataRow(r.label, r.value, tone: r.tone),
            ],
          ),
        ),
      ],
    ),
  ),
);

/// La tarjeta de las dos cámaras, con lo que contaría el nativo.
Widget calibrar(String estado) => Scaffold(
  body: SafeArea(
    child: ListView(
      padding: const EdgeInsets.all(ZeroMetrics.gutter),
      children: <Widget>[CalibrationCard(linked: true, lens: 1, api: FakeRigApi()..calibrationState = estado)],
    ),
  ),
);

List<RelayChannel> rele(List<(String, String)> canales) => RelayChannel.listFrom(<Object?>[
  for (final (String nombre, String estado) in canales)
    <String, Object?>{'name': nombre, 'label': '', 'on_air': true, 'status': estado},
]);

List<CaptureReading> previa(String subida, double bateria, List<(String, String)> canales) => <CaptureReading>[
  preflightReading(UplinkReading.fromJson(subida)!.check(hd: true, canLower: true)),
  preflightReading(batteryCheck(bateria)),
  const CaptureReading('Espacio', '29.0 GB · copia del partido para ~13 h'),
  const CaptureReading('Servidor', 'conectado', tone: ZeroTone.ok),
  preflightReading(channelsCheck(rele(canales))!),
];

Widget inicio(CloudSession cloud) => AccountScope(open: () {}, cloud: cloud, child: const EventPage());

void main() {
  setUpAll(loadZeroFonts);
  // ignore: invalid_use_of_visible_for_testing_member, esto es una prueba aunque viva en tools/.
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  // Como estará con la web publicada.
  setUp(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('zero/cuentas'),
      (_) async => <String, String>{'site': 'zero.logicielapplab.com', 'version': '1.0.0 (201)'},
    ),
  );
  const List<Org> dos = <Org>[FakeZeroCloud.liga, FakeZeroCloud.club];
  final Map<String, Widget Function()> pantallas = <String, Widget Function()>{
    'entrar': () => LoginPage(account: FakeAccountService(), onSkip: () {}),
    'acerca': () => const AboutPage(),
    'cuenta': () => AccountPage(account: ana(), cloud: sesion(ana(), dos)),
    'inicio-sin-cuenta': () => inicio(sesion(FakeAccountService())),
    'inicio-sin-organizacion': () => inicio(sesion(ana())),
    'inicio': () => inicio(sesion(ana(), dos)),
    'organizacion': () => OrgPage(session: sesion(ana(), dos)),
    'invitacion': () => OrgPage(session: sesion(ana())),
    'gente': () => PeoplePage(session: sesion(ana(), dos), org: FakeZeroCloud.liga),
    'marca': () => BrandPage(
      session: sesion(ana(), dos),
      org: FakeZeroCloud.liga.withBrand(const OrgBrand(primary: 0xFF0A1F5C, accent: 0xFFFFC400)),
    ),
    'canales': () => ChannelsPage(cloud: canales(), org: FakeZeroCloud.liga),
    'canales-cuenta': () => ChannelsPage(cloud: canales()..connected = conCuenta(), org: FakeZeroCloud.liga),
    'conectar-cuenta': () => ChannelForm(
      cloud: canales(),
      org: FakeZeroCloud.liga,
      accounts: const <ChannelPlatform>{ChannelPlatform.youtube},
    ),
    'conectar': () => ChannelForm(cloud: canales(), org: FakeZeroCloud.liga),
    'tiktok': () => ChannelForm(cloud: canales(), org: FakeZeroCloud.liga, channel: canales().connected.last),
    'transmision': () => transmision(<Broadcast>[]),
    'preparando': () => transmision(<Broadcast>[partido(BroadcastState.preparing)]),
    'compartir': () => transmision(<Broadcast>[
      Broadcast(
        id: 'rig-01',
        plan: partido(BroadcastState.ready).plan,
        state: BroadcastState.ready,
        links: const <String, String>{'y1': 'https://y.ejemplo/1'},
      ),
    ]),
    'transmision-cuenta': () => transmision(<Broadcast>[], conCuenta()),
    'lista': () => transmision(<Broadcast>[partido(BroadcastState.ready)]),
    'partidos': () => MatchesPage(cloud: nubeConCanales(partidosHechos()), org: FakeZeroCloud.liga),
    'callado': () => transmision(<Broadcast>[partido(BroadcastState.live, server: BroadcastServer.silent)]),
    'repuesto': () => transmision(<Broadcast>[partido(BroadcastState.live, server: BroadcastServer.replacing)]),
    'camara-uno': () => RolePage(api: FakeCaptureApi(), broadcast: partido(BroadcastState.ready)),
    'camara-dos': () => RolePage(api: FakeCaptureApi(), broadcast: partido(BroadcastState.ready, cameras: 2)),
    'camara-dos-juntos': () => RolePage(
      api: FakeCaptureApi()
        ..rigSecret = true
        ..pairedPeer = 'iPhone de Alex'
        ..pairRequests.add(CameraRole.left),
      broadcast: partido(BroadcastState.ready, cameras: 2),
    ),
    'previa-bien': () => camara(
      'EMITIR',
      'Antes de emitir',
      previa('{"confirmed_bps":6800000,"steps_passed":3,"resent":0.01}', 0.92, <(String, String)>[
        ('youtube', 'en espera'),
        ('tiktok', 'en espera'),
      ]),
    ),
    'previa-mal': () => camara(
      'EMITIR',
      'Antes de emitir',
      previa('{"confirmed_bps":5100000,"steps_passed":2,"resent":0.02}', 0.55, <(String, String)>[
        ('youtube', 'en espera'),
        ('facebook', 'no responde'),
      ]),
    ),
    'calibrar': () => calibrar('{}'),
    'calibrando': () => calibrar('{"state":"solving"}'),
    'calibrada': () => calibrar(
      '{"state":"done","detail":"cosido nuevo aplicado (67 puntos, error 0.12°, inclinado 15°)","saved_ms":1}',
    ),
    'calibrar-fallo': () => calibrar(
      '{"state":"failed","detail":"no se pudo calibrar: 13 puntos en común y hacen falta 30. '
      'Apunta a algo lejano y con detalle, sin nadie cerca"}',
    ),
    'al-aire': () => camara('PARAR', 'Canales', <CaptureReading>[
      ...rele(<(String, String)>[
        ('youtube', 'emitiendo'),
        ('facebook', 'caido (Error opening output files: Operation not permitted)'),
        ('tiktok', 'conectando'),
      ]).map(channelReading),
    ]),
  };
  for (final MapEntry<String, Widget Function()> p in pantallas.entries) {
    testWidgets(p.key, (WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(804, 1748)
        ..devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      // Los logos se abren fuera del reloj de la prueba: que ya estén.
      await tester.runAsync(() async {
        GalaBrand.use(BrandSkin.zero);
        await GalaBrand.house();
        await GalaBrand.zeroMark();
      });
      await tester.pumpWidget(
        MaterialApp(theme: zeroTheme(), debugShowCheckedModeBanner: false, home: p.value()),
      );
      // Sin `pumpAndSettle`: mientras se prepara hay una barra que no para.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('capturas/${p.key}.png'));
      mesa?.dispose();
      mesa = null;
    });
  }
}
