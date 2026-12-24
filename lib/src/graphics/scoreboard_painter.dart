/// El gráfico del programa en Dart (IOS-45, con la marca Gala Sports de IOS-100),
/// portado de build_overlay en tools/overlay_preview.py del repo football-ai.
///
/// El marcador es el `Scoreboard` del sistema de diseño arriba a la izquierda (ADR
/// 0026): una fila de estado (EN VIVO, la competición y el reloj) y debajo la barra
/// cortada a -30° con escudos, nombres y goles. Arriba a la derecha, el logo de
/// quien transmite; abajo, la franja con su imagen, su texto y el hueco vendible.
///
/// Medir y dibujar salen de la MISMA medición (`ScoreboardLayout`), como en la
/// referencia: dos aritméticas divergirían al primer retoque. Las medidas vienen de
/// OverlaySpec; aquí no se teclea ninguna que exista allí.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../constants.dart';
import '../generated/overlay_spec.g.dart';
import 'gala_brand.dart';
import 'goal_banner_painter.dart';
import 'py_round.dart';

/// Lo que el marcador enseña. Valor puro: dos estados iguales pintan lo mismo, y
/// es lo que decide si hay que volver a rasterizar.
@immutable
class ScoreboardState {
  const ScoreboardState({
    required this.competition,
    required this.home,
    required this.away,
    required this.homeGoals,
    required this.awayGoals,
    required this.clockS,
    required this.live,
    required this.cameraMode,
    this.stripVisible = true,
    this.stripTitle = OverlaySpec.stripTitleDefault,
    this.stripSubtitle = OverlaySpec.stripSubtitleDefault,
    this.stripImageRev,
    this.iconRev,
    this.homeCrestRev,
    this.awayCrestRev,
    this.scoreboard = true,
    this.hidden = const <String>{},
    this.lowerThirdTitle,
    this.lowerThirdSubtitle = '',
    this.goal,
  });

  /// La barra, la competición y el reloj (ADR 0032). Sin ellos, EN VIVO sube arriba a la
  /// izquierda: es también el gráfico del espectáculo (ADR 0031).
  final bool scoreboard;

  /// Los de [onAirElements] que el operador apagó (enmienda del ADR 0032 del 2026-10-31):
  /// no se pintan y lo demás no se mueve, salvo EN VIVO, que sube si no queda nada del
  /// marcador, y la esquina, que se ciñe a lo que lleva.
  final Set<String> hidden;

  /// El título del rótulo al aire (ADR 0031), o null sin rótulo; y su subtítulo.
  final String? lowerThirdTitle;
  final String lowerThirdSubtitle;

  /// El gol que se celebra y el punto de su animación (ADR 0032), o null.
  final GoalBanner? goal;

  final String competition;
  final String home;
  final String away;
  final int homeGoals;
  final int awayGoals;
  final int clockS;
  final bool live;
  final String cameraMode;

  /// La franja fuera (ADR 0027: en el programa va oculta salvo cuando el operador la saca).
  final bool stripVisible;

  /// Lo que dice la franja (enmienda del ADR 0027 del 2026-10-16): un título y un
  /// subtítulo, que puede ir vacío.
  final String stripTitle;
  final String stripSubtitle;

  /// La versión de la imagen de la franja, o null sin imagen.
  final int? stripImageRev;

  /// La versión del icono del campeonato si hay; null sin icono. Cambiarla obliga a
  /// rasterizar de nuevo aunque lo demás sea igual.
  final int? iconRev;

  /// La versión del escudo de cada equipo (ADR 0028), o null con el genérico: como
  /// `iconRev`, cambiarla obliga a rasterizar de nuevo.
  final int? homeCrestRev;
  final int? awayCrestRev;

  String get clockText =>
      '${(clockS ~/ 60).toString().padLeft(2, '0')}:${(clockS % 60).toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is ScoreboardState &&
      other.competition == competition &&
      other.home == home &&
      other.away == away &&
      other.homeGoals == homeGoals &&
      other.awayGoals == awayGoals &&
      other.clockS == clockS &&
      other.live == live &&
      other.cameraMode == cameraMode &&
      other.stripVisible == stripVisible &&
      other.stripTitle == stripTitle &&
      other.stripSubtitle == stripSubtitle &&
      other.stripImageRev == stripImageRev &&
      other.iconRev == iconRev &&
      other.homeCrestRev == homeCrestRev &&
      other.awayCrestRev == awayCrestRev &&
      other.scoreboard == scoreboard &&
      setEquals(other.hidden, hidden) &&
      other.lowerThirdTitle == lowerThirdTitle &&
      other.lowerThirdSubtitle == lowerThirdSubtitle &&
      other.goal == goal;

  @override
  int get hashCode => Object.hash(competition, home, away, homeGoals, awayGoals, clockS, live, cameraMode,
      stripVisible, stripTitle, stripSubtitle, stripImageRev, iconRev, homeCrestRev, awayCrestRev,
      scoreboard, Object.hashAllUnordered(hidden), lowerThirdTitle, lowerThirdSubtitle, goal);
}

/// Las cajas que mide `_measureScoreboard` de cada elemento del marcador.
const Map<String, List<String>> _elementBoxes = <String, List<String>>{
  'competition': <String>['competition'],
  'bar': <String>['bug', 'home_crest', 'home_name', 'home_score', 'away_score', 'away_name', 'away_crest'],
  'clock': <String>['clock'],
};

