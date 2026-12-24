import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/calibration_card.dart';
import 'package:football_ai_capture/src/constants.dart';

import 'fake_rig_api.dart';

void main() {
  Future<FakeRigApi> abre(WidgetTester tester, {bool linked = true, String estado = '{}'}) async {
    final FakeRigApi api = FakeRigApi()..calibrationState = estado;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: CalibrationCard(linked: linked, lens: 1, api: api)),
        ),
      ),
    );
    await tester.pump();
    return api;
  }

  /// El nativo cuenta cómo va una vez por segundo.
  Future<void> pasa(WidgetTester tester) => tester.pump(statusRefreshInterval);

  testWidgets('sin el otro iPhone dice qué falta y no deja calibrar', (WidgetTester tester) async {
    await abre(tester, linked: false);
    expect(find.textContaining('Falta el otro iPhone'), findsOneWidget);
    expect(find.text('Calibrar'), findsNothing);
  });

  testWidgets('de los pasos a listas, con un toque', (WidgetTester tester) async {
    final FakeRigApi api = await abre(tester);
    expect(find.text('SIN CALIBRAR'), findsOneWidget);
    expect(find.textContaining('55°'), findsOneWidget);

    api.calibrationState = '{"state":"photos","detail":"haciendo las fotos"}';
    await tester.tap(find.text('Calibrar'));
    await tester.pump();
    expect(api.orders, <String>['calibrate']);
    expect(find.text('CALIBRANDO'), findsOneWidget);
    expect(find.textContaining('No toques el soporte'), findsOneWidget);

    // Mientras va, otro toque no pide otra.
    await tester.tap(find.text('Un momento…'));
    await tester.pump();
    expect(api.orders, hasLength(1));

    api.calibrationState = '{"state":"done","detail":"cosido nuevo aplicado (67 puntos)","saved_ms":1}';
    await pasa(tester);
    expect(find.text('LISTAS'), findsOneWidget);
    expect(find.textContaining('67 puntos'), findsOneWidget);
    expect(find.text('Calibrar otra vez'), findsOneWidget);
    expect(find.textContaining('55°'), findsNothing, reason: 'los pasos sobran');
  });

  testWidgets('si el nativo no quiere empezar, dice por qué', (WidgetTester tester) async {
    final FakeRigApi api = await abre(tester);
    api.orderError = 'sin enlace entre los dos móviles';
    await tester.tap(find.text('Calibrar'));
    await tester.pump();
    expect(find.text('No se pudo empezar: sin enlace entre los dos móviles.'), findsOneWidget);
    expect(find.text('Calibrar'), findsOneWidget);
  });

  testWidgets('sin encuadre montado, manda esperar al enlace', (WidgetTester tester) async {
    final FakeRigApi api = await abre(tester);
    api.framing = null;
    await tester.tap(find.text('Calibrar'));
    await tester.pump();
    expect(find.textContaining('espera a que las dos cámaras estén enlazadas'), findsOneWidget);
  });

  testWidgets('al salir de la pantalla deja de preguntar', (WidgetTester tester) async {
    final FakeRigApi api = await abre(tester);
    await tester.pumpWidget(const SizedBox());
    final int antes = api.calibrationCalls;
    await pasa(tester);
    await pasa(tester);
    expect(api.calibrationCalls, antes);
  });
}
