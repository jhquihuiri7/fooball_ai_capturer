/// El logo elegido, preparado para el gráfico y para la nube.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/cloud_failure.dart';
import 'package:football_ai_capture/src/cloud/logo_file.dart';
import 'package:football_ai_capture/src/constants.dart';

/// Un PNG transparente de [w]×[h] con [caja] pintada de rojo.
Future<Uint8List> png(int w, int h, [ui.Rect? caja]) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas c = ui.Canvas(recorder);
  if (caja != null) c.drawRect(caja, ui.Paint()..color = const ui.Color(0xFFE3141F));
  final ui.Image img = await recorder.endRecording().toImage(w, h);
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

Future<ui.Image> abre(Uint8List bytes) async =>
    (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;

Future<int> alfa(ui.Image img, int x, int y) async =>
    (await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.getUint8((y * img.width + x) * 4 + 3);

void main() {
  testWidgets('se queda con lo pintado, y lo muy apaisado lleva aire', (WidgetTester t) async {
    await t.runAsync(() async {
      final ui.Image recortado = await abre(await prepareLogo(await png(400, 400, const ui.Rect.fromLTWH(100, 50, 80, 60))));
      expect((recortado.width, recortado.height), (80, 60));
      expect(await alfa(recortado, 0, 0), 255);

      final ui.Image tira = await abre(await prepareLogo(await png(500, 100, const ui.Rect.fromLTWH(0, 0, 500, 100))));
      expect((tira.width, tira.height), (500, 200), reason: '2,5 a 1');
      expect(await alfa(tira, 250, 20), 0, reason: 'aire arriba');
      expect(await alfa(tira, 250, 100), 255);
    });
  });

  testWidgets('uno grande se reduce, y siempre cabe en la nube', (WidgetTester t) async {
    await t.runAsync(() async {
      final Uint8List listo = await prepareLogo(await png(1024, 900, const ui.Rect.fromLTWH(0, 0, 1024, 900)));
      final ui.Image img = await abre(listo);
      expect((img.width, img.height), (512, 450));
      expect(listo.length, lessThanOrEqualTo(logoMaxBytes));
    });
  });

  testWidgets('lo que no es una imagen, o está vacía, se dice', (WidgetTester t) async {
    await t.runAsync(() async {
      for (final Uint8List mala in <Uint8List>[Uint8List.fromList(<int>[1, 2, 3]), await png(50, 50)]) {
        await expectLater(
          prepareLogo(mala),
          throwsA(isA<CloudFailure>().having((CloudFailure e) => e.code, 'code', 'bad_logo')),
        );
      }
    });
  });
}