/// Opacidad del separador del hueco vendible: el `linea` del sistema sobre oscuro.
const double _lineaAlfa = 0.28;

Color _palette(String nombre) => Color(OverlaySpec.colorsArgb[nombre]!);
int _sb(String clave) => OverlaySpec.scoreboard[clave]!;
int _st(String clave) => OverlaySpec.strip[clave]!;
final RegExp _digito = RegExp(r'\d');

/// La geometría del gráfico, medida una vez sobre el tamaño de salida.
class ScoreboardLayout {
  ScoreboardLayout._(this.width, this.height, this.state, this.sponsorSlots, this.stripImageSize, this.s);

  /// Mide el gráfico para `state` sobre un lienzo de `width`×`height`; `stripImageSize` es
  /// el tamaño de la imagen de la franja, si la hay.
  factory ScoreboardLayout.measure(
    int width,
    int height,
    ScoreboardState state, {
    bool sponsorSlots = true,
    Size? stripImageSize,
  }) {
    final ScoreboardLayout l = ScoreboardLayout._(
      width,
      height,
      state,
      sponsorSlots,
      stripImageSize,
      width / OverlaySpec.refWidth,
    );
    l._measure();
    return l;
  }

  final int width;
  final int height;
  final ScoreboardState state;
  final bool sponsorSlots;
  final Size? stripImageSize;

  /// Escala sobre 1920 de ancho.
  final double s;

  /// Cajas por elemento, en píxeles de salida: las mismas claves que boxes.json.
  final Map<String, Rect> boxes = <String, Rect>{};

  /// Los de [onAirElements] que se pintan: los no apagados, sin el marcador si no va, sin EN
  /// VIVO si no se emite y sin la copa si no hay icono (el `shown` de la referencia).
  final Set<String> shown = <String>{};
  final Map<String, TextStyle> _fonts = <String, TextStyle>{};
  final Map<String, double> _v = <String, double>{};

  int px(double v) => pyRound(v * s);

  /// Una medida del marcador o de la franja de OverlaySpec, ya escalada.
  double sb(String clave) => px(_sb(clave).toDouble()).toDouble();
  double st(String clave) => px(_st(clave).toDouble()).toDouble();

  TextStyle font(String nombre) => _fonts[nombre]!;

  /// `int(draw.textlength(...))`: el avance, truncado como en la referencia.
  double textWidth(String text, String fuente) {
    final TextPainter tp = TextPainter(
      text: TextSpan(text: text, style: font(fuente)),
      textDirection: TextDirection.ltr,
    )..layout();
    final double ancho = tp.width.floorToDouble();
    tp.dispose();
    return ancho;
  }

  /// La celda de las cifras tabulares: el dígito más ancho.
  double digitCell(String fuente) {
    double celda = 0;
    for (int d = 0; d <= 9; d++) {
      celda = math.max(celda, textWidth('$d', fuente));
    }
    return celda;
  }

  /// El ancho de `text` con cada dígito en su celda, como `_tabular_width`.
  double tabularWidth(String text, String fuente) {
    final double celda = digitCell(fuente);
    double total = 0;
    for (final String c in text.split('')) {
      total += _digito.hasMatch(c) ? celda : textWidth(c, fuente);
    }
    return total;
  }

  double v(String clave) => _v[clave]!;

  String get home => state.home.toUpperCase();
  String get away => state.away.toUpperCase();
  String get competition => state.competition.toUpperCase();
  String get cameraMode => state.cameraMode.toUpperCase();

