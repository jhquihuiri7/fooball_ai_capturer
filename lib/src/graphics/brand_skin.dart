/// Los colores del gráfico para cada organización (A-05, enmienda del ADR 0026 de football-ai).
///
/// Es la cuenta de `tools/brand_skin.py` de allí, en enteros para que salga lo mismo:
/// `test/golden/brand.json` lo comprueba. De uno o dos colores salen los siete papeles que
/// cambian, con dos reglas que no dejan nada ilegible: lo que va sobre el azul profundo se
/// aclara lo justo, y lo que va encima de su color se escribe en blanco o en azul profundo.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../generated/overlay_spec.g.dart';

double _pct(String regla) => OverlaySpec.skinRules[regla]! / 100;

final Color _base = Color(OverlaySpec.brandArgb['azul-profundo']!);
final Color _blanco = Color(OverlaySpec.brandArgb['blanco']!);

/// Los tres canales, de 0 a 255.
List<int> _rgb(Color c) {
  final int v = c.toARGB32();
  return <int>[(v >> 16) & 255, (v >> 8) & 255, v & 255];
}

Color _color(Iterable<int> rgb) {
  final List<int> c = rgb.toList();
  return Color.fromARGB(255, c[0], c[1], c[2]);
}

/// Qué color lleva cada papel del gráfico.
@immutable
class BrandSkin {
  const BrandSkin._({
    required this.principal,
    required this.principal2,
    required this.principalTexto,
    required this.sobrePrincipal,
    required this.acento,
    required this.sobreAcento,
    required this.portero,
  });

  /// Los papeles a partir de los colores de una organización. Sin [acento], es el mismo color
  /// más oscuro. [ArgumentError] si el principal es casi blanco ([tooWhite]).
  factory BrandSkin.derive(Color principal, {Color? acento}) {
    if (tooWhite(principal)) {
      throw ArgumentError.value(principal, 'principal', 'casi blanco: el visitante va en blanco');
    }
    final Color relleno = lift(principal, _pct('visible_min_pct'));
    final Color segunda = _color(_rgb(relleno).map((int c) => c * OverlaySpec.skinRules['sombra_pct']! ~/ 100));
    final Color otro = acento == null ? segunda : lift(acento, _pct('visible_min_pct'));
    return BrandSkin._(
      principal: relleno,
      principal2: segunda,
      principalTexto: forText(relleno),
      sobrePrincipal: ink(<Color>[relleno, segunda]),
      acento: otro,
      sobreAcento: ink(<Color>[otro]),
      portero: acento == null ? Color(OverlaySpec.brandArgb['gris-oceanico']!) : otro,
    );
  }

  /// Los de Gala Sports, puestos a mano en su sistema de diseño: no pasan por la cuenta.
  static final BrandSkin gala = BrandSkin._(
    principal: Color(OverlaySpec.skinGala['principal']!),
    principal2: Color(OverlaySpec.skinGala['principal_2']!),
    principalTexto: Color(OverlaySpec.skinGala['principal_texto']!),
    sobrePrincipal: Color(OverlaySpec.skinGala['sobre_principal']!),
    acento: Color(OverlaySpec.skinGala['acento']!),
    sobreAcento: Color(OverlaySpec.skinGala['sobre_acento']!),
    portero: Color(OverlaySpec.skinGala['portero']!),
  );

  /// Los de la organización que no ha puesto los suyos.
  static final BrandSkin zero = BrandSkin.derive(const Color(OverlaySpec.zeroTealArgb));

  /// El equipo local, los filetes y el arranque de los degradados.
  final Color principal;

  /// La segunda parada de su degradado.
  final Color principal2;

  /// El mismo, para escribir sobre oscuro.
  final Color principalTexto;

  /// Lo que se escribe encima.
  final Color sobrePrincipal;

  /// El otro extremo de los degradados y el pie de las barras.
  final Color acento;
  final Color sobreAcento;

  /// La camiseta del portero, distinta de las de los dos equipos.
  final Color portero;

  /// No se distingue del equipo visitante, que va en blanco.
  static bool tooWhite(Color c) => _rgb(c).every((int v) => v >= OverlaySpec.skinRules['casi_blanco']!);

  /// La luminancia relativa de WCAG 2, de 0 (negro) a 1 (blanco).
  static double luminance(Color colour) {
    final List<double> l = <double>[
      for (final int v in _rgb(colour))
        v / 255 <= 0.03928 ? v / 255 / 12.92 : math.pow((v / 255 + 0.055) / 1.055, 2.4).toDouble(),
    ];
    return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2];
  }

  /// El contraste de WCAG 2 entre dos colores, de 1 a 21.
  static double contrast(Color a, Color b) {
    final double la = luminance(a), lb = luminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  /// [colour] aclarado lo justo para que contraste [ratio] con el azul profundo. Primero sube de
  /// brillo sin cambiar de tono, y solo después se mezcla con blanco: mezclado desde el
  /// principio, un azul marino acaba en gris.
  static Color lift(Color colour, double ratio) {
    final List<int> suyo = _rgb(colour);
    final int tope = suyo.reduce(math.max);
    final List<int> vivo = <int>[for (final int c in suyo) c * 255 ~/ (tope == 0 ? 255 : tope)];
    for (final (List<int> de, List<int> a) in <(List<int>, List<int>)>[(suyo, vivo), (vivo, _rgb(_blanco))]) {
      for (int pct = 0; pct <= 100; pct++) {
        final Color nuevo = _color(<int>[for (int k = 0; k < 3; k++) (de[k] * (100 - pct) + a[k] * pct + 50) ~/ 100]);
        if (contrast(nuevo, _base) >= ratio) return nuevo;
      }
    }
    return _blanco;
  }

  /// [colour] aclarado lo justo para escribir con él sobre el azul profundo.
  static Color forText(Color colour) => lift(colour, _pct('texto_min_pct'));

  /// Con qué se escribe encima de un degradado: lo que mejor se lea en su peor parada.
  static Color ink(List<Color> grounds) {
    double peor(Color tinta) => grounds.map((Color g) => contrast(tinta, g)).reduce(math.min);
    return peor(_base) >= peor(_blanco) ? _base : _blanco;
  }

  @override
  bool operator ==(Object other) =>
      other is BrandSkin &&
      other.principal == principal &&
      other.principal2 == principal2 &&
      other.principalTexto == principalTexto &&
      other.sobrePrincipal == sobrePrincipal &&
      other.acento == acento &&
      other.sobreAcento == sobreAcento &&
      other.portero == portero;

  @override
  int get hashCode =>
      Object.hash(principal, principal2, principalTexto, sobrePrincipal, acento, sobreAcento, portero);
}
