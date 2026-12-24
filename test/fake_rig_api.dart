/// El pipeline falso para los tests (IOS-58): EMITIR en la arquitectura B sin nativo.
library;

import 'package:football_ai_capture/src/generated/rig_api.g.dart';

ProgramStatus fakeProgramStatus({
  bool running = true,
  bool master = true,
  double programFps = 30,
  String srtState = 'publishing',
  String srtTarget = '192.0.2.7:8890',
  String srtDetail = '',
  int srtBitrateBps = 6000000,
  double srtRttMs = 42,
  int srtReconnects = 0,
  double partMbps = 7.9,
  int partFallbacks = 3,
  int partsLost = 2,
  int detectorRuns = 120,
  String detectorNote = '',
  String problem = '',
  String rigSource = 'rig.json',
  String rigWarning = '',
  double lensZoom = 0.5,
}) {
  return ProgramStatus(
    running: running,
    master: master,
    programFps: programFps,
    programFrames: 900,
    srtState: srtState,
    srtTarget: srtTarget,
    srtDetail: srtDetail,
    srtBitrateBps: srtBitrateBps,
    srtRttMs: srtRttMs,
    srtReconnects: srtReconnects,
    partMbps: partMbps,
    partFallbacks: partFallbacks,
    partsLost: partsLost,
    detectorRuns: detectorRuns,
    detectorNote: detectorNote,
    problem: problem,
    rigSource: rigSource,
    rigWarning: rigWarning,
    lensZoom: lensZoom,
  );
}

class FakeRigApi extends RigHostApi {
  FakeRigApi({this.startProblem = '', ProgramStatus? status})
    : programState = status ?? fakeProgramStatus();

  /// Lo que contesta `startProgram`: vacío si arranca.
  String startProblem;

  /// Lo que contesta `programStatus`.
  ProgramStatus programState;

  int startCalls = 0;
  int stopCalls = 0;
  int statusCalls = 0;

  /// La pasada que el nativo tendría en marcha.
  bool get running => startCalls > stopCalls && startProblem.isEmpty;

  /// IOS-99: la resolución que pidió el último `startProgram`.
  ProgramResolution? lastResolution;

  /// 2026-10-30: el zoom que pidió el último `startProgram`.
  double? lastZoom;

  @override
  Future<String> startProgram(ProgramResolution resolution, double zoom) async {
    startCalls++;
    lastResolution = resolution;
    lastZoom = zoom;
    return startProblem;
  }

  @override
  Future<void> stopProgram() async => stopCalls++;

  /// Lo que contesta `calibration`, en el JSON del nativo, y cuántas veces se preguntó.
  String calibrationState = '{}';
  int calibrationCalls = 0;

  /// Las órdenes del encuadre, por su tipo, y lo que contestan: `orderError` vacío si valen.
  final List<String> orders = <String>[];
  String orderError = '';

  /// `null` si no hay encuadre que mover.
  CameraFraming? framing = CameraFraming(
    centerU: 0.5,
    centerV: 0.5,
    zoom: 1,
    outline: const <double>[],
    moving: false,
    soft: false,
    error: '',
    panorama: true,
    auto: true,
    calibration: '',
  );

  @override
  Future<String> calibration() async {
    calibrationCalls++;
    return calibrationState;
  }

  @override
  Future<CameraFraming?> cameraOrder(CameraOrder order) async {
    orders.add(order.kind);
    return framing?..error = orderError;
  }

  @override
  Future<ProgramStatus> programStatus() async {
    statusCalls++;
    return programState;
  }
}
