/// Las cuatro escenas de la bienvenida. Cada una es una vuelta de 0 a 1 que empieza y acaba
/// igual, y se dibuja entera a partir de `t`: sin estado, sin vídeos y sin red.
///
/// Se escriben con lo que hay en `pincel.dart` y nada más, para que `tools/ver_escenas.mjs`
/// pueda dibujarlas sin Flutter.
library;

import 'package:football_ai_capture/src/onboarding/pincel.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';

/// Aparece al empezar la vuelta y se va al acabarla.
double vida(double t) => tramo(t, 0, 0.06) * (1 - tramo(t, 0.94, 1));

void movil(Pincel p, double x, double y, double angle, double w, double h) {
  p.mete(x, y, angle, 1, 1);
  p.caja(0, 0, w, h, 11, ZeroColors.background);
  p.caja(0, 0, w, h, 11, ZeroColors.surface);
  p.marco(0, 0, w, h, 11, ZeroColors.ink, 2.5);
  p.saca();
}

/// La cancha vista desde arriba, de 200×124, con una jugada que da la vuelta con `t`.
void cancha(Pincel p, double t) {
  p.caja(0, 0, 200, 124, 3, ZeroColors.accentChip);
  p.marco(0, 0, 200, 124, 3, ZeroColors.outline, 1.4);
  p.linea(<double>[0, -62, 0, 62], ZeroColors.outline, 1.4);
  p.anillo(0, 0, 17, ZeroColors.outline, 1.4);
  p.marco(-87, 0, 26, 62, 0, ZeroColors.outline, 1.4);
  p.marco(87, 0, 26, 62, 0, ZeroColors.outline, 1.4);
  for (int i = 0; i < 12; i++) {
    final double fase = i * 0.137;
    final double bx = -72 + (i % 6) * 29.0 + (i > 5 ? 9 : 0);
    final double by = (i * 47) % 97 - 48.0;
    final double x = entre(bx, balonX(t), 0.22) + 7 * seno(t + fase);
    final double y = entre(by, balonY(t), 0.18) + 6 * coseno(t + fase * 2);
    p.punto(x, y, 3.4, i > 5 ? ZeroColors.home : ZeroColors.inkTertiary);
  }
  p.punto(balonX(t), balonY(t), 5, ZeroColors.outline);
  p.punto(balonX(t), balonY(t), 2.8, ZeroColors.white);
}

double balonX(double t) => 66 * seno(t) + 12 * seno(3 * t);
double balonY(double t) => 30 * seno(2 * t) + 8 * coseno(3 * t);

/// Lo que encuadra la cámara: el balón con un poco de retraso, como quien lo sigue.
double camaraX(double t) => (balonX(t) + balonX(t - 0.025) + balonX(t - 0.05)) / 3;
double camaraY(double t) => (balonY(t) + balonY(t - 0.025) + balonY(t - 0.05)) / 3 * 0.7;

/// La imagen que sale: la cancha ampliada alrededor de la cámara.
void imagen(Pincel p, double x, double y, double w, double h, double t) {
  p.caja(x, y, w, h, 10, ZeroColors.black);
  p.recorta(x, y, w, h, 10);
  final double zoom = w / 84;
  p.mete(x - camaraX(t) * zoom, y - camaraY(t) * zoom, 0, zoom, 1);
  cancha(p, t);
  p.saca();
  p.saca();
}

/// 1. Dos iPhone en un soporte ven la cancha entera, cada uno su mitad.
void escenaDos(Pincel p, double t) {
  p.mete(0, 0, 0, 1, vida(t));
  final double llega = tramo(t, 0.02, 0.22);
  final double abre = tramo(t, 0.24, 0.46);
  final double une = tramo(t, 0.52, 0.66);

  // La cancha, en perspectiva.
  p.mete(0, 0, 0, 1, entre(0.35, 1, abre));
  p.linea(<double>[-78, -120, 78, -120, 146, -20, -146, -20, -78, -120], ZeroColors.inkTertiary, 2);
  p.linea(<double>[0, -120, 0, -20], ZeroColors.inkTertiary, 2);
  p.linea(<double>[-94, -96, -70, -96, -90, -50, -126, -50], ZeroColors.inkTertiary, 2);
  p.linea(<double>[94, -96, 70, -96, 90, -50, 126, -50], ZeroColors.inkTertiary, 2);
  p.saca();

  // Lo que ve cada móvil, que se abre desde su lente.
  p.zona(<double>[
    -36, 70, //
    entre(-36, -146, abre), entre(70, -20, abre), //
    entre(-36, -78, abre), entre(70, -120, abre), //
    entre(-36, 20, abre), entre(70, -120, abre), //
    entre(-36, 34, abre), entre(70, -20, abre),
  ], ZeroColors.press);
  p.zona(<double>[
    36, 70, //
    entre(36, 146, abre), entre(70, -20, abre), //
    entre(36, 78, abre), entre(70, -120, abre), //
    entre(36, -20, abre), entre(70, -120, abre), //
    entre(36, -34, abre), entre(70, -20, abre),
  ], ZeroColors.accentFill);

  // Y las dos mitades hechas una.
  p.mete(0, -70, 0, entre(0.94, 1, une), une);
  p.marco(0, 0, 306, 128, 14, ZeroColors.accent, 3.5);
  p.saca();

  // El soporte y los móviles.
  p.linea(<double>[0, 106, -34, 152], ZeroColors.inkTertiary, 4);
  p.linea(<double>[0, 106, 34, 152], ZeroColors.inkTertiary, 4);
  p.linea(<double>[0, 106, 0, 152], ZeroColors.inkTertiary, 4);
  p.linea(<double>[-50, 104, 50, 104], ZeroColors.inkTertiary, 4);
  p.mete(entre(-120, 0, llega), entre(-30, 0, llega), 0, 1, llega);
  movil(p, -39, 80, -0.14, 70, 38);
  p.anillo(-39, 80, 9, ZeroColors.ink, 3.2);
  p.saca();
  p.mete(entre(120, 0, llega), entre(-30, 0, llega), 0, 1, llega);
  movil(p, 39, 80, 0.14, 70, 38);
  p.anillo(39, 80, 9, ZeroColors.accent, 3.2);
  p.saca();
  p.saca();
}

