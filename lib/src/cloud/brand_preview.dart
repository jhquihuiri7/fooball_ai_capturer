/// Cómo saldrá el partido con una marca: el gráfico de verdad, con los mismos pintores que la emisión.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/generated/overlay_spec.g.dart';
import 'package:football_ai_capture/src/graphics/brand_skin.dart';
import 'package:football_ai_capture/src/graphics/gala_brand.dart';
import 'package:football_ai_capture/src/graphics/goal_banner_painter.dart';
import 'package:football_ai_capture/src/graphics/scoreboard_painter.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';

class BrandPreview extends StatefulWidget {
  const BrandPreview({required this.skin, required this.logo, required this.name, super.key});

  final BrandSkin skin;

  /// Sin él, el de Zero.
  final ui.Image? logo;

  /// La franja lleva el nombre de la organización.
  final String name;

  @override
  State<BrandPreview> createState() => _BrandPreviewState();
}

class _BrandPreviewState extends State<BrandPreview> {
  /// El logo de la esquina y la marca de Zero, ya abiertos.
  (ui.Image, ui.Image)? _marks;

  @override
  void initState() {
    super.initState();
    unawaited(_wear());
  }

  @override
  void didUpdateWidget(BrandPreview old) {
    super.didUpdateWidget(old);
    if (old.skin != widget.skin || old.logo != widget.logo) unawaited(_wear());
  }

  /// La cámara pone la suya al abrirse, así que aquí no hay que devolver ninguna.
  Future<void> _wear() async {
    GalaBrand.use(widget.skin, logo: widget.logo);
    final (ui.Image, ui.Image) marks = (await GalaBrand.house(), await GalaBrand.zeroMark());
    if (mounted) setState(() => _marks = marks);
  }

  @override
  Widget build(BuildContext context) {
    final (ui.Image, ui.Image)? marks = _marks;
    const Size frame = Size(OverlaySpec.programWidth * 1.0, OverlaySpec.programHeight * 1.0);
    return Semantics(
      label: 'Así sale tu partido',
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(ZeroMetrics.cardRadius),
        child: ColoredBox(
          color: ZeroColors.pitch,
          child: AspectRatio(
            aspectRatio: frame.aspectRatio,
            // A su tamaño y luego reducido: el gráfico redondea a píxeles enteros.
            child: FittedBox(
              child: SizedBox.fromSize(
                size: frame,
                child: marks == null
                    ? null
                    : CustomPaint(
                        key: ValueKey<int>(GalaBrand.rev),
                        painter: ScoreboardPainter(
                          ScoreboardState(
                            competition: 'Tu campeonato',
                            home: 'Local',
                            away: 'Visita',
                            homeGoals: 1,
                            awayGoals: 0,
                            clockS: 4044,
                            live: true,
                            cameraMode: '',
                            stripTitle: widget.name,
                            goal: const GoalBanner(home: true, name: 'Local', homeGoals: 1, awayGoals: 0),
                          ),
                          house: marks.$1,
                          zeroMark: marks.$2,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
