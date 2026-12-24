/// Los términos, la privacidad y las licencias de lo que Zero lleva de otros (IOS-136).
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/about/about_page.dart';
import 'package:football_ai_capture/src/about/third_party.dart';
import 'package:football_ai_capture/src/account/login_page.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';

import 'account/fake_account_service.dart';
import 'zero_fonts.dart';

void main() {
  setUpAll(loadZeroFonts);

  void configura(WidgetTester tester, {String site = ''}) {
    tester.view
      ..physicalSize = const Size(402 * 3, 1000 * 3)
      ..devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    const MethodChannel canal = MethodChannel('zero/cuentas');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      canal,
      (_) async => <String, String>{'site': site, 'version': '1.0.0 (201)'},
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, null));
  }

  Future<void> abre(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(MaterialApp(theme: zeroTheme(), home: page));
    await tester.pumpAndSettle();
  }

  testWidgets('dice qué versión es, y abre los términos y la privacidad en Safari', (WidgetTester tester) async {
    configura(tester, site: 'zero.example.com');
    final List<String> abiertas = <String>[];
    await abre(tester, AboutPage(openLink: (String url) async => abiertas.add(url)));

    expect(find.text('Versión 1.0.0 (201)'), findsOneWidget);
    await tester.tap(find.text('Términos'));
    await tester.tap(find.text('Política de privacidad'));
    await tester.pumpAndSettle();
    expect(abiertas, <String>['https://zero.example.com/terminos.html', 'https://zero.example.com/privacidad.html']);
  });

  testWidgets('si Safari no abre, dice dónde está la página', (WidgetTester tester) async {
    configura(tester, site: 'zero.example.com');
    await abre(tester, AboutPage(openLink: (_) async => throw PlatformException(code: 'browser')));
    await tester.tap(find.text('Términos'));
    await tester.pumpAndSettle();
    expect(find.text('No pudimos abrir Safari. La página es zero.example.com.'), findsOneWidget);
  });

  testWidgets('sin la web publicada no enlaza a nada, y las licencias están', (WidgetTester tester) async {
    configura(tester);
    await abre(tester, const AboutPage());
    expect(find.text('Términos'), findsNothing);
    expect(find.text('Política de privacidad'), findsNothing);
    expect(find.text('Licencias'), findsOneWidget);
  });

  testWidgets('al entrar se aceptan los términos solo si ya se pueden leer', (WidgetTester tester) async {
    final Finder aviso = find.textContaining('aceptas los términos');
    configura(tester);
    await abre(tester, LoginPage(account: FakeAccountService(), onSkip: () {}));
    expect(aviso, findsNothing);
    expect(find.text(aboutLabel), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    configura(tester, site: 'zero.example.com');
    await abre(tester, LoginPage(account: FakeAccountService(), onSkip: () {}));
    expect(aviso, findsOneWidget);
    await tester.ensureVisible(find.text(aboutLabel));
    await tester.tap(find.text(aboutLabel));
    await tester.pumpAndSettle();
    expect(find.text('Acerca de Zero'), findsOneWidget);
  });

  testWidgets('las licencias salen en español, con lo que no llega por un paquete de Dart', (
    WidgetTester tester,
  ) async {
    configura(tester);
    LicenseRegistry.reset();
    LicenseRegistry.addLicense(
      () => Stream<LicenseEntry>.value(const LicenseEntryWithLineBreaks(<String>['HaishinKit'], 'Texto de prueba')),
    );
    addTearDown(LicenseRegistry.reset);
    await abre(tester, const AboutPage());
    await tester.tap(find.text('Licencias'));
    await tester.pumpAndSettle();
    expect(find.text('Licencias'), findsOneWidget);
    expect(find.text('HaishinKit'), findsOneWidget);
    expect(find.text('1 licencia'), findsOneWidget);
  });

  group('lo que Zero lleva de otros', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final Set<String> nombres = <String>{for (final ThirdParty p in thirdParty) ...p.names};

    test('cada texto está dentro de la app, y el de SRT dice dónde está su código', () async {
      final List<LicenseEntry> todas = await thirdPartyLicenses().toList();
      expect(todas, hasLength(thirdParty.length));
      for (final LicenseEntry e in todas) {
        expect(e.paragraphs.length, greaterThan(3), reason: '${e.packages}');
      }
      final LicenseEntry srt = todas.singleWhere((LicenseEntry e) => e.packages.contains('SRT'));
      expect(srt.paragraphs.first.text, contains('github.com/Haivision/srt'));
    });

    test('una fuente nueva sin su licencia hace fallar esto', () {
      final Iterable<RegExpMatch> familias = RegExp(
        r'^ +- family: (.+)$',
        multiLine: true,
      ).allMatches(File('pubspec.yaml').readAsStringSync());
      expect(familias, isNotEmpty);
      for (final RegExpMatch f in familias) {
        expect(nombres, contains(f[1]!.trim()));
      }
    });

    test('y un paquete de Swift nuevo, también', () {
      final String fijados = File(
        'ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved',
      ).readAsStringSync();
      final Iterable<RegExpMatch> paquetes = RegExp(r'"identity" : "([^".]+)').allMatches(fijados);
      expect(paquetes, isNotEmpty);
      for (final RegExpMatch p in paquetes) {
        expect(nombres.map((String n) => n.toLowerCase()), contains(p[1]));
      }
    });
  });
}
