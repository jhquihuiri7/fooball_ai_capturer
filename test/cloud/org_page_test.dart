/// La cuenta y la organización, desde el inicio de la app: qué se lee y qué se puede hacer.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/account/start_gate.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../account/fake_account_service.dart';
import '../zero_fonts.dart';
import 'fake_zero_cloud.dart';
import 'open_app.dart';

void main() {
  setUpAll(loadZeroFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{onboardingSeenKey: true}));

  testWidgets('sin cuenta, el inicio dice que solo se graba y lleva a entrar', (WidgetTester tester) async {
    await abrirApp(tester, FakeAccountService(), FakeZeroCloud(<Org>[FakeZeroCloud.liga]));
    await tester.tap(find.text('Continuar sin cuenta'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Solo se graba en este iPhone'), findsOneWidget);

    await tester.tap(find.text('Sin cuenta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar con Google'));
    await tester.pumpAndSettle();
    expect(find.text('Liga Barrial'), findsOneWidget);
    expect(find.text('Dueño'), findsOneWidget);
  });

  for (final Size size in const <Size>[Size(402, 874), Size(320, 568)]) {
    testWidgets('se entra con la invitación en ${size.width.toInt()}×${size.height.toInt()}', (
      WidgetTester tester,
    ) async {
      final FakeZeroCloud cloud = FakeZeroCloud();
      await abrirApp(tester, conAna(), cloud, size: size);
      await tester.tap(find.text('Crea tu organización'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Me invitaron a una'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entrar con la invitación'));
      await tester.pumpAndSettle();
      expect(find.text('Pega el enlace que te mandaron.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'enlace');
      await tester.tap(find.text('Entrar con la invitación'));
      await tester.pumpAndSettle();
      expect(cloud.calls, <String>['organizaciones', 'entrar enlace']);
      expect(find.text('Club Norte'), findsOneWidget);
      expect(find.text('¿Qué vas a transmitir?'), findsOneWidget);
    });
  }

  testWidgets('sin confirmar el correo, ofrece mandarlo otra vez', (WidgetTester tester) async {
    final FakeAccountService account = conAna();
    final FakeZeroCloud cloud = FakeZeroCloud();
    await abrirApp(tester, account, cloud);
    await tester.tap(find.text('Crea tu organización'));
    await tester.pumpAndSettle();
    cloud.fail = const CloudFailure('email_not_verified', 'Confirma tu correo antes de seguir.');
    await tester.enterText(find.byType(TextField), 'Mi canal');
    await tester.tap(find.text('Crear'));
    await tester.pumpAndSettle();
    expect(find.text('Confirma tu correo antes de seguir.'), findsOneWidget);

    await tester.tap(find.text('Enviarme el correo otra vez'));
    await tester.pumpAndSettle();
    expect(account.calls, <String>['confirmar correo']);
    expect(find.textContaining('Te lo enviamos'), findsOneWidget);
  });

  testWidgets('lo primero es crear la suya, y se dice lo que diga la nube si no puede', (WidgetTester tester) async {
    final FakeZeroCloud cloud = FakeZeroCloud();
    await abrirApp(tester, conAna(), cloud);
    await tester.tap(find.text('Crea tu organización'));
    await tester.pumpAndSettle();
    expect(find.textContaining('permiso'), findsNothing, reason: 'nadie tiene que darlo');
    await tester.enterText(find.byType(TextField), 'Mi canal');
    cloud.fail = const CloudFailure('one_per_account', 'Con esta cuenta ya creaste la tuya.');
    await tester.tap(find.text('Crear'));
    await tester.pumpAndSettle();
    expect(find.text('Con esta cuenta ya creaste la tuya.'), findsOneWidget);

    cloud.fail = null;
    await tester.tap(find.text('Crear'));
    await tester.pumpAndSettle();
    expect(find.text('Mi canal'), findsOneWidget);
    expect(find.text('Dueño'), findsOneWidget);
  });

  testWidgets('el dueño le cambia el nombre, y se ve al momento', (WidgetTester tester) async {
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[FakeZeroCloud.liga]);
    await abrirApp(tester, conAna(), cloud);
    await tester.tap(find.text('Liga Barrial'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Nombre'));
    await tester.tap(find.text('Nombre'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Liga Barrial'), findsOneWidget, reason: 'parte del que tiene');

    await tester.enterText(find.byType(TextField), 'Liga del Sur');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(cloud.calls.last, 'renombrar a1 Liga del Sur');
    expect(find.text('Liga del Sur'), findsOneWidget);
    expect(find.text('Canales'), findsOneWidget, reason: 'vuelve a la lista');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Liga del Sur'), findsOneWidget);
  });

  testWidgets('con varias se elige con cuál se transmite', (WidgetTester tester) async {
    await abrirApp(tester, conAna(), FakeZeroCloud(<Org>[FakeZeroCloud.liga, FakeZeroCloud.club]));
    await tester.tap(find.text('Liga Barrial'));
    await tester.pumpAndSettle();
    expect(find.text('Marca'), findsOneWidget);
    await tester.ensureVisible(find.text('Club Norte · Operador'));
    await tester.tap(find.text('Club Norte · Operador'));
    await tester.pumpAndSettle();
    expect(find.text('Marca'), findsNothing, reason: 'la cambia el dueño');
    expect(find.text('Nombre'), findsNothing, reason: 'también');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Club Norte'), findsOneWidget);
    expect(find.text('Liga Barrial'), findsNothing);
  });

  testWidgets('si la nube no contesta se dice, y un toque lo intenta otra vez', (WidgetTester tester) async {
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[FakeZeroCloud.liga])..fail = const CloudFailure.offline();
    await abrirApp(tester, conAna(), cloud);
    expect(find.textContaining('No hay conexión con Zero'), findsOneWidget);
    cloud.fail = null;
    await tester.tap(find.text('No pudimos ver tu organización'));
    await tester.pumpAndSettle();
    expect(find.text('Liga Barrial'), findsOneWidget);
  });
}
