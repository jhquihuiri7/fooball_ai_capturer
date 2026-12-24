/// La vista previa de la marca: pinta el gráfico de verdad, y otra vez cuando cambia.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/brand_preview.dart';
import 'package:football_ai_capture/src/graphics/brand_skin.dart';
import 'package:football_ai_capture/src/graphics/gala_brand.dart';
import 'package:football_ai_capture/src/graphics/scoreboard_painter.dart';

import '../zero_fonts.dart';

void main() {
  setUpAll(loadZeroFonts);
  tearDown(() => GalaBrand.use(BrandSkin.gala));

  testWidgets('sale con sus colores y su nombre en la franja', (WidgetTester tester) async {
    Future<CustomPaint> ver(BrandSkin skin) async {
      await tester.pumpWidget(
        MaterialApp(home: Center(child: BrandPreview(skin: skin, logo: null, name: 'Liga Barrial'))),
      );
      final Finder grafico = find.byWidgetPredicate(
        (Widget w) => w is CustomPaint && w.painter is ScoreboardPainter,
      );
      // Los logos se abren fuera del reloj de la prueba, y cada paso espera al anterior.
      for (int i = 0; i < 100 && grafico.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      return tester.widget<CustomPaint>(grafico);
    }

    final BrandSkin rojo = BrandSkin.derive(const Color(0xFFE3141F));
    final CustomPaint primera = await ver(BrandSkin.zero);
    expect((primera.painter! as ScoreboardPainter).state.stripTitle, 'Liga Barrial');
    final CustomPaint segunda = await ver(rojo);
    expect(GalaBrand.skin, rojo);
    expect(segunda.key, isNot(primera.key), reason: 'se pinta otra vez');
    expect(tester.takeException(), isNull);
  });
}
