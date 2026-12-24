/// Del inicio a la cámara con una transmisión de la nube, y sin ella.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/account/start_gate.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/org_on_air.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/event_page.dart';
import 'package:football_ai_capture/src/role_page.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../account/fake_account_service.dart';
import '../fake_capture_api.dart';
import '../zero_fonts.dart';
import 'match_fixture.dart';
import 'open_app.dart';

void main() {
  setUpAll(loadZeroFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> abrirInicio(
    WidgetTester tester, {
    List<Broadcast> matches = const <Broadcast>[],
    FakeAccountService? account,
  }) async {
    lienzo(tester, const Size(402, 874));
    final CloudSession session = CloudSession(account ?? conAna(), nubeConCanales(matches));
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: zeroTheme(),
        home: AccountScope(
          open: () {},
          cloud: session,
          child: EventPage(api: FakeCaptureApi(), clockS: () => ahoraDelAcceso),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder texto(String t) => find.text(t, skipOffstage: false);

  testWidgets('el inicio lleva a la que está en marcha, y con dos iPhone pregunta el lado', (
    WidgetTester tester,
  ) async {
    await abrirInicio(tester, matches: <Broadcast>[partido(BroadcastState.live, cameras: 2)]);
    expect(find.text('Al aire'), findsOneWidget);
    await tocar(tester, 'Final');
    await tocar(tester, 'Abrir la cámara');
    expect(find.textContaining('¿De qué lado va este?'), findsOneWidget);
    expect(texto('Sale por su servidor de Zero.'), findsOneWidget);
    await tester.ensureVisible(find.text('Más opciones'));
    await tester.pump();
    await tocar(tester, 'Más opciones');
    for (final String sobra in <String>['Pod', 'Una cámara (sin pareja)', 'Escanear QR Soporte', 'Servidor']) {
      expect(texto(sobra), findsNothing, reason: sobra);
    }
    expect(texto('Aware'), findsOneWidget);
    final OrgOnAir quien = tester.widget<RolePage>(find.byType(RolePage)).onAir!;
    expect(quien.org.name, 'Liga Barrial');
    expect(quien.replaceServer, isNotNull);
  });

  testWidgets('con un iPhone, la cámara no pregunta por el lado', (WidgetTester tester) async {
    await abrirInicio(tester, matches: <Broadcast>[partido(BroadcastState.ready)]);
    await tocar(tester, 'FÚTBOL');
    await tocar(tester, 'Abrir la cámara');
    expect(find.text('Una cámara'), findsOneWidget);
    expect(find.textContaining('El marcador se lleva en la pestaña Partido'), findsOneWidget);
    expect(texto('Sale por su servidor de Zero.'), findsOneWidget);
  });

  testWidgets('sin transmisión, la cámara de siempre con su QR Soporte', (WidgetTester tester) async {
    await abrirInicio(tester);
    await tocar(tester, 'FÚTBOL');
    expect(find.text('Nueva transmisión'), findsOneWidget);
    await tocar(tester, 'Solo grabar, o usar un QR Soporte');
    expect(texto('Escanear QR Soporte'), findsOneWidget);
    final OrgOnAir quien = tester.widget<RolePage>(find.byType(RolePage)).onAir!;
    expect(quien.org.name, 'Liga Barrial', reason: 'el gráfico es el suyo aunque no salga por la nube');
    expect(quien.replaceServer, isNull);

    await tester.pumpWidget(const SizedBox());
    await abrirInicio(tester, account: FakeAccountService());
    await tocar(tester, 'FÚTBOL');
    expect(texto('Escanear QR Soporte'), findsOneWidget);
    expect(tester.widget<RolePage>(find.byType(RolePage)).onAir, isNull, reason: 'sin cuenta, Gala Sports');
  });
}