  void _measure() {
    for (final MapEntry<String, int> e in OverlaySpec.fontSizes.entries) {
      _fonts[e.key] = GalaBrand.text(OverlaySpec.fontFaces[e.key]!,
          OverlaySpec.fontWeights[e.key]!, px(e.value.toDouble()).toDouble());
    }

    shown
      ..addAll(onAirElements)
      ..removeAll(state.hidden);
    if (!state.scoreboard) shown.removeAll(scoreboardElements);
    if (!state.live) shown.remove('live');
    if (state.iconRev == null) shown.remove('championship');

    // La esquina de arriba a la derecha: el icono de la copa y el logo de la casa, pegados al
    // margen. Sale con marcador o sin él; si el operador apaga los dos, no hay chip.
    final double yEstado = sb('top_y'), eh = sb('status_h');
    final double pad = sb('corner_pad');
    final int alto = px(_sb('corner_logo_h').toDouble());
    final double derecha = width - sb('margin') - pad;
    double izquierda = derecha;
    if (shown.contains('broadcaster')) {
      final int casaW = GalaBrand.houseWidth(alto);
      boxes['broadcaster'] = Rect.fromLTRB(derecha - casaW, yEstado + pad, derecha, yEstado + pad + alto);
      izquierda = derecha - casaW;
    }
    if (shown.contains('championship')) {
      final double copaX1 = shown.contains('broadcaster') ? izquierda - sb('corner_gap') : izquierda;
      boxes['championship'] = Rect.fromLTRB(copaX1 - alto, yEstado + pad, copaX1, yEstado + pad + alto);
      izquierda = copaX1 - alto;
    }
    if (izquierda < derecha) {
      boxes['corner'] = Rect.fromLTRB(izquierda - pad, yEstado, width - sb('margin'), yEstado + alto + 2 * pad);
    }
    // La marca pequeña de Zero, en el video de un cliente: debajo de la esquina, o en su sitio.
    if (GalaBrand.needsZeroMark(houseShown: shown.contains('broadcaster'))) {
      final int zeroH = px(_sb('zero_mark_h').toDouble());
      final double arriba = (boxes['corner']?.bottom ?? yEstado - sb('zero_mark_gap')) + sb('zero_mark_gap');
      final double borde = width - sb('margin');
      boxes['zero'] = Rect.fromLTRB(borde - GalaBrand.zeroMarkWidth(zeroH), arriba, borde, arriba + zeroH);
    }

    final double liveW = sb('live_pad_l') +
        sb('live_dot') +
        sb('live_gap') +
        sb('live_pad_r') +
        textWidth(OverlaySpec.scoreboardTexts['live']!, 'live');
    if (shown.intersection(scoreboardElements).isNotEmpty) {
      // Lo que el operador apaga se queda sin caja; lo demás no se mueve.
      _measureScoreboard(liveW, live: shown.contains('live'));
      for (final String elemento in scoreboardElements.difference(shown)) {
        _elementBoxes[elemento]!.forEach(boxes.remove);
      }
    } else if (shown.contains('live')) {
      // Sin marcador (el espectáculo, o el marcador apagado), EN VIVO sube arriba a la
      // izquierda, centrado con la esquina aunque no se vea (ADR 0031 y 0032).
      final double cy = yEstado + pad + alto / 2;
      final double x = px(OverlaySpec.margin.toDouble()).toDouble();
      boxes['live'] = Rect.fromLTRB(x, cy - eh / 2, x + liveW, cy + eh / 2);
    }
    if (state.lowerThirdTitle != null) {
      _measureLowerThird();
    }
    if (state.stripVisible) {
      _measureStrip();
    }
  }

  /// Una medida del rótulo de OverlaySpec, ya escalada.
  double lt(String clave) => px(OverlaySpec.lowerThird[clave]!.toDouble()).toDouble();

  /// El título y el subtítulo del rótulo como caben (recortados con puntos si no).
  String ltTitle = '';
  String ltSubtitle = '';

  /// El rótulo (ADR 0031), como `_measure_lower_third`: las dos barras comparten el corte de
  /// -30° alrededor del centro del bloque, así que su filo izquierdo es una sola línea.
  void _measureLowerThird() {
    final bool haySub = state.lowerThirdSubtitle.trim().isNotEmpty;
    final double th = lt('title_h'), sh = haySub ? lt('sub_h') : 0;
    final double abajo = (height - px(OverlaySpec.stripHeight.toDouble()) - px(OverlaySpec.lowerThird['gap']!.toDouble()))
        .toDouble();
    final double arriba = abajo - th - sh;
    final double centro = (arriba + abajo) / 2;
    final double x0 = px(OverlaySpec.margin.toDouble()) + (abajo - arriba) / 2 * GalaBrand.inclinacion;
    final double cuerpoX = x0 + sb('tip_w') - sb('tip_overlap');
    final double pad = lt('pad_x');
    final double hueco = lt('max_w') - 2 * pad;
    ltTitle = fitWidth(state.lowerThirdTitle!.toUpperCase(), 'lt_title', hueco);
    double ancho = textWidth(ltTitle, 'lt_title');
    if (haySub) {
      ltSubtitle = fitWidth(state.lowerThirdSubtitle, 'lt_subtitle', hueco);
      ancho = math.max(ancho, textWidth(ltSubtitle, 'lt_subtitle'));
    }
    final double cuerpoW = math.min(lt('max_w'), math.max(lt('min_w'), ancho + 2 * pad));
    boxes['lt_tip'] = GalaBrand.skewed(x0, arriba, sb('tip_w'), th, centerY: centro).getBounds();
    boxes['lt_title_bar'] = GalaBrand.skewed(cuerpoX, arriba, cuerpoW, th, centerY: centro).getBounds();
    double borde(double y) => cuerpoX + (centro - y) * GalaBrand.inclinacion;
    final double ty = arriba + th / 2;
    double mitad = px(OverlaySpec.fontSizes['lt_title']!.toDouble()) / 2;
    final double tx = borde(ty) + pad;
    boxes['lt_title'] = Rect.fromLTRB(tx, ty - mitad, tx + textWidth(ltTitle, 'lt_title'), ty + mitad);
    _v.addAll(<String, double>{
      'lt_top': arriba,
      'lt_bottom': abajo,
      'lt_center': centro,
      'lt_x0': x0,
      'lt_body_x': cuerpoX,
      'lt_body_w': cuerpoW,
      'lt_title_x': tx,
      'lt_title_y': ty,
    });
    if (haySub) {
      boxes['lt_sub_bar'] = GalaBrand.skewed(cuerpoX, arriba + th, cuerpoW, sh, centerY: centro).getBounds();
      final double sy = arriba + th + sh / 2;
      mitad = px(OverlaySpec.fontSizes['lt_subtitle']!.toDouble()) / 2;
      final double sx = borde(sy) + pad;
      boxes['lt_subtitle'] = Rect.fromLTRB(sx, sy - mitad, sx + textWidth(ltSubtitle, 'lt_subtitle'), sy + mitad);
      _v.addAll(<String, double>{'lt_sub_x': sx, 'lt_sub_y': sy});
    }
  }

