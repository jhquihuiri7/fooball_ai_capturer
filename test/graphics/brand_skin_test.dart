/// La marca de cada organización (A-05): la cuenta de los colores es la de Python, el logo va donde
/// iba el de Gala Sports, y de Gala Sports no queda nada cuando transmite otra.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/generated/overlay_spec.g.dart';
import 'package:football_ai_capture/src/graphics/brand_skin.dart';
import 'package:football_ai_capture/src/graphics/fixtures_card_painter.dart';
import 'package:football_ai_capture/src/graphics/gala_brand.dart';
import 'package:football_ai_capture/src/graphics/goal_banner_painter.dart';
import 'package:football_ai_capture/src/graphics/halftime_card_painter.dart';
import 'package:football_ai_capture/src/graphics/lineup_card_painter.dart';
import 'package:football_ai_capture/src/graphics/replay_painter.dart';
import 'package:football_ai_capture/src/graphics/scoreboard_painter.dart';

import '../zero_fonts.dart';
import 'lineup_card_painter_test.dart' show bellavista;

const Color rojo = Color(0xFFE3141F);
const String copa = 'LIGA BARRIAL GALÁPAGOS';
const Size medio = Size(960, 540);

/// CLIENT_SKIN de tools/export_overlay_spec.py: la marca de los `marca_*.png`.
final BrandSkin muestra = BrandSkin.derive(const Color(0xFF0A1F5C), acento: const Color(0xFFFFC400));

/// RESULTS_RENDER de tools/export_overlay_spec.py.
const List<FixtureCard> resultados = <FixtureCard>[
  FixtureCard(home: 'Bellavista', away: 'Progreso', time: '16:00', subtitle: 'Final', homeGoals: 2, awayGoals: 1),
  FixtureCard(
    home: 'Santa Cruz',
    away: 'San Cristóbal',
    time: '14:00',
    subtitle: 'Tercer y cuarto lugar',
    homeGoals: 0,
    awayGoals: 0,
  ),
  FixtureCard(home: 'Puerto Ayora FC', away: 'Galápagos', time: 'Sáb 11:00'),
];
const GoalBanner gol = GoalBanner(home: true, name: 'Bellavista', homeGoals: 2, awayGoals: 1);
const ScoreboardState partido = ScoreboardState(
  competition: copa,
  home: 'BELLAVISTA',
  away: 'PROGRESO',
  homeGoals: 1,
  awayGoals: 0,
  clockS: 4044,
  live: true,
  cameraMode: 'AUTO',
  lowerThirdTitle: 'Título',
  lowerThirdSubtitle: 'Texto',
);

/// RENDER_STATES['directo'] con la franja de CLIENT_STRIP: el estado de `marca_directo.png`.
const ScoreboardState directo = ScoreboardState(
  competition: copa,
  home: 'BELLAVISTA',
  away: 'PROGRESO',
  homeGoals: 1,
  awayGoals: 0,
  clockS: 4044,
  live: true,
  cameraMode: 'AUTO',
  stripTitle: 'CLUB DEPORTIVO MUESTRA',
);

