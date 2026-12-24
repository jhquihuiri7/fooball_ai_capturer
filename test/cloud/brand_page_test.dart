/// La marca de la organización: elegir los colores y el logo, y guardarlos.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/brand_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/graphics/brand_skin.dart';
import 'package:football_ai_capture/src/graphics/gala_brand.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../zero_fonts.dart';
import 'fake_zero_cloud.dart';
import 'match_fixture.dart';
import 'open_app.dart';

void main() {
  setUpAll(loadZeroFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  tearDown(() => GalaBrand.use(BrandSkin.gala));
  late CloudSession session;

  /// Abrir y preparar imágenes va por el motor, fuera del reloj de la prueba.
  Future<void> deVerdad(WidgetTester tester) async {
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
  }

  Future<FakeZeroCloud> abrir(
    WidgetTester tester, {
    Size size = const Size(402, 874),
    Future<Uint8List> Function()? pickImage,
  }) async {
    lienzo(tester, size);
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[FakeZeroCloud.liga]);
    session = CloudSession(conAna(), cloud);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: zeroTheme(),
        home: BrandPage(session: session, org: FakeZeroCloud.liga, pickImage: pickImage),
      ),
    );
    await deVerdad(tester);
    cloud.calls.clear();
    return cloud;
  }

  /// El color de la tarjeta [card]: 0, el suyo; 1, el segundo.
  Future<void> color(WidgetTester tester, String name, int card) async {
    final Finder swatch = find.bySemanticsLabel(name).at(card);
    await tester.ensureVisible(swatch);
    await tester.pump();
    await tester.tap(swatch);
    await deVerdad(tester);
  }

  for (final Size size in const <Size>[Size(402, 874), Size(320, 568)]) {
    testWidgets('los colores se ven y se guardan en ${size.width.toInt()}×${size.height.toInt()}', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      final FakeZeroCloud cloud = await abrir(tester, size: size);
      expect(find.text('SEGUNDO COLOR'), findsNothing, reason: 'primero, el suyo');
      expect(GalaBrand.skin, BrandSkin.zero);

      await color(tester, 'Azul marino', 0);
      await color(tester, 'Blanco', 0);
      expect(
        GalaBrand.skin,
        BrandSkin.derive(const Color(0xFF0A1F5C), acento: const Color(0xFFFFFFFF)),
        reason: 'la vista previa pinta con ellos',
      );
      await tocar(tester, 'Guardar');
      expect(cloud.calls, <String>['colores #0a1f5c #ffffff']);
      expect(session.org!.brand, const OrgBrand(primary: 0xFF0A1F5C, accent: 0xFFFFFFFF));
      expect(find.textContaining('Guardado'), findsOneWidget);

      await tocar(tester, 'El de Zero');
      await tocar(tester, 'Guardar');
      expect(cloud.calls.last, 'colores null null');
      semantics.dispose();
    });
  }

  testWidgets('un color por su código, y el blanco no vale de primero', (WidgetTester tester) async {
    final FakeZeroCloud cloud = await abrir(tester);
    for (final (String code, String says) in const <(String, String)>[
      ('#FFFFFF', 'El blanco ya es del equipo visitante'),
      ('rojo', 'no es un color'),
    ]) {
      await tocar(tester, 'Otro');
      await tester.enterText(find.byType(TextField), code);
      await tocar(tester, 'Usar');
      expect(find.textContaining(says), findsOneWidget);
    }
    await tocar(tester, 'Otro');
    await tester.enterText(find.byType(TextField), '#112233');
    await tocar(tester, 'Usar');
    await tocar(tester, 'Guardar');
    expect(cloud.calls, <String>['colores #112233 null']);
  });

  testWidgets('el logo se elige, se prepara, se guarda y se quita', (WidgetTester tester) async {
    Uint8List elegida = Uint8List(0);
    final FakeZeroCloud cloud = await abrir(tester, pickImage: () async => elegida);
    await tocar(tester, 'Elegir una imagen');
    expect(find.text('Quitar'), findsNothing, reason: 'no eligió ninguna');

    elegida = Uint8List.fromList(<int>[1, 2, 3]);
    await tocar(tester, 'Elegir una imagen');
    await deVerdad(tester);
    expect(find.textContaining('no se puede leer'), findsOneWidget);

    elegida = File('test/graphics/reference/marca_logo.png').readAsBytesSync();
    await tocar(tester, 'Elegir una imagen');
    await deVerdad(tester);
    expect((await GalaBrand.house()).width, 300, reason: 'ya está en la vista previa');
    await tocar(tester, 'Guardar');
    expect(cloud.calls.single, 'poner-logo ${cloud.png.length}');
    expect(session.org!.brand.logo, isNotNull);

    await tocar(tester, 'Quitar');
    await tocar(tester, 'Guardar');
    expect(cloud.calls.last, 'poner-logo null');
    expect(session.org!.brand.logo, isNull);
  });
}