  /// El marcador: el `Scoreboard` del sistema. Con `live`, EN VIVO debajo.
  void _measureScoreboard(double liveW, {required bool live}) {
    final double homeW = textWidth(home, 'team'), awayW = textWidth(away, 'team');
    final double glW = math.max(
        sb('goal_min_w'), textWidth('${state.homeGoals}', 'score') + 2 * sb('goal_pad_x'));
    final double guionW = textWidth('-', 'score');
    final double visitaW =
        guionW + sb('goal_dash_gap') + textWidth('${state.awayGoals}', 'score');
    final double gvW = math.max(sb('goal_min_w'), visitaW + 2 * sb('goal_pad_x'));
    final double gap = sb('row_gap'), crestW = sb('crest_w'), crestH = sb('crest_h');
    final double filaW =
        2 * crestW + 4 * gap + homeW + awayW + 2 * sb('goals_margin') + glW + gvW;
    final double bodyW = filaW + 2 * sb('body_pad_x');
    final double tipIn = sb('tip_w') - sb('tip_overlap');
    final double barW = bodyW + 2 * tipIn;

    final double compW = textWidth(competition, 'comp') + 2 * sb('chip_pad_x');
    final double clockW = tabularWidth(state.clockText, 'clock') + 2 * sb('clock_pad_x');

    // La barra se corta a -30°: abajo sobresale `sesgo` a la izquierda, y ese pico es el
    // que toca el margen.
    final double bh = sb('bar_h'), eh = sb('status_h');
    final double sesgo = bh / 2 * GalaBrand.inclinacion;
    final double x0 = sb('margin') + sesgo;
    final double yEstado = sb('top_y');
    final double yBarra = yEstado + eh + sb('status_to_bar');
    final double cy = yBarra + bh / 2;

    // Encima de la barra, la competición; el reloj, a su derecha; EN VIVO, debajo
    // (enmienda del ADR 0026 del 2026-10-16).
    final double ex = x0 + sb('status_pad_x');
    boxes['competition'] = Rect.fromLTRB(ex, yEstado, ex + compW, yEstado + eh);
    final double relojX = x0 + barW + sb('clock_gap');
    boxes['clock'] = Rect.fromLTRB(relojX - sesgo, yBarra, relojX + clockW + sesgo, yBarra + bh);
    if (live) {
      final double yVivo = yBarra + bh + sb('live_below');
      boxes['live'] = Rect.fromLTRB(ex, yVivo, ex + liveW, yVivo + eh);
    }

    final double rx = x0 + tipIn + sb('body_pad_x');
    final double homeX = rx + crestW + gap;
    final double glX = homeX + homeW + gap + sb('goals_margin');
    final double gvX = glX + glW;
    final double awayX = gvX + gvW + sb('goals_margin') + gap;
    final double crestAwayX = awayX + awayW + gap;
    final double mitadTeam = px(OverlaySpec.fontSizes['team']!.toDouble()) / 2;
    boxes['bug'] = Rect.fromLTRB(x0 - sesgo, yBarra, x0 + barW + sesgo, yBarra + bh);
    boxes['home_crest'] = Rect.fromLTRB(rx, cy - crestH / 2, rx + crestW, cy + crestH / 2);
    boxes['home_name'] = Rect.fromLTRB(homeX, cy - mitadTeam, homeX + homeW, cy + mitadTeam);
    boxes['home_score'] = Rect.fromLTRB(glX - sesgo, yBarra, glX + glW + sesgo, yBarra + bh);
    boxes['away_score'] = Rect.fromLTRB(gvX - sesgo, yBarra, gvX + gvW + sesgo, yBarra + bh);
    boxes['away_name'] = Rect.fromLTRB(awayX, cy - mitadTeam, awayX + awayW, cy + mitadTeam);
    boxes['away_crest'] =
        Rect.fromLTRB(crestAwayX, cy - crestH / 2, crestAwayX + crestW, cy + crestH / 2);
    _v.addAll(<String, double>{
      'x0': x0,
      'y_barra': yBarra,
      'bh': bh,
      'cy_barra': cy,
      'cy_estado': yEstado + eh / 2,
      'bar_w': barW,
      'body_w': bodyW,
      'tip_in': tipIn,
      'gl_x': glX,
      'gl_w': glW,
      'gv_x': gvX,
      'gv_w': gvW,
      'visita_w': visitaW,
      'guion_w': guionW,
      'home_x': homeX,
      'away_x': awayX,
      'clock_x': relojX,
      'clock_w': clockW,
    });
  }

