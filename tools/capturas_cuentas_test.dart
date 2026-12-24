/// Dibuja las pantallas de la cuenta para verlas sin un iPhone. No compara nada:
/// `flutter test --update-goldens tools/capturas_cuentas_test.dart` → `tools/capturas/`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/account/account_page.dart';
import 'package:football_ai_capture/src/account/login_page.dart';
import 'package:football_ai_capture/src/account/start_gate.dart' show AccountScope;
import 'package:football_ai_capture/src/cloud/channel_form.dart';
import 'package:football_ai_capture/src/cloud/channels_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/org_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/event_page.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/account/fake_account_service.dart';
import '../test/cloud/fake_zero_cloud.dart';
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
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('capturas/${p.key}.png'));
    });
  }
}
