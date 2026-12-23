/// Dibuja las pantallas de la cuenta para verlas sin un iPhone. No compara nada:
/// `flutter test --update-goldens tools/capturas_cuentas_test.dart` → `tools/capturas/`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/account/account_page.dart';
import 'package:football_ai_capture/src/account/login_page.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';

import '../test/account/fake_account_service.dart';
import '../test/zero_fonts.dart';

void main() {
  setUpAll(loadZeroFonts);
  final Map<String, Widget> pantallas = <String, Widget>{
    'entrar': LoginPage(account: FakeAccountService(), onSkip: () {}),
    'cuenta': AccountPage(account: FakeAccountService(signedIn: FakeAccountService.ana)),
  };
  for (final MapEntry<String, Widget> p in pantallas.entries) {
    testWidgets(p.key, (WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(804, 1748)
        ..devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: zeroTheme(), debugShowCheckedModeBanner: false, home: p.value),
      );
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('capturas/${p.key}.png'));
    });
  }
}
