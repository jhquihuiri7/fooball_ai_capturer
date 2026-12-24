/// La marca Gala Sports del gráfico (ADR 0026), portada de tools/brand.py del repo
/// football-ai: los tokens de color, las dos familias, el corte a -30°, el escudo
/// genérico, la sombra-grafismo y el logo de quien transmite.
///
/// Todo lo que tiene número sale de OverlaySpec: aquí no se teclea ninguna medida ni
/// ningún color que exista allí.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../generated/overlay_spec.g.dart';
import 'brand_skin.dart';
import 'py_round.dart';

/// Los colores de un equipo: el relleno, el mismo para escribir sobre oscuro, y la tinta de lo
/// que va encima.
typedef SideColours = ({Color fill, Color text, Color ink});

abstract final class GalaBrand {
  static BrandSkin _skin = BrandSkin.gala;
  static ui.Image? _logo;
  static int _rev = 0;

  /// Sube con cada [use]: es lo que obliga a pintar otra vez lo que ya estaba pintado.
  static int get rev => _rev;

  /// Los colores de quien transmite (A-05).
  static BrandSkin get skin => _skin;

  /// Pinta desde ahora con la marca de otra organización. Un programa, una marca: se pone antes de
  /// salir. Sin [logo] va el de Zero, y el isotipo en Gala Sports.
  static void use(BrandSkin skin, {ui.Image? logo}) {
    _skin = skin;
    _logo = logo;
    _rev++;
  }

  static bool get _gala => identical(_skin, BrandSkin.gala);

  /// El local lleva el principal de la organización; el visitante, blanco.
  static SideColours side(bool home) => home
      ? (fill: skin.principal, text: skin.principalTexto, ink: skin.sobrePrincipal)
      : (fill: token('blanco'), text: token('blanco'), ink: token('azul-profundo'));

  /// Un token de la paleta por su nombre en el sistema («teal-electrico»…).
  static Color token(String nombre) => Color(OverlaySpec.brandArgb[nombre]!);

  /// Px de desplazamiento horizontal por px de alto del corte (tan 30°).
  static final double inclinacion =
      math.tan(OverlaySpec.scoreboard['skew_deg']! * math.pi / 180);

  /// Eje `opsz` de Inter fijo en su valor por defecto, como el woff2 del sistema y la
  /// referencia de Pillow.
  static const double interOpticalSize = 14;

  static const String isotipoAsset = 'assets/brand/gala-sports-isotipo.png';

  /// Los dos anillos, el logo de quien no ha puesto el suyo, y los anillos con la palabra, la marca
  /// pequeña del video de un cliente. Son los de `tools/assets` de football-ai.
  static const String zeroLogoAsset = 'assets/brand/zero-simbolo.png';
  static const String zeroMarkAsset = 'assets/brand/zero-marca.png';

  /// El estilo de la marca: `display` es Barlow Condensed y `sans`, Inter variable,
  /// que necesita el eje de peso explícito (Flutter no lo deduce de `fontWeight`).
  static TextStyle text(String familia, int peso, double size, {Color? color}) {
    final FontWeight weight = FontWeight.values[(peso ~/ 100) - 1];
    return TextStyle(
      fontFamily: OverlaySpec.fontFamilies[familia],
      fontWeight: weight,
      fontSize: size,
      color: color,
      fontVariations: familia == 'sans'
          ? <ui.FontVariation>[
              ui.FontVariation('wght', peso.toDouble()),
              const ui.FontVariation('opsz', interOpticalSize),
            ]
          : null,
    );
  }

  /// La caja (x, y, w, h) cortada a -30°, como `gs-sesgo`: arriba se desplaza a la
  /// derecha y abajo a la izquierda, alrededor de `centerY` (por defecto, su centro).
  static Path skewed(double x, double y, double w, double h, {double? centerY}) {
    final double c = centerY ?? y + h / 2;
    final double arriba = (c - y) * inclinacion, abajo = (y + h - c) * inclinacion;
    return Path()
      ..addPolygon(<Offset>[
        Offset(x + arriba, y),
        Offset(x + w + arriba, y),
        Offset(x + w - abajo, y + h),
        Offset(x - abajo, y + h),
      ], true);
  }

  /// Relleno sólido, o degradado vertical de `top` a `bottom` a lo alto de `box`: el
  /// `linear-gradient(180deg, …)` del sistema, que tras el corte sigue vertical.
  static Paint fill(Color top, {Color? bottom, Rect? box}) {
    final Paint p = Paint()..color = top;
    if (bottom != null && box != null) {
      p.shader = ui.Gradient.linear(box.topCenter, box.bottomCenter, <Color>[top, bottom]);
    }
    return p;
  }