Future<Uint8List> _rgba(ui.Image imagen) async =>
    (await imagen.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();

Future<ui.Image> _imagen(Size tam, void Function(Canvas) pinta) {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  pinta(Canvas(recorder));
  final ui.Picture picture = recorder.endRecording();
  return picture.toImage(tam.width.round(), tam.height.round()).whenComplete(picture.dispose);
}

/// Cuántos píxeles tiran a teal o a azul: los fondos oscuros y los grises no llegan.
int _deGala(Uint8List p) {
  int n = 0;
  for (int i = 0; i < p.length; i += 4) {
    if (p[i + 3] > 0 && math.max(p[i + 1], p[i + 2]) - p[i] > 60) n++;
  }
  return n;
}

/// Las piezas del gráfico, con un logo blanco en el sitio del de la casa.
Future<Map<String, int>> _piezas() async {
  final ui.Image logo = await _imagen(const Size(50, 50), (Canvas c) => c.drawColor(const Color(0xFFFFFFFF), BlendMode.src));
  final int w = medio.width.round(), h = medio.height.round();
  final Map<String, void Function(Canvas)> pintores = <String, void Function(Canvas)>{
    'marcador': (Canvas c) => ScoreboardPainter(partido, house: logo).paint(c, medio),
    'entretiempo': (Canvas c) => HalftimeCardPainter(partido, house: logo).paint(c, medio),
    'próximo': (Canvas c) => HalftimeCardPainter(partido,
            house: logo, next: const NextMatchCard(home: 'A', away: 'B', when: 'SÁB 16:00'))
        .paint(c, medio),
    'entrevista': (Canvas c) =>
        HalftimeCardPainter(partido, house: logo, interview: const InterviewCard(name: 'Ana', role: 'Capitana'))
            .paint(c, medio),
    'jornada': (Canvas c) => FixturesCardPainter(copa, resultados).paint(c, medio),
    'resultados': (Canvas c) => FixturesCardPainter(copa, resultados, results: true).paint(c, medio),
    'gol': (Canvas c) => paintGoalBanner(c, w, gol),
    'cortinilla': (Canvas c) =>
        paintReplay(c, w, h, ReplayGraphic(stinger: stingerAt(400), title: true), house: logo),
    'rótulo': (Canvas c) => paintReplay(c, w, h, const ReplayGraphic(bug: true), house: logo),
    for (final bool local in <bool>[true, false])
      'alineación ${local ? 'local' : 'visitante'}': (Canvas c) =>
          LineupCardPainter(bellavista, lineupColour(local)).paint(c, medio),
  };
  return <String, int>{
    for (final MapEntry<String, void Function(Canvas)> p in pintores.entries)
      p.key: _deGala(await _rgba(await _imagen(medio, p.value))),
  };
}

Future<ui.Image> _png(String nombre) async => (await (await ui.instantiateImageCodec(
      File('test/graphics/reference/$nombre').readAsBytesSync(),
    ))
        .getNextFrame())
    .image;

/// La fracción de píxeles que difieren en más de 64 en algún canal del render de Python.
Future<double> _distintos(ui.Image imagen, String png) async {
  final Uint8List a = await _rgba(imagen), b = await _rgba(await _png(png));
  int distintos = 0;
  for (int i = 0; i < a.length; i += 4) {
    if (<int>[0, 1, 2, 3].any((int k) => (a[i + k] - b[i + k]).abs() > 64)) distintos++;
  }
  return distintos / (a.length ~/ 4);
}

void main() {
  setUpAll(loadZeroFonts);
  tearDown(() => GalaBrand.use(BrandSkin.gala));

  test('la cuenta es la de Python, color a color (brand.json)', () {
    final Map<String, Object?> doc =
        jsonDecode(File('test/golden/brand.json').readAsStringSync()) as Map<String, Object?>;
    Color? color(Object? rgb) =>
        rgb == null ? null : Color.fromARGB(255, (rgb as List<Object?>)[0]! as int, rgb[1]! as int, rgb[2]! as int);
    final List<Object?> casos = doc['cases']! as List<Object?>;
    expect(casos, hasLength(13));
    for (final Map<String, Object?> caso in casos.cast()) {
      final Map<String, Object?> dado = caso['inputs']! as Map<String, Object?>;
      final Map<String, Object?> sale = caso['expected']! as Map<String, Object?>;
      BrandSkin cuenta() => BrandSkin.derive(color(dado['principal'])!, acento: color(dado['acento']));
      if (sale.containsKey('error')) {
        expect(cuenta, throwsArgumentError, reason: '${caso['name']}');
        continue;
      }
      final BrandSkin s = cuenta();
      expect(
        <String, Color>{
          'principal': s.principal,
          'principal_2': s.principal2,
          'principal_texto': s.principalTexto,
          'sobre_principal': s.sobrePrincipal,
          'acento': s.acento,
          'sobre_acento': s.sobreAcento,
          'portero': s.portero,
        },
        <String, Color?>{for (final MapEntry<String, Object?> e in sale.entries) e.key: color(e.value)},
        reason: '${caso['name']}',
      );
    }
  });

  testWidgets('el logo del cliente en la esquina y en la repetición, y la marca de Zero debajo (boxes.json)',
      (WidgetTester t) async {
    await t.runAsync(() async {
      Map<String, Rect> medir([ScoreboardState estado = directo]) =>
          ScoreboardLayout.measure(OverlaySpec.programWidth, OverlaySpec.programHeight, estado).boxes;
      const ScoreboardState sinCasa = ScoreboardState(
        competition: copa,
        home: 'A',
        away: 'B',
        homeGoals: 0,
        awayGoals: 0,
        clockS: 0,
        live: true,
        cameraMode: 'AUTO',
        hidden: <String>{'broadcaster'},
      );
      expect(medir().containsKey('zero'), isFalse, reason: 'en Gala Sports no va');

      GalaBrand.use(muestra, logo: await _png('marca_logo.png'));
      expect(medir()['corner'], const Rect.fromLTRB(1688, 44, 1872, 132));
      expect(medir()['broadcaster'], const Rect.fromLTRB(1700, 56, 1860, 120));
      expect(medir()['zero'], const Rect.fromLTRB(1784, 142, 1872, 164));
      expect(medir(sinCasa)['zero']!.top, 44, reason: 'sin esquina, en su sitio');
      final ReplayLayout r = ReplayLayout(1920, 1080, icon: true, title: true);
      expect(r.boxes['broadcaster'], const Rect.fromLTRB(852, 359, 1332, 551));

      // Sin logo propio la esquina ya enseña el de Zero: la marca no se repite.
      GalaBrand.use(BrandSkin.zero);
      expect(medir()['corner'], const Rect.fromLTRB(1739, 44, 1872, 132));
      expect(medir().containsKey('zero'), isFalse);
      expect(medir(sinCasa)['zero'], isNotNull);
    });
  });

  testWidgets('en Gala Sports todo lleva sus colores, y en otra marca no queda ni un píxel', (WidgetTester t) async {
    await t.runAsync(() async {
      final Map<String, int> gala = await _piezas();
      expect(gala.values, everyElement(greaterThan(0)), reason: '$gala');
      GalaBrand.use(BrandSkin.derive(rojo));
      expect((await _piezas())..removeWhere((String _, int n) => n == 0), isEmpty);
    });
  });

  testWidgets('≤3 % de píxeles distintos de los dibujos de Python con otra marca', (WidgetTester t) async {
    await t.runAsync(() async {
      GalaBrand.use(muestra, logo: await _png('marca_logo.png'));
      const int w = OverlaySpec.programWidth, h = OverlaySpec.programHeight;
      final ui.Image copaIcono = await GalaBrand.isotipo();
      final Map<String, ui.Image> pintados = <String, ui.Image>{
        'marca_directo.png': await paintScoreboard(directo, w, h),
        'marca_entretiempo.png': await paintHalftimeCard(directo, w, h),
        'marca_repeticion.png': await paintReplayImage(
          const ReplayGraphic(stinger: stingerCovered, title: true, iconRev: 1),
          w,
          h,
          icon: copaIcono,
        ),
        'marca_alineacion.png': await paintLineupCard(bellavista, lineupColour(true), w, h),
        'marca_gol.png': await paintGoalImage(gol, w, h),
        'marca_resultados.png': await paintFixturesCard(copa, resultados, w, h, results: true),
      };
      GalaBrand.use(BrandSkin.zero);
      pintados['marca_sin_logo.png'] = await paintScoreboard(directo, w, h);
      for (final MapEntry<String, ui.Image> p in pintados.entries) {
        final double fraccion = await _distintos(p.value, p.key);
        // ignore: avoid_print
        print('${p.key}: ${(fraccion * 100).toStringAsFixed(2)} % de píxeles distintos');
        expect(fraccion, lessThanOrEqualTo(0.03), reason: p.key);
      }
    });
  });
}
