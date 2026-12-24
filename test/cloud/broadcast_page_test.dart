/// La pantalla de la transmisión: elegir, preparar, abrir la cámara y terminar.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/broadcast_desk.dart';
import 'package:football_ai_capture/src/cloud/broadcast_page.dart';
import 'package:football_ai_capture/src/cloud/server_lost_card.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/event_kind.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';

import '../fake_capture_api.dart';
import '../zero_fonts.dart';
import 'fake_zero_cloud.dart';
import 'match_fixture.dart';

void main() {
  setUpAll(loadZeroFonts);
  late FakeCaptureApi api;
  late List<Broadcast?> abiertas;

  Future<FakeZeroCloud> abrir(
    WidgetTester tester, {
    List<Broadcast> matches = const <Broadcast>[],
    EventKind kind = EventKind.football,
    Size size = const Size(402, 874),
  }) async {
    lienzo(tester, size);
    api = FakeCaptureApi();
    abiertas = <Broadcast?>[];
    final FakeZeroCloud cloud = nubeConCanales(matches);
    final BroadcastDesk desk = BroadcastDesk(cloud, FakeZeroCloud.liga);
    addTearDown(desk.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: zeroTheme(),
        home: BroadcastPage(
          cloud: cloud,
          org: FakeZeroCloud.liga,
          desk: desk,
          kind: kind,
          api: api,
          openCamera: (EventKind kind, Broadcast? broadcast) => abiertas.add(broadcast),
          clockS: () => ahoraDelAcceso,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    cloud.calls.clear();
    return cloud;
  }

  for (final Size size in const <Size>[Size(402, 874), Size(320, 568)]) {
    testWidgets('de elegir a la cámara en ${size.width.toInt()}×${size.height.toInt()}', (WidgetTester tester) async {
      final FakeZeroCloud cloud = await abrir(tester, size: size);
      expect(find.text('Mi TikTok · clave de otro día'), findsOneWidget);
      expect(find.textContaining('llevas 1 de 4 partidos'), findsOneWidget);
      await tocar(tester, 'Preparar');
      expect(find.textContaining('Ponle un título'), findsOneWidget);
      expect(cloud.matches, isEmpty);

      await tester.enterText(find.byType(TextField), 'Final');
      await tocar(tester, 'Dos iPhone');
      await tocar(tester, 'Preparar');
      // TikTok no sale marcado: su clave es de otro día.
      expect(cloud.calls, contains('transmisión {title: Final, kind: football, cameras: 2, channels: [y1]}'));
      expect(find.textContaining('Encendiendo tu servidor'), findsOneWidget);

      cloud.move('t1', BroadcastState.ready);
      await tester.pump(cloudPollInterval);
      await tester.pumpAndSettle();
      await tocar(tester, 'Abrir la cámara');
      expect(api.vpsPairing, accesoBueno());
      expect(abiertas.single?.plan.cameras, 2);
    });
  }

  testWidgets('el espectáculo va con un iPhone, y sin canales se avisa', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrir(tester, kind: EventKind.show);
    expect(find.text('Dos iPhone'), findsNothing);
    await tocar(tester, 'Mi YouTube');
    expect(find.textContaining('solo se graba en el servidor'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Festival');
    await tocar(tester, 'Preparar');
    expect(cloud.calls.first, 'transmisión {title: Festival, kind: show, cameras: 1, channels: []}');
    // Listo, para que no siga preguntando al acabar la prueba.
    cloud.move('t1', BroadcastState.ready);
    await tester.pump(cloudPollInterval);
  });

  testWidgets('si este iPhone ya tiene el acceso, no lo pide otra vez', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrir(tester, matches: <Broadcast>[partido(BroadcastState.ready)]);
    api.vpsPairing = accesoBueno();
    await tocar(tester, 'Abrir la cámara');
    expect(cloud.calls, isEmpty);
    expect(abiertas.single?.id, 'rig-01');
  });

  testWidgets('si el servidor calla se puede encender otro, y se espera a que conteste', (WidgetTester tester) async {
    const BroadcastState alAire = BroadcastState.live;
    final FakeZeroCloud cloud = await abrir(
      tester,
      matches: <Broadcast>[partido(alAire, server: BroadcastServer.silent)],
    );
    expect(find.text('El servidor no contesta'.toUpperCase()), findsOneWidget);
    cloud.failOn['repuesto'] = const CloudFailure('server_alive', 'El servidor está contestando.');
    await tocar(tester, 'Encender otro servidor');
    expect(find.text('El servidor está contestando.'), findsOneWidget);
    cloud.failOn.clear();
    await tocar(tester, 'Encender otro servidor');
    expect(cloud.calls, <String>['repuesto rig-01', 'repuesto rig-01']);
    expect(find.textContaining('Encendiendo otro servidor'), findsOneWidget);
    // La cámara se puede abrir mientras tanto: el acceso es el mismo.
    expect(find.text('Abrir la cámara'), findsOneWidget);
    cloud.move('rig-01', alAire);
    await tester.pump(cloudPollInterval);
    await tester.pumpAndSettle();
    expect(find.textContaining('Tu servidor está listo'), findsOneWidget);
  });

  testWidgets('el aviso de la cámara espera un rato antes de dejar pedir otro', (WidgetTester tester) async {
    int pedidos = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: zeroTheme(),
        home: Scaffold(body: ServerLostCard(replace: () async => pedidos++)),
      ),
    );
    await tocar(tester, 'Encender otro servidor');
    expect(find.text('Encender otro servidor'), findsNothing);
    expect(find.textContaining('No toques nada'), findsOneWidget);
    await tester.pump(serverReplaceWait);
    await tocar(tester, 'Encender otro servidor');
    expect(pedidos, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('terminar pide confirmarlo y borra el acceso de este iPhone', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrir(tester, matches: <Broadcast>[partido(BroadcastState.live)]);
    api.vpsPairing = accesoBueno();
    await tocar(tester, 'Terminar el partido');
    await tocar(tester, 'Seguir');
    expect(cloud.calls, isEmpty);
    await tocar(tester, 'Terminar el partido');
    await tocar(tester, 'Terminar');
    expect(cloud.calls, <String>['terminar rig-01']);
    expect(api.vpsPairing, isEmpty);
    expect(find.text('Nueva transmisión'), findsOneWidget);
  });

  testWidgets('si el servidor no enciende, o la nube no quiere, se dice', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrir(tester, matches: <Broadcast>[partido(BroadcastState.preparing)]);
    cloud.move('rig-01', BroadcastState.failed);
    await tester.pump(cloudPollInterval);
    await tester.pumpAndSettle();
    expect(find.textContaining('No se pudo encender el servidor'), findsOneWidget);
    cloud.failOn['preparar'] = const CloudFailure('month_used', 'Este mes ya se usaron los 4 partidos.');
    await tocar(tester, 'Probar otra vez');
    expect(find.text('Este mes ya se usaron los 4 partidos.'), findsOneWidget);
  });

  testWidgets('un acceso que no vale no abre la cámara', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrir(tester, matches: <Broadcast>[partido(BroadcastState.ready)]);
    cloud.accessText = '{"v":2}';
    await tocar(tester, 'Abrir la cámara');
    expect(find.textContaining('No pudimos guardar el acceso'), findsOneWidget);
    expect(api.vpsPairing, isEmpty);
    expect(abiertas, isEmpty);
  });

  group('con un canal conectado con su cuenta', () {
    Channel cuenta(String id, {bool lost = false, ChannelPlatform platform = ChannelPlatform.youtube}) => Channel(
      id: id,
      platform: platform,
      name: 'Liga $id',
      host: '',
      keySince: DateTime.now(),
      byAccount: true,
      lost: lost,
    );

    /// Con los canales de siempre y, además, [nuevos].
    Future<FakeZeroCloud> abrirCon(WidgetTester tester, List<Channel> nuevos, {Size size = const Size(402, 874)}) async {
      final FakeZeroCloud cloud = await abrir(tester, size: size);
      cloud.connected = <Channel>[...nuevos, ...cloud.connected];
      // Volver de la pantalla de canales los carga otra vez.
      await tocar(tester, 'Ver los canales');
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      cloud.calls.clear();
      return cloud;
    }

    for (final Size size in const <Size>[Size(402, 874), Size(320, 568)]) {
      testWidgets('se dice qué va a crear y se elige quién lo ve, en ${size.width.toInt()}', (WidgetTester tester) async {
        final FakeZeroCloud cloud = await abrirCon(tester, <Channel>[cuenta('a'), cuenta('b')], size: size);
        expect(find.text('Quién lo ve'), findsNothing, reason: 'todavía no se eligió ninguno');
        await tocar(tester, 'Liga a');
        await tocar(tester, 'Liga b');
        expect(find.text('Al preparar, Zero crea el directo en Liga a y Liga b con ese título.'), findsOneWidget);
        // El título, antes: al escribir, la página vuelve sola al campo y se come el siguiente toque.
        await tester.enterText(find.byType(TextField), 'Final');
        await tester.pumpAndSettle();
        await tocar(tester, 'Quien tenga el enlace');
        cloud.links = <String, String>{'a': 'https://y.ejemplo/1', 'b': 'https://y.ejemplo/2'};
        await tocar(tester, 'Preparar');
        expect(cloud.calls.first, contains('channels: [a, b, y1], privacy: unlisted}'));

        final List<String> copiados = portapapeles(tester);
        await tocar(tester, 'Copiar el de Liga b');
        expect(copiados, <String>['https://y.ejemplo/2']);
        expect(find.textContaining('Enlace copiado'), findsOneWidget);
        cloud.move('t1', BroadcastState.ready);
        await tester.pump(cloudPollInterval);
        await tester.pumpAndSettle();
        expect(find.text('Copiar el de Liga a'), findsOneWidget, reason: 'también cuando ya está listo');
      });
    }

    testWidgets('una página de Facebook solo transmite para todos', (WidgetTester tester) async {
      await abrirCon(tester, <Channel>[cuenta('f', platform: ChannelPlatform.facebook)]);
      await tocar(tester, 'Liga f');
      expect(find.textContaining('solo transmite para todos'), findsNothing);
      await tocar(tester, 'Solo tú');
      expect(find.textContaining('solo transmite para todos'), findsOneWidget);
    });

    testWidgets('sin elegirlo no pide nada, y el que perdió el permiso lo dice', (WidgetTester tester) async {
      final FakeZeroCloud cloud = await abrirCon(tester, <Channel>[cuenta('a'), cuenta('b', lost: true)]);
      expect(find.text('Liga b · hay que volver a conectarlo'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Final');
      await tester.pumpAndSettle();
      await tocar(tester, 'Preparar');
      expect(cloud.calls.first, endsWith('channels: [y1]}'));
      cloud.move('t1', BroadcastState.ready);
      await tester.pump(cloudPollInterval);
      await tester.pumpAndSettle();
      expect(find.text('Para compartir'), findsNothing);
    });
  });
}
