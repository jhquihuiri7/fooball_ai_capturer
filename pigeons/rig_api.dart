// El contrato del pipeline del soporte (IOS-08): lo que no es la cámara.
//
// Separado de capture_api.dart a propósito: ese es el contrato de la cámara de hoy y
// este el del pipeline nuevo (bancos, y detrás el detector, el render y el programa).
// Regenerar:
//   dart run pigeon --input pigeons/rig_api.dart

import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/generated/rig_api.g.dart',
    dartOptions: DartOptions(),
    swiftOut: 'ios/Runner/RigApi.g.swift',
    // El PigeonError compartido ya lo declara CaptureApi.g.swift en este mismo target.
    swiftOptions: SwiftOptions(includeErrorClass: false),
    dartPackageName: 'football_ai_capture',
  ),
)
/// Cómo va EMITIR en la arquitectura B (IOS-58), para la pantalla de cada móvil. Lo que no
/// toca a su papel va a cero o vacío: el esclavo no publica, el maestro no manda partes.
class ProgramStatus {
  ProgramStatus({
    required this.running,
    required this.master,
    required this.programFps,
    required this.programFrames,
    required this.srtState,
    required this.srtTarget,
    required this.srtDetail,
    required this.srtBitrateBps,
    required this.srtRttMs,
    required this.srtReconnects,
    required this.partMbps,
    required this.partFallbacks,
    required this.partsLost,
    required this.detectorRuns,
    required this.detectorNote,
    required this.problem,
    required this.rigSource,
    required this.rigWarning,
    required this.lensZoom,
  });

  /// Hay una pasada en marcha en este móvil.
  final bool running;

  /// Este móvil compone y publica ahora (el rol puede cambiar con un relevo).
  final bool master;

  /// Fotogramas del programa por segundo desde la lectura anterior, y en total.
  final double programFps;
  final int programFrames;

  /// El publicador SRT: `stopped`, `connecting`, `publishing`, `waiting` o `failed`;
  /// `none` sin destino (sin QR Soporte); vacío si este móvil no publica.
  final String srtState;

  /// `host:puerto` del destino. Nunca usuario, clave ni passphrase.
  final String srtTarget;

  /// Por qué espera o falló, en palabras; vacío si va bien.
  final String srtDetail;
  final int srtBitrateBps;
  final double srtRttMs;
  final int srtReconnects;

  /// La parte del esclavo, en Mbit/s: la que llega (maestro) o la que sale (esclavo).
  final double partMbps;

  /// Retrocesos: en el maestro, instantes que pedían las dos lentes y salieron de una
  /// porque la parte no llegó a tiempo; en el esclavo, fotogramas pintados con la vista
  /// extrapolada porque no había orden del maestro.
  final int partFallbacks;

  /// Partes que no llegaron al maestro.
  final int partsLost;

  /// Pasadas del detector de jugadores, y su nota (`sin modelo`, o el error al cargarlo).
  final int detectorRuns;
  final String detectorNote;

  /// Lo que impidió montar el programa, si algo lo impidió.
  final String problem;

  /// La geometría con la que se compone: el fichero de la calibración de la lente (`rig.json` la
  /// ultra, `rig-1x.json`…), `nominal` (sin calibrar: la costura no casará), `lente real` (con
  /// «Una cámara» y otra lente) o `sin calibrar para 1×` (dos cámaras con una lente sin su
  /// calibración, ADR 0035). Vacío antes de montar.
  final String rigSource;

  /// Con dos cámaras, lo que hay que avisar de la geometría (ADR 0035, enmienda del 2026-11-04):
  /// sin calibrar con esta lente, las lentes que no se solapan y lentes distintas en los dos
  /// móviles, separado por « · ». Vacío si cuadra.
  final String rigWarning;

  /// La lente que se abrió de verdad, en la escala de la app Cámara: 0,5 la ultra.
  final double lensZoom;
}

/// La resolución con la que sale el programa (IOS-99, ADR 0025 de football-ai). El soporte
/// de dos móviles va siempre a 1080p; con «Una cámara (sin pareja)», la que elija el
/// operador. El programa se compone a 1080p igual: el 720p lo escala el codificador.
enum ProgramResolution {
  /// 1920×1080, con un techo de 6 Mbit/s.
  p1080,

