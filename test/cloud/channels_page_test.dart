/// La pantalla de canales: qué se ve de cada uno, probarlo y quitarlo.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/account/start_gate.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../zero_fonts.dart';
import 'fake_zero_cloud.dart';
import 'open_app.dart';

Channel canal(String id, ChannelPlatform platform, {int days = 0}) => Channel(
  id: id,
  platform: platform,
  name: 'Mi ${platform.label}',
  host: '$id.ejemplo',
  keySince: DateTime.now().subtract(Duration(days: days)),
);

void main() {
  setUpAll(loadZeroFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{onboardingSeenKey: true}));

  Future<FakeZeroCloud> abrirCanales(
    WidgetTester tester, {
    Org org = FakeZeroCloud.liga,
    List<Channel> canales = const <Channel>[],
    Size size = const Size(402, 874),
  }) async {
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[org])..connected = canales.toList();
    await abrirApp(tester, conAna(), cloud, size: size);
    await tester.tap(find.text(org.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Canales'));
    await tester.pumpAndSettle();
    cloud.calls.clear();
    return cloud;
  }

  testWidgets('cada uno dice de cuándo es su clave, y la vieja de TikTok avisa', (WidgetTester tester) async {
    await abrirCanales(
      tester,
      canales: <Channel>[
        canal('y1', ChannelPlatform.youtube, days: 3),
        canal('t1', ChannelPlatform.tiktok, days: 1),
        canal('t2', ChannelPlatform.tiktok),
      ],
    );
    expect(find.text('y1.ejemplo · clave de hace 3 días'), findsOneWidget);
    expect(find.textContaining('La clave es de ayer. TikTok da otra'), findsOneWidget);
    expect(find.text('t2.ejemplo · clave de hoy'), findsOneWidget);
  });

  testWidgets('probar uno enseña lo que contestó la plataforma', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrirCanales(
      tester,
      canales: <Channel>[canal('y1', ChannelPlatform.youtube)],
      size: const Size(320, 568),
    );
    await tester.tap(find.text('Probar'));
    await tester.pumpAndSettle();
    expect(find.text('ACEPTA LA CLAVE'), findsOneWidget);

    cloud.probe = const ProbeResult(ok: false, detail: 'La plataforma no aceptó la clave.');
    await tester.tap(find.text('Probar'));
    await tester.pumpAndSettle();
    expect(find.text('NO FUNCIONA'), findsOneWidget);
    expect(find.text('La plataforma no aceptó la clave.'), findsOneWidget);

    cloud.fail = const CloudFailure('broadcast_running', 'Una transmisión en marcha usa este canal.');
    await tester.tap(find.text('Probar'));
    await tester.pumpAndSettle();
    expect(find.text('Una transmisión en marcha usa este canal.'), findsOneWidget);
    expect(find.text('NO FUNCIONA'), findsNothing);
    expect(cloud.calls, <String>['probar a1/y1', 'probar a1/y1', 'probar a1/y1']);
  });

  testWidgets('quitar uno pide confirmarlo', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrirCanales(tester, canales: <Channel>[canal('y1', ChannelPlatform.youtube)]);
    await tester.tap(find.text('Quitar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(cloud.calls, isEmpty);

    await tester.tap(find.text('Quitar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Quitar'));
    await tester.pumpAndSettle();
    expect(cloud.calls, <String>['quitar a1/y1', 'canales a1']);
    expect(find.textContaining('Todavía no hay ninguno'), findsOneWidget);
  });

  testWidgets('el operador los prueba y no los quita', (WidgetTester tester) async {
    await abrirCanales(tester, org: FakeZeroCloud.club, canales: <Channel>[canal('y1', ChannelPlatform.youtube)]);
    expect(find.text('Probar'), findsOneWidget);
    expect(find.text('Quitar'), findsNothing);
  });

  testWidgets('si la nube no contesta, se puede volver a probar', (WidgetTester tester) async {
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[FakeZeroCloud.liga]);
    await abrirApp(tester, conAna(), cloud);
    await tester.tap(find.text('Liga Barrial'));
    await tester.pumpAndSettle();
    cloud.fail = const CloudFailure.offline();
    await tester.tap(find.text('Canales'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No hay conexión con Zero'), findsOneWidget);
    cloud.fail = null;
    await tester.tap(find.text('Probar otra vez'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Todavía no hay ninguno'), findsOneWidget);
  });
}