  /// La barra de patrocinio: la franja de abajo con su imagen, su título y su subtítulo.
  void _measureStrip() {
    final double sh = px(OverlaySpec.stripHeight.toDouble()).toDouble();
    final double sy0 = height - sh, scy = sy0 + sh / 2;
    boxes['strip'] = Rect.fromLTRB(0, sy0, width.toDouble(), height.toDouble());

    // El hueco vendible es fijo: lo que dejan las dos zonas reservadas (el de los anuncios).
    final double sellX0 = px((OverlaySpec.margin + _st('reserved_left')).toDouble()).toDouble();
    final double sellX1 =
        width - px((OverlaySpec.margin + _st('reserved_right')).toDouble()).toDouble();
    boxes['sellable'] = Rect.fromLTRB(sellX0, sy0, sellX1, height.toDouble());
    _v.addAll(<String, double>{'strip_y': sy0, 'strip_h': sh});
    if (!sponsorSlots) {
      return; // con anuncios, el anuncio ocupa la franja: debajo solo va el fondo
    }

    // La imagen que subió el operador, si la hay, y el título y el subtítulo a su derecha
    // (enmienda del ADR 0027 del 2026-10-16).
    double x = px(OverlaySpec.margin.toDouble()).toDouble();
    final Size? img = stripImageSize;
    if (img != null) {
      final double escala = math.min(st('image_max_w') / img.width, st('image_h') / img.height);
      final double iw = math.max(1, pyRound(img.width * escala)).toDouble();
      final double ih = math.max(1, pyRound(img.height * escala)).toDouble();
      final double iy = pyRound(scy - ih / 2).toDouble();
      boxes['strip_image'] = Rect.fromLTWH(x, iy, iw, ih);
      x += iw + st('image_gap');
    }
    final double hueco = width - px(OverlaySpec.margin.toDouble()) - x;
    final bool haySub = state.stripSubtitle.trim().isNotEmpty;
    final double ty = scy + (haySub ? st('title_dy') : 0);
    final String titulo = fitWidth(state.stripTitle, 'strip_title', hueco);
    double mitad = px(OverlaySpec.fontSizes['strip_title']!.toDouble()) / 2;
    boxes['strip_title'] = Rect.fromLTRB(x, ty - mitad, x + textWidth(titulo, 'strip_title'), ty + mitad);
    _v.addAll(<String, double>{'strip_text_x': x, 'strip_title_y': ty, 'strip_text_w': hueco});
    if (haySub) {
      final String sub = fitWidth(state.stripSubtitle, 'strip_subtitle', hueco);
      final double sy = scy + st('subtitle_dy');
      mitad = px(OverlaySpec.fontSizes['strip_subtitle']!.toDouble()) / 2;
      boxes['strip_subtitle'] = Rect.fromLTRB(x, sy - mitad, x + textWidth(sub, 'strip_subtitle'), sy + mitad);
      _v['strip_subtitle_y'] = sy;
    }
  }

  /// El texto si cabe en `ancho`; si no, recortado con puntos suspensivos (`_fit_width`).
  String fitWidth(String text, String fuente, double ancho) {
    if (textWidth(text, fuente) <= ancho) {
      return text;
    }
    String t = text;
    while (t.length > 1 && textWidth('$t…', fuente) > ancho) {
      t = t.substring(0, t.length - 1);
    }
    return '${t.trimRight()}…';
  }
}

/// Pinta la capa RGBA del gráfico entera, con fondo transparente.
class ScoreboardPainter extends CustomPainter {
  ScoreboardPainter(
    this.state, {
    required this.house,
    this.zeroMark,
    this.championship,
    this.crests = const <String, ui.Image>{},
    this.sponsorSlots = true,
    this.stripImage,
    this.goalCrest,
  });

  /// La imagen de la franja, ya decodificada; va si el estado dice que hay (`stripImageRev`).
  final ui.Image? stripImage;

  /// El escudo del equipo que marcó, ya decodificado, si lo tiene (ADR 0032).
  final ui.Image? goalCrest;

  /// Los escudos de los equipos que los tienen, por lado (`home`, `away`), ya decodificados:
  /// sustituyen al genérico (ADR 0028).
  final Map<String, ui.Image> crests;

  final ScoreboardState state;

  /// El icono del campeonato, ya decodificado; va en el chip de la competición si el
  /// estado dice que hay (`iconRev`).
  final ui.Image? championship;

  /// El logo de quien transmite y la marca pequeña de Zero, ya decodificados (`GalaBrand.house()` y
  /// `GalaBrand.zeroMark()`).
  final ui.Image house;
  final ui.Image? zeroMark;

  /// Sin ranuras cuando el panel reproduce anuncios de verdad: ocupan el hueco
  /// vendible y se superpondrían al anuncio.
  final bool sponsorSlots;

  @override
  void paint(Canvas canvas, Size size) {
    final ScoreboardLayout l = ScoreboardLayout.measure(
      size.width.round(),
      size.height.round(),
      state,
      sponsorSlots: sponsorSlots,
      stripImageSize: state.stripImageRev != null && stripImage != null
          ? Size(stripImage!.width.toDouble(), stripImage!.height.toDouble())
          : null,
    );
    _paintStatus(canvas, l);
    if (l.shown.contains('bar') || l.shown.contains('clock')) {
      _paintBar(canvas, l);
    }
    _paintCorner(canvas, l);
    if (state.lowerThirdTitle != null) {
      _paintLowerThird(canvas, l);
    }
    if (state.stripVisible) {
      _paintStrip(canvas, l);
    }
    final GoalBanner? gol = state.goal;
    if (gol != null) {
      paintGoalBanner(canvas, l.width, gol, crest: goalCrest);
    }
  }

