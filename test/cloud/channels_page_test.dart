/// La pantalla de canales: qué se ve de cada uno, probarlo y quitarlo.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/account/start_gate.dart';
import 'package:football_ai_capture/src/cloud/channels_page.dart';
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

  Future<void> escribir(WidgetTester tester, String campo, String texto) =>
      tester.enterText(find.byKey(Key(campo)), texto);

  Future<void> guardar(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Guardar y probar'));
    await tester.tap(find.text('Guardar y probar'));
    await tester.pumpAndSettle();
  }

  testWidgets('conectar YouTube pide solo la clave, y lo prueba al guardar', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrirCanales(tester);
    await tester.tap(find.text('Conectar un canal'));
    await tester.pumpAndSettle();
    expect(find.textContaining('studio.youtube.com'), findsOneWidget);
    expect(find.text('URL del servidor'), findsNothing);
    await guardar(tester);
    expect(find.text('Pega la clave entera, sin espacios.'), findsOneWidget);
    expect(cloud.calls, isEmpty);

    await escribir(tester, 'clave', ' abcd-1234 ');
    await guardar(tester);
    expect(cloud.calls, <String>['conectar a1 youtube «YouTube» {key: abcd-1234}', 'canales a1', 'probar a1/n1']);
    expect(find.text('ACEPTA LA CLAVE'), findsOneWidget);
    expect(find.textContaining('abcd-1234'), findsNothing);
  });

  testWidgets('TikTok pide también la dirección, y el nombre propuesto lo sigue', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrirCanales(tester, size: const Size(320, 568));
    await tester.tap(find.text('Conectar un canal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TikTok'));
    await tester.pumpAndSettle();
    expect(find.textContaining('livecenter.tiktok.com'), findsOneWidget);
    await escribir(tester, 'clave', 'stream-1');
    await escribir(tester, 'direccion', 'https://tiktok.com');
    await guardar(tester);
    expect(find.textContaining('empieza por rtmp://'), findsWidgets);

    await escribir(tester, 'direccion', 'rtmp://push.ejemplo/stage');
    cloud.fail = const CloudFailure('destination_unknown', 'No encontramos ese servidor en internet.');
    await guardar(tester);
    expect(find.text('No encontramos ese servidor en internet.'), findsOneWidget);
    cloud.fail = null;
    await guardar(tester);
    expect(cloud.calls[1], 'conectar a1 tiktok «TikTok» {key: stream-1, url: rtmp://push.ejemplo/stage}');
  });

  testWidgets('el operador cambia la clave de TikTok el día del partido', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrirCanales(
      tester,
      org: FakeZeroCloud.club,
      canales: <Channel>[canal('t1', ChannelPlatform.tiktok, days: 2)],
    );
    expect(find.text('Conectar un canal'), findsNothing);
    await tester.tap(find.text('Cambiar clave'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nombre')), findsNothing);
    await escribir(tester, 'direccion', 'rtmp://push.ejemplo/stage');
    await escribir(tester, 'clave', 'stream-2');
    await guardar(tester);
    expect(cloud.calls.first, 'cambiar b2/t1 {key: stream-2, url: rtmp://push.ejemplo/stage}');
    expect(find.text('t1.ejemplo · clave de hoy'), findsOneWidget);
  });

  group('con su cuenta', () {
    Channel conCuenta({bool lost = false}) => Channel(
      id: 'c1',
      platform: ChannelPlatform.youtube,
      name: lost ? 'YouTube' : 'Liga en vivo',
      host: '',
      keySince: DateTime.now(),
      byAccount: true,
      lost: lost,
    );

    /// La pantalla sola, con la página de Google de mentira: vuelve con lo que diga [vuelta].
    Future<FakeZeroCloud> abrir(
      WidgetTester tester, {
      Org org = FakeZeroCloud.liga,
      List<Channel> canales = const <Channel>[],
      String vuelta = 'zero-canal://vuelta?state=e1&code=c0d1g0',
    }) async {
      final FakeZeroCloud cloud = FakeZeroCloud(<Org>[org])
        ..connected = canales.toList()
        ..accounts = <ChannelPlatform>{ChannelPlatform.youtube}
        ..linked = <Channel>[conCuenta()];
      await tester.pumpWidget(
        MaterialApp(
          home: ChannelsPage(cloud: cloud, org: org, openSignIn: (_, _) async => vuelta),
        ),
      );
      await tester.pumpAndSettle();
      cloud.calls.clear();
      return cloud;
    }

    testWidgets('se conecta con un botón y dice qué permiso se da', (WidgetTester tester) async {
      final FakeZeroCloud cloud = await abrir(tester);
      await tester.tap(find.text('Conectar un canal'));
      await tester.pumpAndSettle();
      expect(find.text('Clave'), findsNothing);
      expect(find.textContaining('Administrar tu cuenta de YouTube'), findsOneWidget);
      expect(find.textContaining('youtube.com/t/terms'), findsOneWidget);
      await tester.tap(find.text('Conectar con YouTube'));
      await tester.pumpAndSettle();
      expect(cloud.calls, <String>['pedir-permiso a1 youtube', 'vuelta a1 e1 c0d1g0', 'canales a1', 'probar a1/c1']);
      expect(find.text('Liga en vivo'), findsOneWidget);
      expect(find.text('CONECTADO'), findsOneWidget);
      expect(find.text('Cambiar clave'), findsNothing);
    });

    testWidgets('se puede dejar a medias, o pegar la clave como siempre', (WidgetTester tester) async {
      final FakeZeroCloud cloud = await abrir(tester, vuelta: '');
      await tester.tap(find.text('Conectar un canal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conectar con YouTube'));
      await tester.pumpAndSettle();
      expect(find.text('Conectar con YouTube'), findsOneWidget, reason: 'sigue ahí, sin ningún error');
      expect(cloud.calls, <String>['pedir-permiso a1 youtube']);
      await tester.tap(find.text('Prefiero pegar la clave'));
      await tester.pumpAndSettle();
      expect(find.textContaining('studio.youtube.com'), findsOneWidget);
      expect(find.byKey(const Key('clave')), findsOneWidget);
    });

    testWidgets('de Facebook quedan todas las páginas que se marcaron', (WidgetTester tester) async {
      final FakeZeroCloud cloud = await abrir(tester);
      Channel pagina(String id, String name) => Channel(
        id: id,
        platform: ChannelPlatform.facebook,
        name: name,
        host: '',
        keySince: DateTime.now(),
        byAccount: true,
      );
      cloud
        ..accounts = ChannelPlatform.values.toSet()
        ..linked = <Channel>[pagina('p1', 'Liga Barrial'), pagina('p2', 'Copa Norte')];
      // Los botones salen con lo que diga la nube la próxima vez que se cargue.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: ChannelsPage(
            cloud: cloud,
            org: FakeZeroCloud.liga,
            openSignIn: (_, _) async => 'zero-canal://vuelta?state=e1&code=c0d1g0',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conectar un canal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Facebook'));
      await tester.pumpAndSettle();
      expect(find.textContaining('100 seguidores'), findsOneWidget);
      await tester.tap(find.text('Conectar con Facebook'));
      await tester.pumpAndSettle();
      expect(find.text('Liga Barrial'), findsOneWidget);
      expect(find.text('Copa Norte'), findsOneWidget);
      await tester.ensureVisible(find.text('Quitar').first);
      await tester.tap(find.text('Quitar').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Integraciones comerciales'), findsOneWidget);
    });

    testWidgets('TikTok no se conecta con su cuenta', (WidgetTester tester) async {
      await abrir(tester);
      await tester.tap(find.text('Conectar un canal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TikTok'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('clave')), findsOneWidget);
    });

    testWidgets('el que perdió el permiso se vuelve a conectar, y es el mismo', (WidgetTester tester) async {
      final FakeZeroCloud cloud = await abrir(tester, canales: <Channel>[conCuenta(lost: true)]);
      expect(find.text('YouTube pide que lo vuelvas a conectar.'), findsOneWidget);
      expect(find.text('Probar'), findsNothing);
      await tester.tap(find.text('Volver a conectar'));
      await tester.pumpAndSettle();
      expect(cloud.calls, <String>['pedir-permiso a1 youtube', 'vuelta a1 e1 c0d1g0', 'canales a1']);
      expect(find.text('Conectado con su cuenta'), findsOneWidget);
    });

    testWidgets('al operador se le dice a quién pedírselo', (WidgetTester tester) async {
      await abrir(tester, org: FakeZeroCloud.club, canales: <Channel>[conCuenta(lost: true)]);
      expect(find.text('YouTube pide que un dueño lo vuelva a conectar.'), findsOneWidget);
      expect(find.text('Volver a conectar'), findsNothing);
    });

    testWidgets('quitarlo dice que el permiso se retira', (WidgetTester tester) async {
      await abrir(tester, canales: <Channel>[conCuenta()]);
      await tester.tap(find.text('Quitar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('lo retira en YouTube. Tus videos siguen allí.'), findsOneWidget);
    });
  });
}