  /// 1280×720, con un techo de 3 Mbit/s: la mitad de subida.
  p720,
}

/// Una orden del encuadre a mano de «Una cámara» (ADR 0033), ya validada por el mando.
///
/// `kind` y sus `values`: `frame` (x0, y0, x1, y1 sobre la vista general, 0–1), `zoom`
/// (el factor), `pan` (dx, dy en fracciones del encuadre), `reset` (0 el de partida, 1 la
/// lente entera), `goto` (u, v del centro y el zoom de un encuadre guardado) o `status` (nada:
/// solo pregunta). Con `cut`, salta de golpe en vez de pasar en un segundo.
class CameraOrder {
  CameraOrder({required this.kind, required this.values, required this.cut});

  String kind;
  List<double> values;
  bool cut;
}

/// Cómo queda el encuadre a mano (ADR 0033): el destino, si va de camino.
class CameraFraming {
  CameraFraming({
    required this.centerU,
    required this.centerV,
    required this.zoom,
    required this.outline,
    required this.moving,
    required this.soft,
    required this.error,
    required this.panorama,
    required this.auto,
    required this.calibration,
  });

  /// Dónde cae el centro del destino en la vista general (0–1).
  double centerU;
  double centerV;

  /// En la escala de la app Cámara: 1 es la cámara principal.
  double zoom;

  /// El contorno en la vista general, u y v alternos, desde arriba a la izquierda y en el
  /// sentido del reloj: cuatro esquinas con una cámara, 32 puntos en el panorama (ADR 0035).
  List<double> outline;
  bool moving;

  /// Pasado el 2×: el mando avisa «se verá borroso».
  bool soft;

  /// "" o por qué no se aplicó la orden; el encuadre es entonces el que había.
  String error;

  /// Con dos cámaras: la vista general es el panorama (ADR 0035).
  bool panorama;

  /// Con dos cámaras: si encuadra el director y no el operador.
  bool auto;

  /// Cómo va «Calibrar cosido» (ADR 0035), en JSON: `{state, detail}`; vacío si no se ha pedido.
  String calibration;
}

@HostApi()
abstract class RigHostApi {
  /// EMITIR en la arquitectura B (IOS-58): pone en marcha el programa de este móvil con el
  /// enlace de Network abierto por `startLink` (o sin enlace, con «Una cámara»). En el
  /// maestro, la composición, el director, el detector, la copia .mov y el SRT al destino del
  /// QR Soporte; en el esclavo, su parte y su detector. La 4K va aparte, por
  /// `CaptureHostApi.start`. `resolution` solo cuenta con «Una cámara» (IOS-99), y `zoom`
  /// también (2026-10-30): el de la app Cámara, 0,5 es la lente entera. Devuelve "" o por
  /// qué no arrancó.
  String startProgram(ProgramResolution resolution, double zoom);

  /// PARAR: cierra la copia, el SRT y la parte, y deja el informe en Documents/bench.
  void stopProgram();

  /// Cómo va. Con `running` a false si no hay pasada.
  ProgramStatus programStatus();

  /// Cuánto sube este iPhone al servidor del programa, antes de emitir (A-04): unos ocho
  /// segundos y hasta 5 MB. Devuelve en JSON `{"confirmed_bps", "steps_passed", "resent",
  /// "rtt_ms"}`, con los tramos de tres que pasó; `{"error"}` con `unreachable`, `rejected` o
  /// `broken`; o `{}` si no hay servidor, si ya se emite o si EMITIR la cortó.
  @async
  String measureUplink(ProgramResolution resolution);

  /// Lanza un banco por nombre (IOS-08) y devuelve la ruta del informe JSON que dejó
  /// en Documents/bench/. `paramsJson` son los parámetros del banco, tal cual se
  /// guardan en el informe; `{}` si no hay.
  ///
  /// Es la prueba de una sola acción: `flutter run --dart-define=BENCH=<nombre>`
  /// arranca, corre y escribe, sin tocar la pantalla.
  @async
  String runBench(String name, String paramsJson);

