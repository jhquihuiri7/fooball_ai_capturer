/// Lo mínimo para dibujar las escenas de bienvenida: formas simples, giro, escala y
/// transparencia de un grupo entero. Todo en un lienzo de 320×320 con el cero en el centro.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:football_ai_capture/src/theme/zero_type.dart';

/// Lado del lienzo de una escena.
const double sceneSide = 320;

/// De 0 a 1 entre [a] y [b], suave al salir y al llegar.
double tramo(double t, double a, double b) {
  final double x = ((t - a) / (b - a)).clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

/// De [a] a [b] según [k].
double entre(double a, double b, double k) => a + (b - a) * k;

class Pincel {
  Pincel(this.canvas);

  final Canvas canvas;
  final List<double> _alphas = <double>[1];

  Color _c(Color color) => color.withValues(alpha: color.a * _alphas.last);

  Paint _fill(Color color) => Paint()..color = _c(color);

  Paint _stroke(Color color, double width) => Paint()
    ..color = _c(color)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width;

  /// Todo lo que venga hasta [saca] va movido, girado, escalado y con esa transparencia.
  void mete(double x, double y, double angle, double scale, double alpha) {
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(angle)
      ..scale(scale);
    _alphas.add(_alphas.last * alpha.clamp(0.0, 1.0));
  }

  void saca() {
    canvas.restore();
    _alphas.removeLast();
  }

  /// Hasta [saca], solo se ve lo que cae dentro de la caja, centrada en x, y.
  void recorta(double x, double y, double w, double h, double r) {
    canvas
      ..save()
      ..clipRRect(_box(x, y, w, h, r));
    _alphas.add(_alphas.last);
  }

  RRect _box(double x, double y, double w, double h, double r) =>
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, y), width: w, height: h), Radius.circular(r));

  void caja(double x, double y, double w, double h, double r, Color color) =>
      canvas.drawRRect(_box(x, y, w, h, r), _fill(color));

  void marco(double x, double y, double w, double h, double r, Color color, double width) =>
      canvas.drawRRect(_box(x, y, w, h, r), _stroke(color, width));

  void punto(double x, double y, double r, Color color) => canvas.drawCircle(Offset(x, y), r, _fill(color));

  void anillo(double x, double y, double r, Color color, double width) =>
      canvas.drawCircle(Offset(x, y), r, _stroke(color, width));

  Path _path(List<double> xy) {
    final Path path = Path()..moveTo(xy[0], xy[1]);
    for (int i = 2; i < xy.length; i += 2) {
      path.lineTo(xy[i], xy[i + 1]);
    }
    return path;
  }

  void linea(List<double> xy, Color color, double width) => canvas.drawPath(_path(xy), _stroke(color, width));

  void zona(List<double> xy, Color color) => canvas.drawPath(_path(xy)..close(), _fill(color));

  /// Texto centrado en x, y.
  void texto(String text, double x, double y, double size, Color color) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: text,
        style: ZeroType.archivo(size: size, weight: FontWeight.w700, color: _c(color), letterSpacing: 0, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset(x - painter.width / 2, y - painter.height / 2));
    painter.dispose();
  }
}

double seno(double turns) => math.sin(turns * 2 * math.pi);
double coseno(double turns) => math.cos(turns * 2 * math.pi);
