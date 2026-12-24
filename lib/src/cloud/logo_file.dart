/// Prepara la imagen elegida para que sirva de logo (A-05): lo transparente de los bordes, fuera; no
/// más apaisada que lo que cabe en el gráfico; y de un tamaño que la nube acepta.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:football_ai_capture/src/cloud/cloud_failure.dart';
import 'package:football_ai_capture/src/constants.dart';

Future<ui.Image> openImage(Uint8List bytes) async {
  final ui.Codec codec = await ui.instantiateImageCodec(bytes);
  final ui.Image image = (await codec.getNextFrame()).image;
  codec.dispose();
  return image;
}

/// El PNG del logo que hay en [image]. Lanza [CloudFailure] si no se puede.
Future<Uint8List> prepareLogo(Uint8List image) async {
  final ui.Image source;
  try {
    source = await openImage(image);
  } on Exception {
    throw const CloudFailure('bad_logo', 'Esa imagen no se puede leer. Prueba con otra.');
  }
  try {
    final ui.Rect? drawn = _drawn(
      (await source.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!,
      source.width,
      source.height,
    );
    if (drawn == null) throw const CloudFailure('bad_logo', 'Esa imagen está vacía. Prueba con otra.');
    // Con aire arriba y abajo si es demasiado apaisada, para no deformarla.
    final ui.Size frame = ui.Size(drawn.width, math.max(drawn.height, drawn.width / logoMaxAspect));
    for (final int side in logoSides) {
      final Uint8List png = await _render(source, drawn, frame, math.min(1, side / math.max(frame.width, frame.height)));
      if (png.length <= logoMaxBytes) return png;
    }
  } finally {
    source.dispose();
  }
  throw const CloudFailure('bad_logo', 'Esa imagen pesa demasiado. Prueba con otra más sencilla.');
}

/// La caja de lo que se ve, o `null` si todo es transparente.
ui.Rect? _drawn(ByteData rgba, int width, int height) {
  int left = width, top = height, right = -1, bottom = -1;
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      if (rgba.getUint8((y * width + x) * 4 + 3) < logoVisibleAlpha) continue;
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = y;
    }
  }
  return right < 0 ? null : ui.Rect.fromLTRB(left.toDouble(), top.toDouble(), right + 1, bottom + 1);
}

Future<Uint8List> _render(ui.Image source, ui.Rect drawn, ui.Size frame, double scale) async {
  final int width = math.max(1, (frame.width * scale).round());
  // Hacia arriba: un píxel de menos la dejaría más apaisada de lo que se admite.
  final int height = math.max(1, (frame.height * scale).ceil());
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    source,
    drawn,
    ui.Rect.fromCenter(
      center: ui.Offset(width / 2, height / 2),
      width: drawn.width * scale,
      height: drawn.height * scale,
    ),
    // A su tamaño se copia tal cual: el filtro bueno suaviza los bordes aunque no reduzca nada.
    ui.Paint()
      ..filterQuality = scale == 1
          ? ui.FilterQuality.none
          : scale < 0.5
          ? ui.FilterQuality.medium
          : ui.FilterQuality.high,
  );
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(width, height);
  picture.dispose();
  final ByteData png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
}
