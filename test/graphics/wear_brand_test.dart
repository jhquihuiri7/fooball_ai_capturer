/// La marca de la organización que transmite, puesta en el gráfico (A-05).
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/brand_shelf.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/graphics/brand_skin.dart';
import 'package:football_ai_capture/src/graphics/gala_brand.dart';
import 'package:football_ai_capture/src/graphics/overlay_raster.dart';
import 'package:football_ai_capture/src/graphics/wear_brand.dart';

import '../cloud/fake_zero_cloud.dart';
import '../zero_fonts.dart';
import 'brand_skin_test.dart' show partido;

void main() {
  setUpAll(loadZeroFonts);
  tearDown(() => GalaBrand.use(BrandSkin.gala));

  test('los colores que manda la nube, y los de Zero si no hay o no valen', () {
    expect(skinOf(const OrgBrand()), BrandSkin.zero);
    expect(skinOf(const OrgBrand(primary: 0xFFFFFFFF)), BrandSkin.zero, reason: 'el blanco es del visitante');
    expect(
      skinOf(OrgBrand.fromJson(<String, Object?>{'primary': '#0a1f5c', 'accent': '#ffc400', 'logo': null})),
      BrandSkin.derive(const ui.Color(0xFF0A1F5C), acento: const ui.Color(0xFFFFC400)),
    );
  });

  testWidgets('el logo guardado va en la esquina, y lo ya pintado se pinta otra vez', (WidgetTester t) async {
    await t.runAsync(() async {
      final Directory dir = Directory.systemTemp.createTempSync('marcas');
      addTearDown(() => dir.deleteSync(recursive: true));
      final BrandShelf shelf = BrandShelf(dir);
      const Org club = Org(id: 'a1', name: 'Club', isOwner: true, brand: OrgBrand(logo: '00112233445566aa'));
      final FakeZeroCloud cloud = FakeZeroCloud()
        ..png = File('test/graphics/reference/marca_logo.png').readAsBytesSync();
      await shelf.keep(cloud, club);

      final OverlayRaster raster = OverlayRaster(width: 640, height: 360);
      await raster.render(partido);
      await wearBrand(club, shelf);
      expect((GalaBrand.skin, (await GalaBrand.house()).width), (BrandSkin.zero, 300));
      await raster.render(partido);
      await raster.render(partido);
      expect(raster.rasterCount, 2, reason: 'una vez por marca');

      // Un fichero que no es una imagen no deja la emisión sin gráfico.
      cloud.png = <int>[1, 2, 3];
      const Org roto = Org(id: 'b2', name: 'Club', isOwner: true, brand: OrgBrand(logo: 'ffffffffffffffff'));
      await shelf.keep(cloud, roto);
      await wearBrand(roto, shelf);
      expect((await GalaBrand.house()).width, 163, reason: 'el de Zero');

      await wearBrand(null, shelf);
      expect((GalaBrand.skin, (await GalaBrand.house()).width), (BrandSkin.gala, 97));
    });
  });
}
