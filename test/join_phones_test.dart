/// Juntar los dos iPhone desde una transmisión (D-01): lo que falta, en orden y con un solo botón.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/join_phones_card.dart';
import 'package:football_ai_capture/src/role_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud/match_fixture.dart';
import 'fake_capture_api.dart';
import 'zero_fonts.dart';

void main() {
  setUpAll(loadZeroFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('qué falta', () {
    PhonesJoin de(bool? enrolled, String? paired, [LinkMode mode = LinkMode.aware]) =>
        phonesJoin(enrolled: enrolled, paired: paired, mode: mode);
    expect(de(null, 'x'), PhonesJoin.unknown);
    expect(de(false, 'x'), PhonesJoin.apart);
    expect(de(true, null), PhonesJoin.unknown);
    expect(de(true, ''), PhonesJoin.half);
    expect(de(true, 'x'), PhonesJoin.joined);
    expect(de(true, '', LinkMode.wifi), PhonesJoin.joined, reason: 'por router no hace falta lo de iOS');
  });

  Future<void> abrir(WidgetTester tester, FakeCaptureApi api) async {
    tester.view
      ..physicalSize = const Size(402 * 3, 1100 * 3)
      ..devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: RolePage(api: api, broadcast: partido(BroadcastState.ready, cameras: 2))),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, String texto) async {
    await tester.ensureVisible(find.text(texto));
    await tester.pump();
    await tester.tap(find.text(texto));
    await tester.pumpAndSettle();
  }

  testWidgets('un botón hace las dos cosas, cada una con su lado', (WidgetTester tester) async {
    final FakeCaptureApi api = FakeCaptureApi()..pairedPeer = 'iPhone de Alex';
    await abrir(tester, api);
    expect(find.text('SIN JUNTAR'), findsOneWidget);

    await tocar(tester, 'DERECHA');
    await tocar(tester, 'Juntar los dos iPhone');

    expect(api.enrollments, <String>['proximity']);
    expect(api.pairRequests, <CameraRole>[CameraRole.right]);
    expect(find.text('JUNTOS'), findsOneWidget);
    expect(find.textContaining('(iPhone de Alex)'), findsOneWidget);
  });

  testWidgets('sin UWB, el izquierdo enseña el QR y el derecho lo lee', (WidgetTester tester) async {
    final FakeCaptureApi api = FakeCaptureApi()
      ..proximity = false
      ..rigSecretConfirmed = false;
    await abrir(tester, api);
    await tocar(tester, 'Juntar los dos iPhone');
    await tocar(tester, 'DERECHA');
    await tocar(tester, 'Juntar los dos iPhone');
    expect(api.enrollments, <String>['show', 'scan']);
    expect(api.pairRequests, isEmpty, reason: 'si se cancela lo primero, lo de iOS no sirve');
    expect(find.text('SIN JUNTAR'), findsOneWidget);
  });

  testWidgets('con el secreto ya puesto solo pide lo de iOS, y si no sale deja probar al revés', (
    WidgetTester tester,
  ) async {
    final FakeCaptureApi api = FakeCaptureApi()..rigSecret = true;
    await abrir(tester, api);
    expect(find.textContaining('Falta un paso'), findsOneWidget);

    await tocar(tester, 'Juntar los dos iPhone');
    expect(api.enrollments, isEmpty);
    await tocar(tester, 'Probar al revés');
    expect(api.pairRequests, <CameraRole>[CameraRole.left, CameraRole.right]);
  });

  testWidgets('si falla el primero, dice por qué y no sigue', (WidgetTester tester) async {
    final FakeCaptureApi api = FakeCaptureApi()..rigSecretError = 'el otro iPhone se alejó';
    await abrir(tester, api);
    await tocar(tester, 'Juntar los dos iPhone');
    expect(find.text('el otro iPhone se alejó'), findsOneWidget);
    expect(api.pairRequests, isEmpty);
  });

  testWidgets('lo que solo toca quien sabe va plegado', (WidgetTester tester) async {
    await abrir(tester, FakeCaptureApi());
    expect(find.text('TRANSMITE'), findsOneWidget);
    for (final String experto in <String>['Este móvil dirige', 'Aware', 'Mostrar QR de alta', 'Emparejar sin cable']) {
      expect(find.text(experto), findsNothing, reason: experto);
    }
    await tocar(tester, 'Más opciones');
    for (final String experto in <String>['Este móvil dirige', 'Aware', 'Mostrar QR de alta', 'Emparejar sin cable']) {
      expect(find.text(experto), findsOneWidget, reason: experto);
    }
  });
}
