/// Dibuja las pantallas de la cuenta para verlas sin un iPhone. No compara nada:
/// `flutter test --update-goldens tools/capturas_cuentas_test.dart` → `tools/capturas/`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/account/account_page.dart';
import 'package:football_ai_capture/src/account/login_page.dart';
import 'package:football_ai_capture/src/account/start_gate.dart' show AccountScope;
import 'package:football_ai_capture/src/cloud/broadcast_desk.dart';
import 'package:football_ai_capture/src/cloud/broadcast_page.dart';
import 'package:football_ai_capture/src/cloud/channel_form.dart';
import 'package:football_ai_capture/src/cloud/channels_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/org_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/event_kind.dart';
import 'package:football_ai_capture/src/event_page.dart';
import 'package:football_ai_capture/src/role_page.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/account/fake_account_service.dart';
import '../test/cloud/fake_zero_cloud.dart';
import '../test/cloud/match_fixture.dart';
import '../test/fake_capture_api.dart';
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
/// La de la captura en curso: mientras prepara, pregunta cada poco y hay que cerrarla.
BroadcastDesk? mesa;

Widget transmision(List<Broadcast> matches) {
  final FakeZeroCloud cloud = nubeConCanales(matches);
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

Widget inicio(CloudSession cloud) => AccountScope(open: () {}, cloud: cloud, child: const EventPage());

void main() {
  setUpAll(loadZeroFonts);
  // ignore: invalid_use_of_visible_for_testing_member, esto es una prueba aunque viva en tools/.
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  const List<Org> dos = <Org>[FakeZeroCloud.liga, FakeZeroCloud.club];
  final Map<String, Widget Function()> pantallas = <String, Widget Function()>{
    'entrar': () => LoginPage(account: FakeAccountService(), onSkip: () {}),
    'cuenta': () => AccountPage(account: ana(), cloud: sesion(ana(), dos)),
    'inicio-sin-cuenta': () => inicio(sesion(FakeAccountService())),
    'inicio-sin-organizacion': () => inicio(sesion(ana())),
    'inicio': () => inicio(sesion(ana(), dos)),
    'organizacion': () => OrgPage(session: sesion(ana(), dos)),
    'invitacion': () => OrgPage(session: sesion(ana())),
    'canales': () => ChannelsPage(cloud: canales(), org: FakeZeroCloud.liga),
    'conectar': () => ChannelForm(cloud: canales(), org: FakeZeroCloud.liga),
    'tiktok': () => ChannelForm(cloud: canales(), org: FakeZeroCloud.liga, channel: canales().connected.last),
    'transmision': () => transmision(<Broadcast>[]),
    'preparando': () => transmision(<Broadcast>[partido(BroadcastState.preparing)]),
    'lista': () => transmision(<Broadcast>[partido(BroadcastState.ready)]),
    'camara-uno': () => RolePage(api: FakeCaptureApi(), broadcast: partido(BroadcastState.ready)),
    'camara-dos': () => RolePage(api: FakeCaptureApi(), broadcast: partido(BroadcastState.ready, cameras: 2)),
  };
  for (final MapEntry<String, Widget Function()> p in pantallas.entries) {
    testWidgets(p.key, (WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(804, 1748)
        ..devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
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
