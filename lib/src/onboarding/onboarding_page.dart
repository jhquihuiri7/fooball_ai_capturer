/// La bienvenida: la marca se junta y cuatro escenas cuentan para qué sirve Zero. Se ve una
/// vez, al estrenar la app.
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/onboarding/escenas.dart';
import 'package:football_ai_capture/src/onboarding/pincel.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_mark.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

typedef Scene = void Function(Pincel p, double t);

class _Step {
  const _Step(this.title, this.text, this.scene, this.still);

  final String title;
  final String text;
  final Scene scene;

  /// El instante que se deja quieto con «Reducir movimiento».
  final double still;
}

const List<_Step> _steps = <_Step>[
  _Step('Dos iPhone, toda la cancha', 'Ponlos en el soporte. Cada uno mira una mitad y Zero las une.', escenaDos, 0.85),
  _Step('Acércalos y listo', 'Se reconocen al juntarlos. Compara el código y ya trabajan en pareja.', escenaJuntar, 0.6),
  _Step('La cámara sigue la jugada', 'La inteligencia artificial encuentra el balón y encuadra por ti.', escenaSigue, 0.3),
  _Step('En vivo, con marcador', 'Tu partido sale con goles, reloj y repeticiones. Tú solo juegas.', escenaVivo, 0.6),
];

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({required this.onDone, super.key});

  final VoidCallback onDone;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> with SingleTickerProviderStateMixin {
  final PageController _pages = PageController();
  late final AnimationController _intro = AnimationController(vsync: this, duration: onboardingIntro);
  int _page = 0;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (_page == _steps.length - 1) {
      widget.onDone();
    } else if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(_page + 1);
    } else {
      _pages.nextPage(duration: onboardingTurn, curve: Curves.easeInOutCubic);
    }
  }

  /// Cuánto se aleja la página [index] de la que está delante: 0 en su sitio, ±1 fuera.
  double _offset(int index) =>
      index - (_pages.hasClients && _pages.position.haveDimensions ? _pages.page! : _page.toDouble());

  @override
  Widget build(BuildContext context) {
    final bool last = _page == _steps.length - 1;
    final Widget content = SafeArea(
      minimum: const EdgeInsets.only(bottom: 20),
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(ZeroMetrics.gutter, 8, 8, 0),
            child: Row(
              children: <Widget>[
                const ZeroLockup(diameter: 22),
                const Spacer(),
                TextButton(
                  onPressed: widget.onDone,
                  style: TextButton.styleFrom(minimumSize: const Size(64, ZeroMetrics.segmentHeight)),
                  child: Text(
                    'Saltar',
                    style: ZeroType.plex(size: 15, weight: FontWeight.w500, color: ZeroColors.inkSecondary),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _steps.length,
              onPageChanged: (int page) => setState(() => _page = page),
              itemBuilder: (BuildContext context, int index) => AnimatedBuilder(
                animation: _pages,
                builder: (BuildContext context, _) => _StepView(step: _steps[index], offset: _offset(index)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(ZeroMetrics.gutter, 12, ZeroMetrics.gutter, 0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                children: <Widget>[
                  Semantics(
                    label: 'Paso ${_page + 1} de ${_steps.length}',
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        for (int i = 0; i < _steps.length; i++)
                          AnimatedContainer(
                            duration: onboardingTurn,
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == _page ? 26 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: i == _page ? ZeroColors.accent : ZeroColors.outline,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  ZeroButton.primary(
                    label: last ? 'Empezar' : 'Siguiente',
                    onPressed: _next,
                    height: ZeroMetrics.primaryHeight,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      body: AnimatedBuilder(
        animation: _intro,
        child: content,
        builder: (BuildContext context, Widget? child) {
          final double t = _intro.value;
          final double enters = tramo(t, 0.7, 1);
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // Hasta que acaba la entrada, los botones no se ven y tampoco se pulsan.
              IgnorePointer(
                ignoring: t < 1,
                child: Opacity(
                  opacity: enters,
                  child: Transform.translate(offset: Offset(0, 24 * (1 - enters)), child: child),
                ),
              ),
              if (t < 1) IgnorePointer(child: CustomPaint(painter: _IntroPainter(t))),
            ],
          );
        },
      ),
    );
  }
}

/// Los dos anillos de la marca llegan separados, se cruzan y encajan.
class _IntroPainter extends CustomPainter {
  const _IntroPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final Pincel p = Pincel(canvas);
    final double joins = Curves.easeOutBack.transform((t / 0.55).clamp(0.0, 1.0));
    final double leaves = tramo(t, 0.68, 0.9);
    // La marca: diámetro 72, trazo 0.18·D y los centros a 0.7·D (`zero_mark.dart`).
    final double x = entre(size.width * 0.36, 25.2, joins);
    p.mete(size.width / 2, size.height / 2, 0, 1 + leaves * 0.5, tramo(t, 0, 0.12) * (1 - leaves));
    p.anillo(-x, 0, 29.5, ZeroColors.ink, 13);
    p.anillo(x, 0, 29.5, ZeroColors.accent, 13);
    p.saca();
  }

  @override
  bool shouldRepaint(_IntroPainter oldDelegate) => oldDelegate.t != t;
}

class _StepView extends StatelessWidget {
  const _StepView({required this.step, required this.offset});

  final _Step step;
  final double offset;

  @override
  Widget build(BuildContext context) {
    final double away = offset.abs().clamp(0.0, 1.0);
    // La escena se queda atrás y el texto llega después: al pasar página se nota la hondura.
    final Widget scene = Opacity(
      opacity: 1 - away,
      child: Transform.scale(
        scale: 1 - 0.18 * away,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SceneView(scene: step.scene, still: step.still),
        ),
      ),
    );
    final Widget words = Transform.translate(
      offset: Offset(offset * 90, 0),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              children: <Widget>[
                Text(
                  step.title,
                  textAlign: TextAlign.center,
                  style: ZeroType.archivo(
                    size: 30,
                    weight: FontWeight.w600,
                    color: ZeroColors.ink,
                    letterSpacing: -1.05,
                    height: 1.08,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  step.text,
                  textAlign: TextAlign.center,
                  style: ZeroType.plex(
                    size: 16,
                    weight: FontWeight.w400,
                    color: ZeroColors.inkSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) => Flex(
        direction: box.maxWidth > box.maxHeight ? Axis.horizontal : Axis.vertical,
        children: <Widget>[
          Expanded(flex: 5, child: scene),
          Expanded(flex: 3, child: words),
        ],
      ),
    );
  }
}

/// Una escena en marcha. Para cuando no se ve y con «Reducir movimiento».
class SceneView extends StatefulWidget {
  const SceneView({required this.scene, required this.still, super.key});

  final Scene scene;
  final double still;

  @override
  State<SceneView> createState() => _SceneViewState();
}

class _SceneViewState extends State<SceneView> with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(vsync: this, duration: onboardingScene);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _loop
        ..stop()
        ..value = widget.still;
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Lo que cuenta la escena ya lo dice el texto de debajo.
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(painter: _ScenePainter(widget.scene, _loop), size: Size.infinite),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.scene, this.loop) : super(repaint: loop);

  final Scene scene;
  final Animation<double> loop;

  @override
  void paint(Canvas canvas, Size size) {
    final Pincel p = Pincel(canvas);
    p.mete(size.width / 2, size.height / 2, 0, size.shortestSide / sceneSide, 1);
    scene(p, loop.value);
    p.saca();
  }

  @override
  bool shouldRepaint(_ScenePainter oldDelegate) => oldDelegate.scene != scene;
}