  /// Una capa del gráfico del programa (IOS-47): RGBA sin premultiplicar de
  /// `width × height`, ya recortada a su caja con contenido, en (`x`, `y`) del programa.
  /// `layer`: 0 marcador, 1 alineación, 2 SIN SEÑAL y 3 la capa de encima (la cortinilla y
  /// el rótulo de la repetición, ADR 0034), que va sobre la franja. Una `generation` que no
  /// sube se ignora en nativo.
  void setOverlay(Uint8List rgba, int width, int height, int x, int y, int layer, int generation);

  /// Quita una capa del gráfico.
  void clearOverlay(int layer);

  /// La cancha desenfocada detrás del gráfico (ADR 0027, enmienda del 2026-10-16): con
  /// `on`, el programa se compone con la imagen de las cámaras desenfocada (el sigma de
  /// `OverlaySpec.halftime`) y sin la franja de anuncios. La pide la tarjeta de
  /// entretiempo, que tapa la pantalla entera con un velo translúcido.
  void setBackdropBlur(bool on);

  /// La rotación de la franja (IOS-48), en JSON: `{"ads": [{"name", "dir", "fps"}],
  /// "slots": [{"name", "loops"}]}`. `dir` es un directorio de PNG RGBA de 1920×108
  /// dentro de `Documents/ads/`; en lugar de `dir`, `frames` es la lista de PNG de cada
  /// fotograma, repetidos, relativos a `Documents/ads/` (el paquete del VPS, IOS-49).
  /// Los anuncios que no están en `slots` se cargan para `setAdOverride`. Arranca en
  /// este instante. Devuelve "" o el error.
  String setAdPlaylist(String json);

  /// La última miniatura JPEG de 640×360 (IOS-64): `left`, `right` o `program`; con «Una
  /// cámara», también `overview`, la vista general (ADR 0033). Vacía si todavía no hay.
  Uint8List thumbnail(String name);

  /// El encuadre a mano de «Una cámara» (ADR 0033): aplica `order` y devuelve cómo queda;
  /// null si este móvil no emite con «Una cámara».
  CameraFraming? cameraOrder(CameraOrder order);

  /// Un anuncio ya cargado que se cuela desde ahora `loops` vueltas; nombre vacío lo quita.
  void setAdOverride(String name, int loops);

  /// Pasa el MP4 de `path` en el programa (ADR 0027, decisión 4): a pantalla completa por
  /// encima del gráfico y con su sonido en lugar del micro, desde dentro de `leadMs`. `id`
  /// es la reproducción: vuelve en `onVideoEnded` al acabar. Quita el que sonara.
  /// Devuelve "" o el error (sin vídeo que leer, códec que no se decodifica…).
  @async
  String playVideo(int id, String path, int leadMs);

  /// Quita el vídeo que suena, si suena: vuelven el programa y el micro.
  void stopVideo();

  /// La repetición al aire (ADR 0034): prepara `[fromRigMs, toRigMs)` del programa ya emitido,
  /// recortado a lo que guarda el anillo del maestro, y la deja lista para entrar en el
  /// programa a los `leadMs` de ahora. Devuelve en JSON `{"from_rig_ms", "to_rig_ms",
  /// "cut_rig_ms"}`: lo que se repite y el instante del programa en que entra (el directo
  /// vuelve en `cut_rig_ms + to_rig_ms − from_rig_ms`); o `{"error"}` si no se puede: sin
  /// programa, el tramo ya no está u otra repetición en marcha.
  @async
  String prepareReplay(int id, int fromRigMs, int toRigMs, int leadMs);

  /// Vuelve al directo en el instante `cutRigMs` del programa (o en cuanto entre la
  /// repetición, si es antes). Si `id` aún se prepara, no saldrá.
  void stopReplay(int id, int cutRigMs);

  /// Lo que guarda el anillo del programa, en JSON: `{"oldest_rig_ms", "newest_rig_ms"}`, o
  /// `{}` sin programa.
  String replayBuffer();

  /// Cómo están calibradas las dos cámaras (D-01), sin montar el encuadre: `{"state", "detail"}`
  /// como en `CameraFraming.calibration`, más `saved_ms`, de cuándo es la que se usa con la lente
  /// abierta. Sin `saved_ms`, nunca se calibró con ella.
  String calibration();
}

@FlutterApi()
abstract class RigFlutterApi {
  /// Progreso del banco en marcha, para la página: fracción 0-1 y una línea de detalle.
  void onBenchProgress(String name, double fraction, String detail);
}
