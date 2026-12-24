/// Viste el gráfico con la marca de la organización que transmite (A-05).
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:football_ai_capture/src/cloud/brand_shelf.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/graphics/brand_skin.dart';
import 'package:football_ai_capture/src/graphics/gala_brand.dart';

/// Los papeles que salen de los colores de [brand]; los de Zero si no ha puesto ninguno.
BrandSkin skinOf(OrgBrand brand) {
  final int? primary = brand.primary, accent = brand.accent;
  if (primary == null || BrandSkin.tooWhite(ui.Color(primary))) return BrandSkin.zero;
  return BrandSkin.derive(ui.Color(primary), acento: accent == null ? null : ui.Color(accent));
}

/// Los colores, ya; el logo, en cuanto se lee del iPhone. Sin organización, Gala Sports: es el QR
/// Soporte de siempre.
Future<void> wearBrand(Org? org, BrandShelf shelf) async {
  final BrandSkin skin = org == null ? BrandSkin.gala : skinOf(org.brand);
  GalaBrand.use(skin);
  final int mine = GalaBrand.rev;
  final File? file = org == null ? null : shelf.logoOf(org);
  if (file == null) return;
  try {
    final ui.Codec codec = await ui.instantiateImageCodec(await file.readAsBytes());
    final ui.Image logo = (await codec.getNextFrame()).image;
    codec.dispose();
    // Mientras se leía pudo empezar otra.
    if (GalaBrand.rev == mine) GalaBrand.use(skin, logo: logo);
  } on Exception {
    // Un fichero que no se lee: va el logo de Zero.
  }
}
