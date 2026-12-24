/// La gente de la organización: qué puede hacer un dueño y qué un operador.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/people_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../zero_fonts.dart';
import 'fake_zero_cloud.dart';
import 'match_fixture.dart';
import 'open_app.dart';

void main() {
  setUpAll(loadZeroFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  late List<String> copiados;

  Future<FakeZeroCloud> abrir(
    WidgetTester tester, {
    Org org = FakeZeroCloud.liga,
    Size size = const Size(402, 874),
  }) async {
    lienzo(tester, size);
    copiados = portapapeles(tester);
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[org]);
    final CloudSession session = CloudSession(conAna(), cloud);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: zeroTheme(),
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => PeoplePage(session: session, org: org)),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    cloud.calls.clear();
    return cloud;
  }

  for (final Size size in const <Size>[Size(402, 874), Size(320, 568)]) {
    testWidgets('un dueño invita en ${size.width.toInt()}×${size.height.toInt()}', (WidgetTester tester) async {
      final FakeZeroCloud cloud = await abrir(tester, size: size);
      expect(find.text('Eres tú.'), findsOneWidget);
      await tocar(tester, 'Copiar su invitación');
      expect(find.textContaining('Escribe su correo'), findsOneWidget);
      expect(cloud.calls, isEmpty);

      await tester.enterText(find.byType(TextField), 'eva@ejemplo.com');
      await tocar(tester, 'Copiar su invitación');
      expect(cloud.calls, <String>['invitar eva@ejemplo.com false'], reason: 'operadora, si no se dice otra cosa');
      expect(copiados, <String>['https://zero.ejemplo/invitacion#eva@ejemplo.com']);
      expect(find.textContaining('Enlace copiado'), findsOneWidget);
      expect(find.text('eva@ejemplo.com'), findsOneWidget, reason: 'queda en la lista, sin aceptar');
      expect(tester.takeException(), isNull);

      await tocar(tester, 'Borrar');
      expect(cloud.calls.last, 'borrar i1');
      expect(find.text('eva@ejemplo.com'), findsNothing);
    });
  }

  testWidgets('un dueño cambia el papel y saca a los demás, preguntando antes', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrir(tester);
    await tocar(tester, 'Hacer dueño');
    expect(cloud.calls, <String>['papel u-luis true']);
    expect(find.text('Hacer operador'), findsOneWidget);
    await tocar(tester, 'Sacar');
    await tocar(tester, 'Cancelar');
    expect(cloud.calls, hasLength(1));
    await tocar(tester, 'Sacar');
    await tester.tap(find.text('Sacar').last);
    await tester.pumpAndSettle();
    expect(cloud.calls.last, 'sacar u-luis');
    expect(find.text('luis@ejemplo.com'), findsNothing);

    // Queda sola: tampoco puede salir.
    cloud.failOn['sacar'] = const CloudFailure('last_owner', 'Tiene que quedar al menos un dueño.');
    await tocar(tester, 'Salir');
    await tester.tap(find.text('Salir').last);
    await tester.pumpAndSettle();
    expect(find.text('Tiene que quedar al menos un dueño.'), findsOneWidget);
  });

  testWidgets('un operador ve quién está y puede salirse', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrir(tester, org: FakeZeroCloud.club);
    for (final String nada in const <String>['Invitar', 'Sacar', 'Hacer dueño', 'Copiar su invitación']) {
      expect(find.text(nada), findsNothing);
    }
    await tocar(tester, 'Salir');
    await tester.tap(find.text('Salir').last);
    await tester.pumpAndSettle();
    expect(cloud.calls, <String>['sacar 1', 'organizaciones']);
    expect(find.text('abrir'), findsOneWidget, reason: 'vuelve al inicio');
  });
}