  /// La sombra-grafismo de `silueta`: negra a `alpha`, desenfocada y bajada.
  static void shadow(Canvas c, Path silueta, double alpha, double escala) {
    final Map<String, int> sb = OverlaySpec.scoreboard;
    final Paint p = Paint()
      ..color = Color.fromRGBO(0, 0, 0, alpha)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, sb['shadow_blur']! / 2 * escala);
    c.save();
    c.translate(0, (sb['shadow_dy']! * escala).roundToDouble());
    c.drawPath(silueta, p);
    c.restore();
  }

  // ---------------- el escudo genérico ----------------

  static double _escudoEscala(Rect box) => math.min(
      box.width / OverlaySpec.crest['box_w']!, box.height / OverlaySpec.crest['box_h']!);

  static Offset _escudoOrigen(Rect box, double escala) => Offset(
      (box.left + box.right - OverlaySpec.crest['box_w']! * escala) / 2,
      (box.top + box.bottom - OverlaySpec.crest['box_h']! * escala) / 2);

  /// La silueta del escudo dentro de `box`, centrada y sin deformar.
  static Path crestPath(Rect box) {
    final double e = _escudoEscala(box);
    final Offset o = _escudoOrigen(box, e);
    return Path()
      ..addPolygon(<Offset>[
        for (final (double x, double y) in OverlaySpec.crestShape) Offset(o.dx + x * e, o.dy + y * e),
      ], true);
  }

  /// El escudo: relleno azul profundo y filo del color del equipo. Las siglas, aparte.
  static void paintCrest(Canvas c, Rect box, Color edge) {
    final Path silueta = crestPath(box);
    c.drawPath(silueta, Paint()..color = token('azul-profundo'));
    c.drawPath(
      silueta,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = OverlaySpec.crest['stroke']! * _escudoEscala(box),
    );
  }

  /// El escudo de un equipo en `box` (ADR 0028): el suyo, entero, sin deformar y centrado,
  /// si lo hay; si no, el genérico de [paintCrest]. Devuelve si fue el genérico: solo ese
  /// lleva las siglas encima, que pone quien llama (`brand.team_crest` de football-ai).
  static bool paintTeamCrest(Canvas c, Rect box, Color edge, ui.Image? logo) {
    if (logo == null) {
      paintCrest(c, box, edge);
      return true;
    }
    contain(c, logo, box);
    return false;
  }

  /// [img] entera dentro de [box], centrada y sin deformar.
  static void contain(Canvas c, ui.Image img, Rect box, {Paint? paint}) {
    final double e = math.min(box.width / img.width, box.height / img.height);
    c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromCenter(center: box.center, width: img.width * e, height: img.height * e),
      // Muy reducida va con mipmaps: `high` a secas deja los bordes a dientes.
      (paint ?? Paint())..filterQuality = e < 0.5 ? FilterQuality.medium : FilterQuality.high,
    );
  }

  /// Dónde van centradas las siglas del escudo dentro de `box`.
  static Offset crestInitialsCenter(Rect box) {
    final double e = _escudoEscala(box);
    return Offset(box.center.dx, _escudoOrigen(box, e).dy + OverlaySpec.crest['initials_y']! * e);
  }

  /// Las siglas: las tres primeras letras de una sola palabra, o las iniciales (hasta
  /// tres) de varias. «BELLAVISTA» → «BEL», «U. CATÓLICA» → «UC».
  static String crestInitials(String name) {
    final List<String> palabras =
        name.toUpperCase().split(RegExp(r'\s+')).where((String p) => p.isNotEmpty).toList();
    if (palabras.isEmpty) return '';
    if (palabras.length == 1) {
      final String p = palabras.first;
      return p.length <= 3 ? p : p.substring(0, 3);
    }
    final String iniciales = palabras.map((String p) => p[0]).join();
    return iniciales.length <= 3 ? iniciales : iniciales.substring(0, 3);
  }

  // ---------------- los logos ----------------

  static final Map<String, ui.Image> _assets = <String, ui.Image>{};

  /// Decodificados una vez por proceso: el marcador se repinta cada segundo.
  static Future<ui.Image> _asset(String ruta) async {
    final ui.Image? hecho = _assets[ruta];
    if (hecho != null) return hecho;
    final ByteData datos = await rootBundle.load(ruta);
    final ui.Codec codec = await ui.instantiateImageCodec(datos.buffer.asUint8List());
    final ui.Image imagen = (await codec.getNextFrame()).image;
    codec.dispose();
    return _assets[ruta] = imagen;
  }

  static Future<ui.Image> isotipo() => _asset(isotipoAsset);

  /// La marca pequeña de Zero.
  static Future<ui.Image> zeroMark() => _asset(zeroMarkAsset);

  /// El logo de quien transmite: el de la organización o, si no ha puesto ninguno, el de Zero.
  static Future<ui.Image> house() async => _logo ?? await _asset(_gala ? isotipoAsset : zeroLogoAsset);

  static int _width(int w, int h, int alto) => math.max(1, pyRound(w * alto / h));

  /// Su ancho a [alto] px, como `brand.house_logo` de Python.
  static int houseWidth(int alto) {
    final ui.Image? l = _logo;
    if (l != null) return _width(l.width, l.height, alto);
    if (_gala) return _width(OverlaySpec.strip['logo_src_w']!, OverlaySpec.strip['logo_src_h']!, alto);
    final Map<String, int> sb = OverlaySpec.scoreboard;
    return _width(sb['zero_logo_src_w']!, sb['zero_logo_src_h']!, alto);
  }

  static int zeroMarkWidth(int alto) =>
      _width(OverlaySpec.scoreboard['zero_mark_src_w']!, OverlaySpec.scoreboard['zero_mark_src_h']!, alto);

  /// Si va la marca pequeña de Zero: en el video de un cliente, salvo que la esquina ya enseñe el logo
  /// de Zero porque él no ha puesto el suyo.
  static bool needsZeroMark({required bool houseShown}) => !_gala && (_logo != null || !houseShown);

  /// La marca con la sombra-grafismo debajo, para que se lea sobre la cancha.
  static void paintZeroMark(Canvas c, ui.Image mark, Rect box, double escala) {
    final Map<String, int> sb = OverlaySpec.scoreboard;
    final double sigma = sb['shadow_blur']! / 2 * escala;
    contain(
      c,
      mark,
      box.translate(0, (sb['shadow_dy']! * escala).roundToDouble()),
      paint: Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal)
        ..colorFilter = ui.ColorFilter.mode(
            Color.fromRGBO(0, 0, 0, sb['shadow_alpha_pct']! / 100), BlendMode.srcIn),
    );
    contain(c, mark, box);
  }
}
