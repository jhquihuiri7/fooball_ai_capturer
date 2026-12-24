/// Los partidos terminados: cuáles salen y cómo se baja su grabación.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/matches_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';

import '../zero_fonts.dart';
import 'fake_zero_cloud.dart';
import 'match_fixture.dart';

void main() {
  setUpAll(loadZeroFonts);
  late List<String> abiertos;
  late List<String> copiados;

  Future<FakeZeroCloud> abrir(
    WidgetTester tester, {
    List<Broadcast>? matches,
    Size size = const Size(402, 874),
    PlatformException? sinSafari,
  }) async {
    lienzo(tester, size);
    abiertos = <String>[];
    copiados = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
      if (call.method == 'Clipboard.setData') copiados.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final FakeZeroCloud cloud = nubeConCanales(matches ?? partidosHechos());
    await tester.pumpWidget(
      MaterialApp(
        theme: zeroTheme(),
        home: MatchesPage(
          cloud: cloud,
          org: FakeZeroCloud.liga,
          openLink: (String url) async => sinSafari == null ? abiertos.add(url) : throw sinSafari,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return cloud;
  }

  for (final Size size in const <Size>[Size(402, 874), Size(320, 568)]) {
    testWidgets('se baja el que tiene grabación en ${size.width.toInt()}×${size.height.toInt()}', (
      WidgetTester tester,
    ) async {
      final FakeZeroCloud cloud = await abrir(tester, size: size);
      expect(
        find.text('Se cerró sola: llegó a su límite de horas. 8,5 GB. Se borra el 30 de diciembre.'),
        findsOneWidget,
      );
      expect(find.textContaining('Se está guardando la grabación'), findsOneWidget);
      expect(find.text('No hay grabación para bajar.'), findsOneWidget);
      expect(find.text('Prueba que se canceló'), findsNothing);
      await tocar(tester, 'Bajar');
      expect(cloud.calls, <String>['bajar c']);
      expect(abiertos, <String>['https://bucket.ejemplo/c.mp4']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('el enlace se copia para abrirlo en la computadora', (WidgetTester tester) async {
    await abrir(tester);
    await tocar(tester, 'Copiar el enlace');
    expect(copiados, <String>['https://bucket.ejemplo/c.mp4']);
    expect(find.textContaining('en menos de una hora'), findsOneWidget);
  });

  testWidgets('si no se puede, se dice', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrir(tester, sinSafari: PlatformException(code: 'browser'));
    await tocar(tester, 'Bajar');
    expect(find.textContaining('No pudimos abrir Safari'), findsOneWidget);
    cloud.failOn['bajar'] = const CloudFailure('no_recording', 'Este partido no tiene grabación.');
    await tocar(tester, 'Bajar');
    expect(find.text('Este partido no tiene grabación.'), findsOneWidget);
  });

  testWidgets('sin partidos todavía, dice qué saldrá aquí', (WidgetTester tester) async {
    await abrir(tester, matches: <Broadcast>[partido(BroadcastState.live)]);
    expect(find.textContaining('Aquí saldrán tus partidos'), findsOneWidget);
  });
}