  @override
  bool shouldRepaint(ScoreboardPainter old) =>
      old.state != state ||
      old.sponsorSlots != sponsorSlots ||
      old.house != house ||
      old.zeroMark != zeroMark ||
      old.championship != championship ||
      old.crests != crests ||
      old.stripImage != stripImage ||
      old.goalCrest != goalCrest;

  static Paint _fill(Color c) => Paint()..color = c;

  static Paint _stroke(Color c, double w) => Paint()
    ..color = c
    ..strokeWidth = w
    ..style = PaintingStyle.stroke;

  static void _line(Canvas c, Offset a, Offset b, Color color, double w) =>
      c.drawLine(a, b, _stroke(color, w));

  /// Texto con el ancla de PIL: `lm` (izquierda, centro vertical) o `mm`.
  static void _text(Canvas c, ScoreboardLayout l, String text, String fuente, Color color,
      Offset at, {bool centred = false}) {
    final TextPainter tp = TextPainter(
      text: TextSpan(text: text, style: l.font(fuente).copyWith(color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    final double x = centred ? at.dx - tp.width / 2 : at.dx;
    tp.paint(c, Offset(x, at.dy - tp.height / 2));
    tp.dispose();
  }

  static RRect _rrect(Rect r, double radio, {bool left = true, bool right = true}) {
    final Radius rr = Radius.circular(radio);
    return RRect.fromRectAndCorners(
      r,
      topLeft: left ? rr : Radius.zero,
      bottomLeft: left ? rr : Radius.zero,
      topRight: right ? rr : Radius.zero,
      bottomRight: right ? rr : Radius.zero,
    );
  }

  // ---------------- la competición, EN VIVO y el chip de la esquina ----------------
  void _paintStatus(Canvas c, ScoreboardLayout l) {
    final double radio = l.sb('radius');
    final double alfa = _sb('shadow_alpha_pct') / 100;
    final Color velo = _palette('chrome_soft');
    // Cada pieza solo si tiene caja: lo apagado no la tiene.
    final Rect? comp = l.boxes['competition'];
    final RRect? compR = comp == null ? null : _rrect(comp, radio);
    final Rect? esquina = l.boxes['corner'];
    final RRect? esquinaR = esquina == null ? null : _rrect(esquina, radio);
    final Rect? vivo = l.boxes['live'];
    final RRect? liveR = vivo == null ? null : _rrect(vivo, radio);

    // La sombra va bajo la silueta de cada pieza, a la opacidad de su relleno, como el
    // alfa de la capa que desenfoca la referencia.
    if (esquinaR != null || compR != null) {
      final Path fichas = Path();
      if (esquinaR != null) fichas.addRRect(esquinaR);
      if (compR != null) fichas.addRRect(compR);
      GalaBrand.shadow(c, fichas, alfa * velo.a, l.s);
    }
    if (liveR != null) GalaBrand.shadow(c, Path()..addRRect(liveR), alfa, l.s);

    if (compR != null) c.drawRRect(compR, _fill(velo));
    if (esquinaR != null) c.drawRRect(esquinaR, _fill(velo));
    if (liveR != null) c.drawRRect(liveR, _fill(_palette('live')));

    if (comp != null) {
      _text(c, l, l.competition, 'comp', GalaBrand.token('gris-claro'),
          Offset(comp.left + l.sb('chip_pad_x'), l.v('cy_estado')));
    }
    if (vivo != null) {
      final double punto = l.sb('live_dot');
      final double px0 = vivo.left + l.sb('live_pad_l');
      c.drawCircle(Offset(px0 + punto / 2, vivo.center.dy), punto / 2, _fill(_palette('white')));
      _text(c, l, OverlaySpec.scoreboardTexts['live']!, 'live', _palette('white'),
          Offset(px0 + punto + l.sb('live_gap'), vivo.center.dy));
    }
  }

  // ---------------- la esquina: la copa y el logo de la casa ----------------
  void _paintCorner(Canvas c, ScoreboardLayout l) {
    final Rect? casa = l.boxes['broadcaster'];
    if (casa != null) {
      GalaBrand.contain(c, house, casa);
    }
    final Rect? copa = l.boxes['championship'];
    final ui.Image? icono = championship;
    if (copa != null && icono != null) {
      GalaBrand.contain(c, icono, copa);
    }
    if (copa != null && casa != null) {
      final double x = (copa.right + casa.left) / 2;
      _line(c, Offset(x, copa.top), Offset(x, copa.bottom), GalaBrand.token('gris-oceanico').withValues(alpha: _lineaAlfa), math.max(1, l.s));
    }
    final Rect? marca = l.boxes['zero'];
    final ui.Image? zero = zeroMark;
    if (marca != null && zero != null) {
      GalaBrand.paintZeroMark(c, zero, marca, l.s);
    }
  }

  // ---------------- la barra y el reloj, cada uno si no está apagado ----------------
  void _paintBar(Canvas c, ScoreboardLayout l) {
    final bool barra = l.shown.contains('bar'), reloj = l.shown.contains('clock');
    final double x0 = l.v('x0'), yb = l.v('y_barra'), bh = l.v('bh'), cy = l.v('cy_barra');
    final double cuerpoX = x0 + l.v('tip_in'), cuerpoW = l.v('body_w');
    final double punta = l.sb('tip_w');
    final Color azul = GalaBrand.skin.acento;
    final Rect alto = Rect.fromLTRB(0, yb, 1, yb + bh); // los degradados van a lo alto
    final double relojX = l.v('clock_x'), relojW = l.v('clock_w');

    final Path puntaIzq = GalaBrand.skewed(x0, yb, punta, bh);
    final Path cuerpo = GalaBrand.skewed(cuerpoX, yb, cuerpoW, bh);
    final Path puntaDer = GalaBrand.skewed(x0 + l.v('bar_w') - punta, yb, punta, bh);
    // La sombra sigue lo que se pinta: un escudo de verdad no tiene la silueta del genérico,
    // y lo apagado no tiene ninguna.
    final Path silueta = Path();
    if (barra) {
      silueta
        ..addPath(puntaIzq, Offset.zero)
        ..addPath(cuerpo, Offset.zero)
        ..addPath(puntaDer, Offset.zero);
    }
    if (reloj) {
      silueta.addPath(GalaBrand.skewed(relojX, yb, relojW, bh), Offset.zero);
    }
    if (barra) {
      for (final String lado in <String>['home', 'away']) {
        if (crests[lado] == null) {
          silueta.addPath(GalaBrand.crestPath(l.boxes['${lado}_crest']!), Offset.zero);
        }
      }
    }
    GalaBrand.shadow(c, silueta, _sb('bar_shadow_alpha_pct') / 100, l.s);

    final double filete = l.sb('body_edge_h');
    final (bool, bool) genericos =
        barra ? _paintBarBody(c, l, puntaIzq, cuerpo, puntaDer, alto, filete) : (false, false);
    if (reloj) {
      // El reloj: una caja como el cuerpo de la barra, a su derecha y a su altura, con cifras
      // tabulares (cada dígito centrado en su celda).
      c.drawPath(GalaBrand.skewed(relojX, yb, relojW, bh),
          GalaBrand.fill(_palette('chrome'), bottom: GalaBrand.token('azul-profundo'), box: alto));
      c.drawPath(GalaBrand.skewed(relojX, yb + bh - filete, relojW, filete, centerY: cy), _fill(azul));
      final double celda = l.digitCell('clock');
      double x = relojX + l.sb('clock_pad_x');
      for (final String ch in state.clockText.split('')) {
        final double a = _digito.hasMatch(ch) ? celda : l.textWidth(ch, 'clock');
        _text(c, l, ch, 'clock', _palette('white'), Offset(x + a / 2, cy), centred: true);
        x += a;
      }
    }
    if (barra) {
      _paintBarTexts(c, l, genericos);
    }
  }

  /// Las puntas, el cuerpo, las cajas de los goles y los escudos. Devuelve si cada escudo,
  /// local y visitante, es el genérico, que lleva las siglas encima.
  (bool, bool) _paintBarBody(
      Canvas c, ScoreboardLayout l, Path puntaIzq, Path cuerpo, Path puntaDer, Rect alto, double filete) {
    final double yb = l.v('y_barra'), bh = l.v('bh'), cy = l.v('cy_barra');
    final double cuerpoX = l.v('x0') + l.v('tip_in'), cuerpoW = l.v('body_w');
    final Color teal = GalaBrand.skin.principal, azul = GalaBrand.skin.acento;
    c.drawPath(puntaIzq, GalaBrand.fill(teal, bottom: azul, box: alto));
    c.drawPath(cuerpo,
        GalaBrand.fill(_palette('chrome'), bottom: GalaBrand.token('azul-profundo'), box: alto));
    c.drawPath(
        GalaBrand.skewed(cuerpoX, yb + bh - filete, cuerpoW, filete, centerY: cy), _fill(azul));
    c.drawPath(GalaBrand.skewed(l.v('gl_x'), yb, l.v('gl_w'), bh),
        GalaBrand.fill(teal, bottom: GalaBrand.skin.principal2, box: alto));
    c.drawPath(GalaBrand.skewed(l.v('gv_x'), yb, l.v('gv_w'), bh), _fill(_palette('away')));
    final bool genericoL =
        GalaBrand.paintTeamCrest(c, l.boxes['home_crest']!, GalaBrand.side(true).text, crests['home']);
    final bool genericoV =
        GalaBrand.paintTeamCrest(c, l.boxes['away_crest']!, GalaBrand.side(false).text, crests['away']);
    c.drawPath(puntaDer, GalaBrand.fill(teal, bottom: azul, box: alto));
    return (genericoL, genericoV);
  }

  /// Las siglas de los escudos genéricos, los nombres y los goles.
  void _paintBarTexts(Canvas c, ScoreboardLayout l, (bool, bool) genericos) {
    final double cy = l.v('cy_barra');
    final Rect escudoL = l.boxes['home_crest']!, escudoV = l.boxes['away_crest']!;
    final (bool genericoL, bool genericoV) = genericos;
    for (final (Rect caja, String nombre, bool local, bool generico) in <(Rect, String, bool, bool)>[
      (escudoL, l.home, true, genericoL),
      (escudoV, l.away, false, genericoV),
    ]) {
      if (!generico) {
        continue; // un escudo de verdad no lleva siglas encima
      }
      _text(c, l, GalaBrand.crestInitials(nombre), 'crest', GalaBrand.side(local).text,
          GalaBrand.crestInitialsCenter(caja),
          centred: true);
    }
    _text(c, l, l.home, 'team', _palette('white'), Offset(l.v('home_x'), cy));
    _text(c, l, l.away, 'team', _palette('white'), Offset(l.v('away_x'), cy));
    final Color tinta = GalaBrand.side(false).ink;
    _text(c, l, '${state.homeGoals}', 'score', GalaBrand.side(true).ink,
        Offset(l.v('gl_x') + l.v('gl_w') / 2, cy),
        centred: true);
    double vx = l.v('gv_x') + (l.v('gv_w') - l.v('visita_w')) / 2;
    _text(c, l, '-', 'score', tinta, Offset(vx, cy));
    vx += l.v('guion_w') + l.sb('goal_dash_gap');
    _text(c, l, '${state.awayGoals}', 'score', tinta, Offset(vx, cy));
  }

  // ---------------- el rótulo del espectáculo (ADR 0031) ----------------
  void _paintLowerThird(Canvas c, ScoreboardLayout l) {
    final double arriba = l.v('lt_top'), centro = l.v('lt_center'), th = l.lt('title_h');
    final double cuerpoX = l.v('lt_body_x'), cuerpoW = l.v('lt_body_w');
    final Color teal = GalaBrand.skin.principal, azul = GalaBrand.skin.acento;
    final Rect alto = Rect.fromLTRB(0, arriba, 1, arriba + th); // los degradados van a lo alto
    final Path punta = GalaBrand.skewed(l.v('lt_x0'), arriba, l.sb('tip_w'), th, centerY: centro);
    final Path titulo = GalaBrand.skewed(cuerpoX, arriba, cuerpoW, th, centerY: centro);
    final bool haySub = l.boxes.containsKey('lt_sub_bar');
    final Path? sub = haySub
        ? GalaBrand.skewed(cuerpoX, arriba + th, cuerpoW, l.v('lt_bottom') - arriba - th, centerY: centro)
        : null;
    final Path silueta = Path()
      ..addPath(punta, Offset.zero)
      ..addPath(titulo, Offset.zero);
    if (sub != null) silueta.addPath(sub, Offset.zero);
    GalaBrand.shadow(c, silueta, _sb('bar_shadow_alpha_pct') / 100, l.s);

    c.drawPath(punta, GalaBrand.fill(teal, bottom: azul, box: alto));
    c.drawPath(titulo, GalaBrand.fill(_palette('chrome'), bottom: GalaBrand.token('azul-profundo'), box: alto));
    final double filete = l.sb('body_edge_h');
    c.drawPath(GalaBrand.skewed(cuerpoX, arriba + th - filete, cuerpoW, filete, centerY: centro), _fill(azul));
    if (sub != null) c.drawPath(sub, _fill(_palette('white')));

    _text(c, l, l.ltTitle, 'lt_title', _palette('white'), Offset(l.v('lt_title_x'), l.v('lt_title_y')));
    if (haySub) {
      _text(c, l, l.ltSubtitle, 'lt_subtitle', GalaBrand.token('azul-profundo'),
          Offset(l.v('lt_sub_x'), l.v('lt_sub_y')));
    }
  }

  // ---------------- la franja ----------------
  void _paintStrip(Canvas c, ScoreboardLayout l) {
    final double sy0 = l.v('strip_y');
    final double width = l.width.toDouble();
    c.drawRect(l.boxes['strip']!, _fill(_palette('bar')));
    c.drawRect(Rect.fromLTWH(0, sy0, width, math.max(1, l.st('edge_h'))),
        _fill(GalaBrand.skin.principalTexto));

    final Rect? caja = l.boxes['strip_image'];
    final ui.Image? img = stripImage;
    if (caja != null && img != null) {
      c.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        caja,
        Paint()..filterQuality = FilterQuality.high,
      );
    }
    if (l.boxes.containsKey('strip_title')) {
      final double x = l.v('strip_text_x'), hueco = l.v('strip_text_w');
      _text(c, l, l.fitWidth(state.stripTitle, 'strip_title', hueco), 'strip_title', _palette('white'),
          Offset(x, l.v('strip_title_y')));
      if (l.boxes.containsKey('strip_subtitle')) {
        _text(c, l, l.fitWidth(state.stripSubtitle, 'strip_subtitle', hueco), 'strip_subtitle',
            _palette('dim'), Offset(x, l.v('strip_subtitle_y')));
      }
    }
  }
}

/// Atajo para quien solo quiere la imagen: pinta `state` en un ui.Image.
Future<ui.Image> paintScoreboard(
  ScoreboardState state,
  int width,
  int height, {
  bool sponsorSlots = true,
  ui.Image? championship,
  Map<String, ui.Image> crests = const <String, ui.Image>{},
  ui.Image? stripImage,
  ui.Image? goalCrest,
}) async {
  final ui.Image casa = await GalaBrand.house(), zero = await GalaBrand.zeroMark();
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  ScoreboardPainter(
    state,
    house: casa,
    zeroMark: zero,
    championship: championship,
    crests: crests,
    sponsorSlots: sponsorSlots,
    stripImage: stripImage,
    goalCrest: goalCrest,
  ).paint(canvas, Size(width.toDouble(), height.toDouble()));
  final ui.Picture picture = recorder.endRecording();
  return picture.toImage(width, height).whenComplete(picture.dispose);
}