/// 2. Se acercan, vibran, enseñan el mismo código y quedan unidos.
void escenaJuntar(Pincel p, double t) {
  p.mete(0, 0, 0, 1, vida(t));
  final double junta = tramo(t, 0.06, 0.32);
  final double codigo = tramo(t, 0.4, 0.48) * (1 - tramo(t, 0.66, 0.71));
  final double listo = tramo(t, 0.7, 0.78);
  final double vibra = t > 0.32 && t < 0.4 ? 1.8 * seno(t * 90) : 0;

  for (int i = 0; i < 3; i++) {
    final double k = tramo(t, 0.31 + i * 0.05, 0.56 + i * 0.05);
    p.mete(0, 0, 0, 1, k > 0 ? 1 - k : 0);
    p.anillo(0, 0, entre(30, 156, k), ZeroColors.accent, 3);
    p.saca();
  }
  for (int i = 0; i < 2; i++) {
    final double lado = i == 0 ? -1 : 1;
    p.mete(lado * entre(112, 50, junta) + vibra, 0, lado * entre(0.16, 0, junta), 1, 1);
    movil(p, 0, 0, 0, 88, 176);
    p.caja(0, -76, 24, 6, 3, ZeroColors.outline);
    p.mete(0, 0, 0, 1, (1 - tramo(t, 0.34, 0.42)) * 0.9);
    p.anillo(0, 0, 13, i == 0 ? ZeroColors.ink : ZeroColors.accent, 4.7);
    p.saca();
    p.mete(0, 0, 0, entre(0.85, 1, codigo), codigo);
    p.texto('482', 0, -11, 25, ZeroColors.ink);
    p.texto('913', 0, 15, 25, ZeroColors.ink);
    p.saca();
    p.mete(0, 0, 0, entre(0.5, 1, listo), listo);
    p.punto(0, 0, 22, ZeroColors.accent);
    p.linea(<double>[-9, 0, -3, 7, 10, -7], ZeroColors.onAccent, 4.5);
    p.saca();
    p.saca();
  }
  p.saca();
}

/// 3. Arriba, la cancha y lo que la cámara elige; abajo, lo que se ve.
void escenaSigue(Pincel p, double t) {
  p.mete(0, -84, 0, 1.18, 1);
  cancha(p, t);
  p.caja(camaraX(t), camaraY(t), 84, 47, 5, ZeroColors.accentFill);
  p.marco(camaraX(t), camaraY(t), 84, 47, 5, ZeroColors.accent, 2.4);
  p.saca();
  imagen(p, 0, 78, 236, 132, t);
  p.marco(0, 78, 236, 132, 10, ZeroColors.accent, 3);
}

/// 4. El partido con su marcador, llegando a quien lo mira.
void escenaVivo(Pincel p, double t) {
  final double gol = tramo(t, 0.4, 0.46) * (1 - tramo(t, 0.7, 0.76));
  final double pulso = 0.55 + 0.45 * coseno(3 * t);

  // La señal baja a cada móvil.
  for (int i = 0; i < 3; i++) {
    final double x = (i - 1) * 92.0;
    p.linea(<double>[x * 0.5, 44, x, 98], ZeroColors.outline, 2);
    final double k = (t * 3 + i * 0.33) % 1;
    p.mete(0, 0, 0, 1, tramo(k, 0, 0.2) * (1 - tramo(k, 0.8, 1)));
    p.punto(entre(x * 0.5, x, k), entre(44, 98, k), 4, ZeroColors.accentLight);
    p.saca();
    movil(p, x, 125, 0, 74, 46);
    imagen(p, x, 125, 62, 35, t);
  }

  imagen(p, 0, -52, 300, 169, t);
  p.marco(0, -52, 300, 169, 10, ZeroColors.ink, 3);

  // El marcador.
  p.caja(-77, -117, 126, 24, 6, ZeroColors.background);
  p.caja(-134, -117, 6, 24, 3, ZeroColors.home);
  p.texto('LOC', -112, -117, 12, ZeroColors.ink);
  p.mete(-76, -117, 0, 1 + 0.35 * gol, 1);
  p.texto(t > 0.43 && t < 0.97 ? '2 - 0' : '1 - 0', 0, 0, 14, ZeroColors.accentLight);
  p.saca();
  p.texto('VIS', -40, -117, 12, ZeroColors.ink);

  p.caja(104, -117, 72, 24, 12, ZeroColors.danger);
  p.mete(0, 0, 0, 1, pulso);
  p.punto(78, -117, 4, ZeroColors.white);
  p.saca();
  p.texto('EN VIVO', 109, -117, 11, ZeroColors.white);

  p.recorta(0, -52, 297, 166, 9);
  p.mete(entre(-310, 0, gol), 0, 0, 1, 1);
  p.zona(<double>[-128, -8, 140, -8, 128, 26, -140, 26], ZeroColors.accent);
  p.texto('¡GOL!', 0, 9, 26, ZeroColors.onAccent);
  p.saca();
  p.saca();
}
