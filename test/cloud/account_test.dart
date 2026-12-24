/// Borrar la cuenta cuando también hay algo suyo en la nube.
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

  testWidgets('borrar la cuenta borra antes lo de la nube, y si ella no puede no se borra', (
    WidgetTester tester,
  ) async {
    final FakeAccountService account = conAna();
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[FakeZeroCloud.liga]);
    await abrirApp(tester, account, cloud);
    await tester.tap(find.byTooltip('Tu cuenta'));
    await tester.pumpAndSettle();
    expect(find.text('Liga Barrial'), findsOneWidget);

    Future<void> borrar() async {
      await tester.tap(find.text('Borrar cuenta'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'secreta');
      await tester.tap(find.text('Borrar para siempre'));
      await tester.pumpAndSettle();
    }

    cloud.fail = const CloudFailure('last_owner', 'Eres el único dueño.');
    await borrar();
    expect(find.text('Eres el único dueño.'), findsOneWidget);
    expect(account.calls, isEmpty);

    cloud.fail = null;
    await borrar();
    expect(cloud.calls, <String>['organizaciones', 'olvidar', 'olvidar']);
    expect(account.calls, <String>['borrar secreta']);
    expect(find.text('Entra a Zero'), findsOneWidget);
  });
}
