import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/calibration_upload.dart';
import 'package:football_ai_capture/src/capture_labels.dart';
import 'package:football_ai_capture/src/capture_session.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/generated/rig_api.g.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

import 'fake_capture_api.dart';
import 'fake_rig_api.dart';

Future<List<int>> _masterPts() async => <int>[0, frame30, 2 * frame30];

void main() {
  group('prepare', () {
    test('sin permiso de cámara se para antes de abrir nada', () async {
      final FakeCaptureApi api = FakeCaptureApi(cameraAccess: false);
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);

      await session.prepare();

      expect(session.phase, SessionPhase.fallo);
      expect(session.problem, contains('permiso'));
      expect(api.configureCalls, 0);
    });

    test('la red local se pide al preparar y, si la niegan, se dice sin parar nada', () async {
      final CaptureSession session =
          CaptureSession(role: CameraRole.right, api: FakeCaptureApi(localNetwork: false));
      expect(session.localNetworkLabel, 'sin pedir');

      await session.prepare();

      expect(session.localNetworkAllowed, isFalse);
      expect(session.localNetworkLabel, contains('Red local'));
      expect(session.phase, SessionPhase.esperandoReloj);
    });

    test('sin ultra gran angular no hay cámara que valga', () async {
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: FakeCaptureApi(ultraWide: false));

      await session.prepare();

      expect(session.phase, SessionPhase.fallo);
      expect(session.problem, contains('ultra gran angular'));
      expect(session.canRecord, isFalse);
    });

    test('la estabilización activa invalida el soporte', () async {
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(status: fakeStatus(stabilizationDisabled: false)),
      );

      await session.prepare();

      expect(session.phase, SessionPhase.fallo);
      expect(session.problem, contains('estabilización'));
    });

    test('la exposición sin bloquear también', () async {
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(status: fakeStatus(exposureLocked: false)),
      );

      await session.prepare();

      expect(session.problem, contains('exposición'));
    });

    test('el derecho, con todo en orden, abre el enlace y espera reloj: no está listo', () async {
      // Grabar sin reloj común es volver a casa con dos vídeos que no parean.
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.right, api: api);

      await session.prepare();

      expect(api.accessRequests, 1);
      expect(api.startLinkCalls, 1);
      expect(api.linkRole, CameraRole.right);
      expect(session.phase, SessionPhase.esperandoReloj);
      expect(session.canRecord, isFalse);
    });

    test('IOS-80: la preferencia viaja al enlace y el rol negociado manda', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.right, api: api, prefersMaster: true);
      await session.prepare();
      expect(api.lastPrefersMaster, isTrue);
      expect(session.isRigMaster, isFalse, reason: 'sin negociar, el izquierdo');
      session.onRigRole(RigRole.master, 3, 'm_1');
      expect(session.isRigMaster, isTrue, reason: 'el derecho puede dirigir');
      expect(session.isClockMaster, isTrue, reason: 'el maestro del reloj es el del soporte');
      expect(session.rigTerm, 3);
    });

    test('IOS-80: por defecto dirige el izquierdo, y el conflicto se dice', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);
      await session.prepare();
      expect(api.lastPrefersMaster, isTrue);
      session.onRigRole(RigRole.slave, 2, null);
      expect(session.isRigMaster, isFalse, reason: 'el izquierdo puede quedar de esclavo');
      session.onLinkStateChanged(LinkState.conflict, '');
      expect(session.linkLabel, contains('conflicto'));
    });

    test('IOS-97: un enlace rechazado dice por qué, y no solo «apagado»', () async {
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: FakeCaptureApi());
      await session.prepare();
      session.onLinkStateChanged(LinkState.off, 'secreto distinto: empareja de nuevo');
      expect(session.linkLabel, 'apagado · secreto distinto: empareja de nuevo');
      session.onLinkStateChanged(LinkState.off, '');
      expect(session.linkLabel, 'apagado');
    });

    test('el izquierdo es el maestro del reloj: queda listo sin esperar a nadie', () async {
      // Su hora es la del soporte por definición. Si el derecho no llega nunca, media
      // cancha es mejor que ninguna.
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);

      await session.prepare();

      expect(api.linkRole, CameraRole.left);
      expect(session.phase, SessionPhase.lista);
      expect(session.clockLabel, contains('maestro'));
    });
  });

  group('etiquetas de la cámara', () {
    test('la exposición se lee como obturación e ISO, no en segundos', () async {
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: FakeCaptureApi());
      expect(session.exposureLabel, 'AUTOMÁTICA');

      await session.prepare();

      expect(session.exposureLabel, 'bloqueada · 1/100 · ISO 320');
      expect(session.whiteBalanceLabel, 'bloqueado · 5400 K');
    });

    test('el código de tiempo avisa en cuanto falla un frame', () async {
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: FakeCaptureApi());
      expect(session.timecodeLabel, 'sin cámara');

      await session.prepare();
      expect(session.timecodeLabel, 'pintado en cada frame');

      session.status!.timecodeFailures = 3;
      expect(session.timecodeLabel, 'FALLA en 3 frames');
    });
  });

  group('cierre', () {
    test('si la pantalla se cierra mientras la cámara mide, prepare termina en silencio',
        () async {
      final FakeCaptureApi api = FakeCaptureApi()..configureGate = Completer<void>();
      final CaptureSession session = CaptureSession(role: CameraRole.right, api: api);

      final Future<void> preparing = session.prepare();
      session.dispose();
      api.configureGate!.complete();

      await preparing;
      // Y sin abrir el enlace: abierto después de cerrar la pantalla, nadie lo cerraba.
      expect(api.startLinkCalls, 0);
      expect(api.stopLinkCalls, 0);
    });

    test('se cierra el enlace aunque el aviso de su estado no haya llegado', () async {
      // `linkState` llega por un aviso del nativo. Si la pantalla se cerraba antes, el
      // enlace se quedaba abierto (bug 2 del 22-09).
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);
      await session.prepare();
      expect(session.linkState, LinkState.off);

      session.dispose();

      expect(api.stopLinkCalls, 1);
    });

    test('la pantalla vieja no cierra el enlace que ya abrió la nueva', () async {
      // Volver atrás e invertir los lados: la nueva abre su enlace antes de que se libere
      // la vieja. Cerrarlo entonces dejaba a la nueva sin enlace hasta reiniciar la app.
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession vieja = CaptureSession(role: CameraRole.left, api: api);
      await vieja.prepare();
      final CaptureSession nueva = CaptureSession(role: CameraRole.right, api: api);
      await nueva.prepare();

      vieja.dispose();
      expect(api.stopLinkCalls, 0);

      nueva.dispose();
      expect(api.stopLinkCalls, 1);
    });
  });

  group('un solo móvil', () {
    test('con la cámara en orden pasa a lista sin esperar reloj', () async {
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: FakeCaptureApi(), standalone: true);

      await session.prepare();

      expect(session.phase, SessionPhase.lista);
      expect(session.canRecord, isTrue);
      expect(session.clockLabel, 'sin reloj');
      expect(session.modeLabel, contains('SIN RELOJ'));
    });

    test('lo que invalida la cámara la sigue invalidando', () async {
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(status: fakeStatus(stabilizationDisabled: false)),
        standalone: true,
      );

      await session.prepare();

      expect(session.phase, SessionPhase.fallo);
      expect(session.canRecord, isFalse);
    });
  });

  group('avisos del nativo', () {
    test('una interrupción se enseña mientras dura', () {
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: FakeCaptureApi());

      session.onInterrupted('motivo 1');
      expect(session.interruption, 'motivo 1');

      session.onResumed();
      expect(session.interruption, isNull);
    });

    test('el cambio térmico se refleja en el estado', () async {
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: FakeCaptureApi());
      await session.prepare();

      session.onThermalStateChanged(ThermalState.serious);

      expect(session.status!.thermalState, ThermalState.serious);
    });

    test('refreshStatus relee el nativo solo cuando ya hay cámara', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);

      await session.refreshStatus();
      expect(api.statusCalls, 0);

      await session.prepare();
      await session.refreshStatus();
      expect(api.statusCalls, 1);
    });
  });

  group('fase de exposición', () {
    test('una fase buena se acepta sin reiniciar', () async {
      final FakeCaptureApi api = FakeCaptureApi(phases: <int>[2 * nsPerMillisecond]);
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api, phaseSettle: Duration.zero);

      await session.sortExposurePhase(masterPtsNs: _masterPts, frameIntervalNs: frame30);

      expect(api.restarts, 0);
      expect(session.phase, SessionPhase.lista);
    });

    test('una fase mala se reintenta hasta sortear una buena', () async {
      final FakeCaptureApi api = FakeCaptureApi(
        phases: <int>[15 * nsPerMillisecond, 12 * nsPerMillisecond, 1 * nsPerMillisecond],
      );
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api, phaseSettle: Duration.zero);

      await session.sortExposurePhase(masterPtsNs: _masterPts, frameIntervalNs: frame30);

      expect(api.restarts, 2);
      expect(session.exposurePhaseNs, nsPerMillisecond);
      expect(session.phase, SessionPhase.lista);
    });

    test('agotados los intentos se graba igual', () async {
      final FakeCaptureApi api = FakeCaptureApi(phases: <int>[16 * nsPerMillisecond]);
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api, phaseSettle: Duration.zero);

      await session.sortExposurePhase(masterPtsNs: _masterPts, frameIntervalNs: frame30);

      expect(api.restarts, exposurePhaseMaxAttempts - 1);
      expect(session.phase, SessionPhase.lista);
    });

    test('la etiqueta traduce la fase a centímetros de balón', () async {
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(phases: <int>[5 * nsPerMillisecond]),
        phaseSettle: Duration.zero,
      );

      await session.sortExposurePhase(masterPtsNs: _masterPts, frameIntervalNs: frame30);

      expect(session.phaseLabel, contains('15 cm'));
    });
  });

  group('reloj del soporte', () {
    test('al haber reloj se empuja el desfase al nativo y se pasa a ajustar fase', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final StreamController<ClockSample> samples = StreamController<ClockSample>();
      final CaptureSession session = CaptureSession(
        role: CameraRole.right,
        api: api,
        clockSamples: samples.stream,
        autoSortPhase: false,
      );
      await session.prepare();

      for (int i = 0; i < 4; i++) {
        samples.add(ClockSample(
          roundTripNs: 2 * nsPerMillisecond,
          offsetNs: 7 * nsPerMillisecond,
          localMonotonicNs: i * nsPerSecond,
        ));
      }
      await Future<void>.delayed(Duration.zero);

      expect(api.offsets, isNotEmpty);
      expect(api.offsets.last, 7 * nsPerMillisecond);
      expect(session.phase, SessionPhase.ajustandoFase);
      expect(session.clockLabel, contains('7.0 ms'));

      await samples.close();
      session.dispose();
    });

    test('los sellos del enlace dan reloj, y con reloj el derecho mide la fase solo', () async {
      final FakeCaptureApi api = FakeCaptureApi(phases: <int>[2 * nsPerMillisecond]);
      final CaptureSession session =
          CaptureSession(role: CameraRole.right, api: api, phaseSettle: Duration.zero);
      await session.prepare();
      session.onLinkStateChanged(LinkState.connected, 'iPhone (izquierda)');
      expect(session.linkLabel, 'conectado con iPhone (izquierda)');

      // El maestro va 7 ms por delante y la ida y vuelta son 2 ms.
      for (int i = 0; i < 4; i++) {
        final int t1 = i * nsPerSecond;
        final int t2 = t1 + 8 * nsPerMillisecond;
        session.onClockStamps(t1, t2, t2, t1 + 2 * nsPerMillisecond);
      }
      await pumpEventQueue();

      expect(api.offsets.last, 7 * nsPerMillisecond);
      expect(session.clockLabel, contains('7.0 ms ±1.0'));
      expect(session.exposurePhaseNs, 2 * nsPerMillisecond);
      expect(session.phase, SessionPhase.lista);
    });

    test('el esclavo que pierde el enlace dice SIN ENLACE y el reloj retenido, no LISTA (21-oct)', () async {
      final FakeCaptureApi api = FakeCaptureApi(phases: <int>[2 * nsPerMillisecond]);
      final CaptureSession session =
          CaptureSession(role: CameraRole.right, api: api, phaseSettle: Duration.zero);
      await session.prepare();
      session.onLinkStateChanged(LinkState.connected, 'iPhone (izquierda)');
      session.onClockEstimate(7 * nsPerMillisecond, 1.5, 12, nsPerMillisecond);
      await pumpEventQueue();
      final CaptureReadout r = CaptureReadout(session);
      expect(session.phase, SessionPhase.lista);
      expect(r.statusChipLabel, 'LISTA');
      expect(r.statusChipIsGood, isTrue);
      expect(session.clockHeldWithoutLink, isFalse);

      // El maestro se reinicia: la hora se guarda, pero ya no hay pareja.
      session.onLinkStateChanged(LinkState.searching, 've al otro pero no conecta');
      expect(session.clockHeldWithoutLink, isTrue);
      expect(session.clockLabel, endsWith(' · retenido, sin enlace'));
      expect(r.statusChipLabel, 'SIN ENLACE');
      expect(r.statusChipIsGood, isFalse);
      expect(r.rigReadings.firstWhere((CaptureReading x) => x.label == 'Reloj').tone, ZeroTone.bad);

      // Vuelve: LISTA otra vez, sin tocar nada.
      session.onLinkStateChanged(LinkState.connected, 'iPhone (izquierda)');
      expect(r.statusChipLabel, 'LISTA');
      expect(session.clockLabel, isNot(contains('retenido')));
    });

    test('el aviso del reloj nativo (IOS-13) también saca de esperandoReloj', () async {
      final FakeCaptureApi api = FakeCaptureApi(phases: <int>[2 * nsPerMillisecond]);
      final CaptureSession session =
          CaptureSession(role: CameraRole.right, api: api, phaseSettle: Duration.zero);
      await session.prepare();
      expect(session.phase, SessionPhase.esperandoReloj);

      // La cuenta vive en nativo: aquí solo llega la estimación ya hecha.
      session.onClockEstimate(7 * nsPerMillisecond, 1.5, 12, nsPerMillisecond);
      await pumpEventQueue();

      // El desfase NO vuelve a bajar por Pigeon: lo aplica el nativo por fotograma.
      expect(api.offsets, isEmpty);
      expect(session.clockLabel, contains('7.0 ms ±1.0'));
      expect(session.clockLabel, contains('1.5 ppm'));
      expect(session.phase, SessionPhase.lista); // midió la fase y quedó lista
    });

    test('si el maestro no contesta con sus PTS, se graba igual con la fase sin medir', () async {
      final FakeCaptureApi api = FakeCaptureApi()..masterPts = <int>[];
      final CaptureSession session =
          CaptureSession(role: CameraRole.right, api: api, phaseSettle: Duration.zero);
      await session.prepare();

      for (int i = 0; i < 4; i++) {
        final int t1 = i * nsPerSecond;
        session.onClockStamps(t1, t1 + nsPerMillisecond, t1 + nsPerMillisecond, t1 + 2 * nsPerMillisecond);
      }
      await pumpEventQueue();

      expect(api.restarts, 0);
      expect(session.phaseLabel, 'sin medir');
      expect(session.phase, SessionPhase.lista);
    });

    test('al cerrar la pantalla se cierra el enlace', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);
      await session.prepare();
      session.onLinkStateChanged(LinkState.searching, '');

      session.dispose();

      expect(api.stopLinkCalls, 1);
    });

    test('sin muestras la etiqueta lo dice en vez de mentir un cero', () {
      expect(
        CaptureSession(role: CameraRole.right, api: FakeCaptureApi()).clockLabel,
        'sin reloj',
      );
    });
  });

  group('grabación', () {
    test('arranca y para el nativo', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);

      await session.toggleRecording();
      expect(session.recording, isTrue);
      expect(api.startCalls, 1);

      await session.toggleRecording();
      expect(session.recording, isFalse);
      expect(api.stopCalls, 1);
    });

    test('parar y volver a grabar, sin cerrar la app', () async {
      // Pasaba en los dos móviles el 27-09: PARAR apagaba la camara entera y el siguiente
      // GRABAR se quedaba esperando frames que ya no llegaban. Habia que cerrar la app.
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);

      await session.toggleRecording();
      await session.toggleRecording();
      await session.toggleRecording();

      expect(session.recording, isTrue);
      expect(api.startCalls, 2);
      // Parar no suelta la camara: eso es lo que rompia la segunda grabacion.
      expect(api.releaseCalls, 0);
    });

    test('la cámara se suelta al salir de la pantalla, no al parar', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);
      await session.toggleRecording();
      await session.toggleRecording();
      expect(api.releaseCalls, 0);

      session.dispose();
      await Future<void>.delayed(Duration.zero);

      expect(api.releaseCalls, 1);
    });

    test('dos toques seguidos son una sola grabación', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);

      final Future<void> first = session.toggleRecording();
      final Future<void> second = session.toggleRecording();
      await Future.wait(<Future<void>>[first, second]);

      expect(api.startCalls, 1);
      expect(api.stopCalls, 0);
      expect(session.recording, isTrue);
    });

    test('si el nativo no puede grabar, se dice y la cámara sigue lista', () async {
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: FakeCaptureApi(failStart: true));

      await session.toggleRecording();

      expect(session.recording, isFalse);
      expect(session.phase, SessionPhase.lista);
      expect(session.problem, contains('disco lleno'));
    });

    test('tras un corte, la pantalla enseña el segmento nuevo que abrió el nativo', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);
      await session.prepare();
      await session.toggleRecording(save: true);
      expect(session.recordingFileName, 'left-1.mov');

      // El nativo reabrió en otro archivo y lo cuenta en el estado.
      session.status!
        ..recordingFile = 'Documents/left-77-2.mov'
        ..recordingSegment = 2;

      expect(session.recordingFileName, 'left-77-2.mov');
      expect(session.recordingLabel, endsWith('· left-77-2.mov · segmento 2'));
    });

    test('se sabe en qué archivo se graba y cuánto lleva', () async {
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: FakeCaptureApi());
      expect(session.recordingFileName, isNull);

      await session.toggleRecording(save: true);

      expect(session.recordingFileName, 'left-1.mov');
      expect(session.recordingLabel, matches(r'^\d\d:\d\d · left-1\.mov$'));
    });

    test('emitir sin guardar no deja fichero en el móvil', () async {
      // Lo de siempre: un partido son ~40 GB por móvil y llenaba el teléfono en dos.
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);

      await session.toggleRecording();

      expect(session.recording, isTrue, reason: 'emite igual');
      expect(api.lastSaveVideo, isFalse);
      expect(session.recordingFileName, isNull, reason: 'pero no graba');
    });

    test('IOS-57: la 4K va encendida por defecto si queda la reserva, hasta que se elige', () {
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: FakeCaptureApi());
      session.onStatus(fakeStatus(freeDiskBytes: 64000000000));
      expect(session.saveVideo, isTrue);
      session.onStatus(fakeStatus(freeDiskBytes: 39000000000));
      expect(session.saveVideo, isFalse, reason: 'menos de 40 GB');
      session.setSaveVideo(true);
      session.onStatus(fakeStatus(freeDiskBytes: 39000000000));
      expect(session.saveVideo, isTrue, reason: 'lo que elige el operador manda');
      expect(CaptureSession.defaultSaveVideo(phoneDiskReserveBytes), isTrue);
    });

    test('IOS-57: sin reserva de disco no hay 4K, la emisión sigue y se avisa', () async {
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: FakeCaptureApi(diskBelowReserve: true));
      await session.toggleRecording(save: true);
      expect(session.recording, isTrue);
      expect(session.recordingFileName, isNull);
      expect(session.problem, noLocalRecordingProblem);
    });

    test('el interruptor de guardar manda también en el otro móvil', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: api, serverHost: '10.0.0.5');
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');

      session.setSaveVideo(true);
      await session.toggleRecording();

      expect(api.lastSaveVideo, isTrue);
      expect(api.peerCommands, contains(RigCommand.recordAndSave));

      // Y el derecho obedece: guarda solo si se lo dicen.
      final FakeCaptureApi apiDer = FakeCaptureApi();
      final CaptureSession derecho = CaptureSession(role: CameraRole.right, api: apiDer);
      derecho.onPeerCommand(RigCommand.record);
      await Future<void>.delayed(Duration.zero);
      expect(apiDer.lastSaveVideo, isFalse);
    });
  });

  group('emisión', () {
    test('cada lado publica en su path, con el búfer de Starlink', () {
      final CaptureSession left = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(),
        serverHost: '10.10.18.100',
      );
      final CaptureSession right = CaptureSession(
        role: CameraRole.right,
        api: FakeCaptureApi(),
        serverHost: 'pod.football.ai',
      );

      expect(left.streamUrl, 'srt://10.10.18.100:8890?streamid=publish:rig/izquierda&latency=1000');
      expect(right.streamUrl, 'srt://pod.football.ai:8890?streamid=publish:rig/derecha&latency=1000');
    });

    test('sin servidor no se emite: solo se graba', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(role: CameraRole.left, api: api);

      expect(session.streamUrl, '');
      await session.toggleRecording();

      expect(api.lastSrtUrl, '');
      expect(session.streamLabel, contains('sin servidor'));
    });

    test('al grabar se pasa la URL de emisión al nativo', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: api, serverHost: '10.0.0.5');

      await session.toggleRecording();

      expect(api.lastSrtUrl, startsWith('srt://10.0.0.5:8890'));
    });

    test('el izquierdo pone a grabar al derecho, y a parar', () async {
      // En la cancha, poner a grabar los dos a mano es donde se queda uno sin grabar.
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: api, serverHost: '10.0.0.5');
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');

      await session.toggleRecording();
      expect(api.peerCommands, <RigCommand>[RigCommand.record]);

      await session.toggleRecording();
      expect(api.peerCommands, <RigCommand>[RigCommand.record, RigCommand.stop]);
    });

    test('sin enlace no se manda nada: quien está solo graba solo', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: api, serverHost: '10.0.0.5');

      await session.toggleRecording();

      expect(session.recording, isTrue);
      expect(api.peerCommands, isEmpty);
    });

    test('el derecho nunca manda: dos móviles mandándose serían un bucle', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session =
          CaptureSession(role: CameraRole.right, api: api, serverHost: '10.0.0.5');
      session.onLinkStateChanged(LinkState.connected, 'iPhone (izquierda)');

      await session.toggleRecording();

      expect(api.peerCommands, isEmpty);
    });

    test('el derecho obedece la orden del izquierdo', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session =
          CaptureSession(role: CameraRole.right, api: api, serverHost: '10.0.0.5');
      session.onLinkStateChanged(LinkState.connected, 'iPhone (izquierda)');

      session.onPeerCommand(RigCommand.record);
      await Future<void>.delayed(Duration.zero);
      expect(session.recording, isTrue);

      // Repetir la orden no abre una segunda grabación.
      session.onPeerCommand(RigCommand.record);
      await Future<void>.delayed(Duration.zero);
      expect(session.recording, isTrue);

      session.onPeerCommand(RigCommand.stop);
      await Future<void>.delayed(Duration.zero);
      expect(session.recording, isFalse);
    });

    test('CALIBRAR: graba en los dos, sube, avisa del resultado y arranca la emisión',
        () async {
      // El flujo entero de un toque, tal como se pidió: antes eran cuatro pasos a mano y
      // salían grabaciones de 1 GB que tardaban hora y media (medido el 27-09).
      final FakeCaptureApi api = FakeCaptureApi();
      final _FakeUploader panel = _FakeUploader(calibrating: true)
        ..result = const CalibrationResult(
          attempt: 4,
          ok: true,
          message: 'calibrado con 60 de 147 puntos',
          hint: '',
        );
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: api,
        serverHost: 'rtmp://rig:c@1.2.3.4:1935?panel=http://1.2.3.4:8090',
        uploader: (Uri uri, CameraRole rol, ({String user, String password})? creds) => panel,
      );
      await session.prepare();
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');
      expect(session.canCalibrate, isTrue);

      await session.calibrateNow();

      // Mandó calibrar al derecho, subió, y el soporte quedó calibrado...
      expect(api.peerCommands.first, RigCommand.calibrate);
      expect(panel.file, isNotNull);
      expect(session.calibrationResult?.ok, isTrue);
      expect(session.calibrationResultLabel, startsWith('CALIBRADO'));
      // ...así que arrancó la emisión, en los dos.
      expect(session.recording, isTrue);
      expect(api.peerCommands, contains(RigCommand.record));
    });

    test('si no calibra, se dice por qué y no se arranca a emitir', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final _FakeUploader panel = _FakeUploader(calibrating: true)
        ..result = const CalibrationResult(
          attempt: 2,
          ok: false,
          message: 'solo 28 de 76 emparejamientos son coherentes con una rotacion',
          hint: 'apunta a algo lejano, a mas de diez metros',
        );
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: api,
        serverHost: 'rtmp://rig:c@1.2.3.4:1935?panel=http://1.2.3.4:8090',
        uploader: (Uri uri, CameraRole rol, ({String user, String password})? creds) => panel,
      );
      await session.prepare();
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');

      await session.calibrateNow();

      expect(session.calibrationResultLabel, startsWith('NO CALIBRÓ'));
      expect(session.calibrationResultLabel, contains('diez metros'));
      expect(session.recording, isFalse, reason: 'sin soporte bueno no se emite');
    });

    test('el clip dura lo que dice la constante, y para solo', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: api,
        serverHost: 'rtmp://rig:c@1.2.3.4:1935?panel=http://1.2.3.4:8090',
        uploader: (Uri uri, CameraRole rol, ({String user, String password})? creds) =>
            _FakeUploader(),
      );
      await session.prepare();
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');

      await fakeAsync((FakeAsync async) {
        unawaited(session.calibrateNow());
        async.flushMicrotasks();
        expect(session.recording, isTrue);

        async.elapse(const Duration(seconds: 9));
        expect(session.recording, isTrue, reason: 'antes de los diez segundos sigue');

        async.elapse(const Duration(seconds: 2));
        async.flushMicrotasks();
        expect(session.recording, isFalse, reason: 'para sola a los diez segundos');
      });
    });

    test('el derecho, al recibir calibrate, graba su clip sin que nadie lo toque', () {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = CaptureSession(
        role: CameraRole.right,
        api: api,
        serverHost: 'rtmp://rig:c@1.2.3.4:1935?panel=http://1.2.3.4:8090',
      );
      session.onLinkStateChanged(LinkState.connected, 'iPhone (izquierda)');

      fakeAsync((FakeAsync async) {
        session.onPeerCommand(RigCommand.calibrate);
        async.flushMicrotasks();
        expect(session.recording, isTrue);

        async.elapse(const Duration(seconds: 11));
        async.flushMicrotasks();
        expect(session.recording, isFalse);
        // Y el derecho nunca manda ordenes, ni siquiera haciendo su clip.
        expect(api.peerCommands, isEmpty);
      });
    });

    test('solo el izquierdo ofrece calibrar', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession derecho = CaptureSession(
        role: CameraRole.right,
        api: api,
        serverHost: 'rtmp://rig:c@1.2.3.4:1935?panel=http://1.2.3.4:8090',
      );
      await derecho.prepare();
      expect(derecho.canCalibrate, isFalse);

      // Y con un solo movil no hay soporte que calibrar.
      final CaptureSession solo = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(),
        serverHost: 'rtmp://rig:c@1.2.3.4:1935?panel=http://1.2.3.4:8090',
        standalone: true,
      );
      await solo.prepare();
      expect(solo.canCalibrate, isFalse);
    });

    test('la etiqueta dice en qué está la emisión y avisa cuando va mal', () async {
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(status: fakeStatus(streamState: StreamState.streaming)),
        serverHost: '10.0.0.5',
      );
      await session.prepare();
      expect(session.streamLabel, 'EMITIENDO por SRT a 10.0.0.5 · 15 Mbit/s');
      expect(session.streamInTrouble, isFalse);

      session.status!
        ..streamState = StreamState.reconnecting
        ..streamDetail = 'se perdió el enlace';
      expect(session.streamLabel, 'RECONECTANDO · se perdió el enlace');
      expect(session.streamInTrouble, isTrue);
    });

    test('la etiqueta enseña el bitrate real cuando la red obligó a bajarlo', () async {
      // Medido contra un pod: 2 Mbit/s de subida con 15 codificados llegaban con minutos
      // de retraso. El nativo baja el bitrate y la pantalla tiene que decir a cuánto va.
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(
          status: fakeStatus(streamState: StreamState.streaming, streamBitrateBps: 6200000),
        ),
        serverHost: 'rtmp://rig:clave@47.47.180.47:33185',
      );
      await session.prepare();
      expect(session.streamLabel, 'EMITIENDO por RTMP a 47.47.180.47 · 6.2 Mbit/s');
      expect(CaptureSession.formatMbps(15000000), '15');
    });
  });

  group('defaultSettings', () {
    test('son los del ADR 0012, no preferencias', () {
      final CaptureSettings settings = defaultSettings(CameraRole.left);

      expect(settings.width, 3840);
      expect(settings.height, 2160);
      expect(settings.cropToPlayableBand, isTrue);
      // Múltiplo de la frecuencia de red: si no, los focos dan bandas.
      expect(settings.shutterDenominator % 50, 0);
    });
  });

  group('subir la grabación para calibrar', () {
    const String qr = 'rtmp://camara:clave@1.2.3.4:17377?panel=https://abc-8090.proxy.runpod.net';

    Future<CaptureSession> grabada({
      required _FakeUploader subida,
      String server = qr,
      bool standalone = false,
    }) async {
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(),
        serverHost: server,
        standalone: standalone,
        uploader: (Uri panel, CameraRole role, ({String user, String password})? credentials) =>
            subida..seen = (panel: panel, role: role, credentials: credentials),
      );
      await session.prepare();
      await session.toggleRecording(save: true);
      await session.toggleRecording(); // grabar y parar: ya hay fichero
      return session;
    }

    test('sin grabación no hay nada que subir', () async {
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: FakeCaptureApi(), serverHost: qr);
      await session.prepare();

      expect(session.canUploadForCalibration, isFalse);
    });

    test('grabando no se sube: el fichero todavía está abierto', () async {
      final CaptureSession session = await grabada(subida: _FakeUploader());
      await session.toggleRecording();

      expect(session.recording, isTrue);
      expect(session.canUploadForCalibration, isFalse);
    });

    test('sube la última grabación al panel del QR, con las credenciales de las cámaras', () async {
      final _FakeUploader subida = _FakeUploader(calibrating: true);
      final CaptureSession session = await grabada(subida: subida);
      expect(session.canUploadForCalibration, isTrue);

      await session.uploadForCalibration();

      expect(subida.seen!.panel, Uri.parse('https://abc-8090.proxy.runpod.net'));
      expect(subida.seen!.credentials, (user: 'camara', password: 'clave'));
      expect(subida.file!.path, endsWith('left-1.mov'));
      expect(session.calibrationUpload, CalibrationUpload.subida);
      expect(session.calibrationUploadLabel, 'SUBIDA · EL SERVIDOR CALIBRA');
    });

    test('si falta la del otro móvil lo dice', () async {
      final CaptureSession session = await grabada(subida: _FakeUploader());

      await session.uploadForCalibration();

      expect(session.calibrationUploadLabel, 'SUBIDA · FALTA LA DEL OTRO MÓVIL');
    });

    test('mientras sube enseña cuánto lleva', () async {
      final _FakeUploader subida = _FakeUploader(progress: <int>[4 * 1048576])
        ..gate = Completer<void>();
      final CaptureSession session = await grabada(subida: subida);

      final Future<void> subiendo = session.uploadForCalibration();
      await pumpEventQueue();

      expect(session.calibrationUploadLabel, 'SUBIENDO 4 / 8 MB');
      expect(session.canUploadForCalibration, isFalse); // no se lanza dos veces
      subida.gate!.complete();
      await subiendo;
    });

    test('si falla, dice por qué y deja reintentar', () async {
      final CaptureSession session = await grabada(subida: _FakeUploader(error: 'la red no deja'));

      await session.uploadForCalibration();

      expect(session.calibrationUpload, CalibrationUpload.fallo);
      expect(session.uploadProblem, 'la red no deja');
      expect(session.calibrationUploadLabel, 'NO SE SUBIÓ · REINTENTAR');
      expect(session.canUploadForCalibration, isTrue);
    });

    test('con un solo móvil no hay soporte que calibrar', () async {
      final CaptureSession session = await grabada(subida: _FakeUploader(), standalone: true);

      expect(session.canUploadForCalibration, isFalse);
    });

    test('sin servidor no hay a dónde subir', () async {
      final CaptureSession session = await grabada(subida: _FakeUploader(), server: '');

      expect(session.canUploadForCalibration, isFalse);
    });
  });

  group('EMITIR en la arquitectura B (IOS-58)', () {
    CaptureSession maestro(FakeCaptureApi api, FakeRigApi rig, {String server = ''}) => CaptureSession(
      role: CameraRole.left,
      api: api,
      rigApi: rig,
      linkMode: LinkMode.aware,
      serverHost: server,
    );

    test('el enlace elegido llega a startLink; por defecto, el Multipeer de siempre', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      await CaptureSession(role: CameraRole.left, api: api).prepare();
      expect(api.lastLinkMode, LinkMode.multipeer);

      final FakeCaptureApi aware = FakeCaptureApi();
      final CaptureSession b = maestro(aware, FakeRigApi());
      await b.prepare();
      expect(aware.lastLinkMode, LinkMode.aware);
      expect(b.programMode, isTrue);
      expect(CaptureSession(role: CameraRole.left, api: api).programMode, isFalse);
    });

    test('con un solo móvil o en el banco del enlace no hay programa', () {
      for (final CaptureSession s in <CaptureSession>[
        CaptureSession(role: CameraRole.left, api: FakeCaptureApi(), linkMode: LinkMode.wifi, standalone: true),
        CaptureSession(role: CameraRole.left, api: FakeCaptureApi(), linkMode: LinkMode.wifi, linkOnly: true),
      ]) {
        expect(s.programMode, isFalse);
      }
    });

    test('un toque en el maestro: la 4K sin pod, el programa y la orden al esclavo; parar, todo', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final FakeRigApi rig = FakeRigApi();
      // Aunque haya un pod guardado, en la arquitectura B no se le manda nada.
      final CaptureSession session = maestro(api, rig, server: '10.0.0.5');
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');

      session.setSaveVideo(true);
      await session.toggleRecording();

      expect(session.recording, isTrue);
      expect(api.lastSrtUrl, '');
      expect(api.lastSaveVideo, isTrue);
      expect(rig.startCalls, 1);
      expect(api.peerCommands.last, RigCommand.recordAndSave);

      await session.toggleRecording();

      expect(session.recording, isFalse);
      expect(rig.stopCalls, 1);
      expect(api.stopCalls, 1);
      expect(api.peerCommands.last, RigCommand.stop);
      expect(session.program, isNull);
    });

    test('PARAR lo quita del aire con el programa todavía en marcha', () async {
      final FakeRigApi rig = FakeRigApi();
      final CaptureSession session = maestro(FakeCaptureApi(), rig);
      final List<bool> enMarcha = <bool>[];
      session.beforeStop = () async => enMarcha.add(rig.running);
      await session.toggleRecording();
      expect(enMarcha, isEmpty);
      await session.toggleRecording();
      expect(enMarcha, <bool>[true]);
      expect(rig.running, isFalse);
    });

    test('«Guardar vídeo» antes de EMITIR solo cambia el ajuste: EMITIR lo lleva al esclavo', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = maestro(api, FakeRigApi());
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');

      // El esclavo toma `record`/`recordAndSave` como EMITIR: el interruptor no lo manda.
      session.setSaveVideo(true);
      session.setSaveVideo(false);
      session.setSaveVideo(true);
      await Future<void>.delayed(Duration.zero);
      expect(session.saveVideo, isTrue);
      expect(api.peerCommands, isEmpty);

      await session.toggleRecording();
      expect(api.lastSaveVideo, isTrue);
      expect(api.peerCommands, <RigCommand>[RigCommand.recordAndSave]);

      // Emitiendo no se cambia, como el interruptor apagado de la pantalla.
      session.setSaveVideo(false);
      await Future<void>.delayed(Duration.zero);
      expect(session.saveVideo, isTrue);
      expect(api.peerCommands, <RigCommand>[RigCommand.recordAndSave]);

      // Y el esclavo que vuelve recibe lo que se emitió.
      session.onLinkStateChanged(LinkState.searching, 'iPhone (derecha)');
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');
      await Future<void>.delayed(Duration.zero);
      expect(api.peerCommands, <RigCommand>[RigCommand.recordAndSave, RigCommand.recordAndSave]);

      // Después de PARAR se vuelve a poder cambiar, sin orden.
      await session.toggleRecording();
      session.setSaveVideo(false);
      await Future<void>.delayed(Duration.zero);
      expect(session.saveVideo, isFalse);
      expect(api.peerCommands.last, RigCommand.stop);
    });

    test('con Multipeer, «Guardar vídeo» manda la orden al momento, lo de siempre', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session =
          CaptureSession(role: CameraRole.left, api: api, serverHost: '10.0.0.5');
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');

      session.setSaveVideo(true);
      await Future<void>.delayed(Duration.zero);
      expect(api.peerCommands, <RigCommand>[RigCommand.recordAndSave]);
      session.setSaveVideo(false);
      await Future<void>.delayed(Duration.zero);
      expect(api.peerCommands, <RigCommand>[RigCommand.recordAndSave, RigCommand.record]);
    });

    test('si el programa no arranca, se cierra la 4K, no se ordena nada y se dice por qué', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final FakeRigApi rig = FakeRigApi(startProblem: 'sin el enlace de Network');
      final CaptureSession session = maestro(api, rig);
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');

      await session.toggleRecording();

      expect(session.recording, isFalse);
      expect(session.phase, SessionPhase.lista);
      expect(session.problem, 'no se pudo emitir: sin el enlace de Network');
      expect(api.stopCalls, 1);
      expect(api.peerCommands, isEmpty);
    });

    test('el esclavo no emite solo: arranca con la orden del maestro y para con la suya', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final FakeRigApi rig = FakeRigApi(status: fakeProgramStatus(master: false));
      final CaptureSession esclavo = CaptureSession(
        role: CameraRole.right,
        api: api,
        rigApi: rig,
        linkMode: LinkMode.wifi,
        autoSortPhase: false,
      );
      esclavo.onRigRole(RigRole.slave, 1, null);
      esclavo.phase = SessionPhase.lista;

      expect(esclavo.waitsForMaster, isTrue);
      expect(esclavo.canRecord, isFalse);

      esclavo.onPeerCommand(RigCommand.record);
      await Future<void>.delayed(Duration.zero);
      expect(esclavo.recording, isTrue);
      expect(rig.startCalls, 1);
      expect(api.lastSrtUrl, '');
      expect(api.lastSaveVideo, isFalse);
      // Emitiendo, el esclavo sí puede parar el suyo.
      expect(esclavo.canRecord, isTrue);

      esclavo.onPeerCommand(RigCommand.stop);
      await Future<void>.delayed(Duration.zero);
      expect(esclavo.recording, isFalse);
      expect(rig.stopCalls, 1);
      expect(api.peerCommands, isEmpty, reason: 'el esclavo nunca manda');
    });

    CaptureSession esclavoDe(FakeCaptureApi api, FakeRigApi rig) => CaptureSession(
      role: CameraRole.right,
      api: api,
      rigApi: rig,
      linkMode: LinkMode.wifi,
      phaseSettle: Duration.zero,
    );

    test('EMITIR mientras el esclavo mide la fase: sigue al aire y el PARAR se cumple', () async {
      // La fase es mala: sin el arreglo, además, se reiniciaría la cámara al aire.
      final FakeCaptureApi api = FakeCaptureApi(phases: <int>[15 * nsPerMillisecond])
        ..masterPtsGate = Completer<void>();
      final FakeRigApi rig = FakeRigApi(status: fakeProgramStatus(master: false));
      final CaptureSession esclavo = esclavoDe(api, rig);
      await esclavo.prepare();
      esclavo.onClockEstimate(7 * nsPerMillisecond, 1.5, 12, nsPerMillisecond);
      await pumpEventQueue();
      expect(esclavo.phase, SessionPhase.ajustandoFase);

      esclavo.onPeerCommand(RigCommand.record);
      await pumpEventQueue();
      expect(esclavo.recording, isTrue);

      api.masterPtsGate!.complete();
      await pumpEventQueue();
      expect(esclavo.recording, isTrue, reason: 'medir la fase no puede quitarlo del aire');
      expect(api.restarts, 0, reason: 'la cámara no se reinicia emitiendo');

      esclavo.onPeerCommand(RigCommand.stop);
      await pumpEventQueue();
      expect(esclavo.recording, isFalse);
      expect(rig.stopCalls, 1);
    });

    test('el PARAR que llega con el arranque a medias se cumple al terminar', () async {
      final FakeCaptureApi api = FakeCaptureApi()..startGate = Completer<void>();
      final FakeRigApi rig = FakeRigApi(status: fakeProgramStatus(master: false));
      final CaptureSession esclavo = esclavoDe(api, rig)..phase = SessionPhase.lista;

      esclavo.onPeerCommand(RigCommand.record);
      await pumpEventQueue();
      esclavo.onPeerCommand(RigCommand.stop);
      api.startGate!.complete();
      await pumpEventQueue();

      expect(esclavo.recording, isFalse);
      expect(rig.startCalls, 1);
      expect(rig.stopCalls, 1);
    });

    test('el esclavo que llega con el programa en marcha recibe la orden otra vez', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final CaptureSession session = maestro(api, FakeRigApi());

      await session.toggleRecording();
      expect(api.peerCommands, isEmpty, reason: 'sin enlace no hay a quién');

      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');
      await Future<void>.delayed(Duration.zero);
      expect(api.peerCommands, <RigCommand>[RigCommand.record]);

      // Un aviso repetido de «conectado» no la repite.
      session.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');
      await Future<void>.delayed(Duration.zero);
      expect(api.peerCommands, <RigCommand>[RigCommand.record]);

      // Con el Multipeer de siempre, nada cambia.
      final FakeCaptureApi pod = FakeCaptureApi();
      final CaptureSession viejo = CaptureSession(role: CameraRole.left, api: pod, serverHost: '10.0.0.5');
      await viejo.toggleRecording();
      viejo.onLinkStateChanged(LinkState.connected, 'iPhone (derecha)');
      await Future<void>.delayed(Duration.zero);
      expect(pod.peerCommands, isEmpty);
    });

    test('mientras emite, el estado del programa se lee con el de la cámara', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final FakeRigApi rig = FakeRigApi();
      final CaptureSession session = maestro(api, rig);
      await session.prepare();

      await session.refreshStatus();
      expect(rig.statusCalls, 0, reason: 'sin emitir no hay programa que leer');

      await session.toggleRecording();
      await session.refreshStatus();
      expect(rig.statusCalls, 1);
      expect(session.program?.srtState, 'publishing');
    });

    test('calibrar con el pod no se ofrece en la arquitectura B', () async {
      final CaptureSession session = maestro(FakeCaptureApi(), FakeRigApi(), server: '10.0.0.5');
      await session.prepare();
      expect(session.phase, SessionPhase.lista);
      expect(session.canCalibrate, isFalse);
    });
  });

  group('«Una cámara (sin pareja)» (2026-10-15)', () {
    CaptureSession sola(FakeCaptureApi api, FakeRigApi rig, CameraRole role, {bool prefersMaster = false}) =>
        CaptureSession(
          role: role,
          api: api,
          rigApi: rig,
          linkMode: LinkMode.single,
          prefersMaster: prefersMaster,
          serverHost: '10.0.0.5',
        );

    test('del lado que sea: abre «sin enlace», dirige y queda LISTA sin reloj ni fase', () async {
      for (final CameraRole lado in CameraRole.values) {
        final FakeCaptureApi api = FakeCaptureApi();
        final CaptureSession session = sola(api, FakeRigApi(), lado);
        await session.prepare();

        expect(api.lastLinkMode, LinkMode.single);
        expect(api.lastPrefersMaster, isTrue, reason: 'no hay con quién negociar quién dirige');
        expect(session.singleCamera, isTrue);
        expect(session.programMode, isTrue);
        expect(session.isRigMaster, isTrue);
        expect(session.phase, SessionPhase.lista);
        expect(session.waitsForMaster, isFalse);
        expect(session.canRecord, isTrue);
        expect(session.canCalibrate, isFalse);
        expect(session.linkLabel, 'sin pareja: una cámara');
        expect(session.clockLabel, 'propio: una cámara, sin pareja');
        expect(session.modeLabel, 'una cámara · sin pareja');
      }
    });

    test('EMITIR arranca el programa y la 4K sin pod ni órdenes; PARAR, todo', () async {
      final FakeCaptureApi api = FakeCaptureApi();
      final FakeRigApi rig = FakeRigApi();
      final CaptureSession session = sola(api, rig, CameraRole.right);
      await session.prepare();
      // Ni un «conectado» de más le hace mandar nada a nadie.
      session.onLinkStateChanged(LinkState.connected, 'nadie');

      session.setSaveVideo(true);
      await session.toggleRecording();
      expect(session.recording, isTrue);
      expect(api.lastSrtUrl, '', reason: 'nada al pod aunque haya uno guardado');
      expect(api.lastSaveVideo, isTrue, reason: '«Guardar vídeo», la 4K propia');
      expect(rig.startCalls, 1);
      expect(api.peerCommands, isEmpty);

      await session.refreshStatus();
      expect(rig.statusCalls, 1);

      await session.toggleRecording();
      expect(session.recording, isFalse);
      expect(rig.stopCalls, 1);
      expect(api.stopCalls, 1);
      expect(api.peerCommands, isEmpty);
    });

    test('un rol de esclavo que llegara del nativo no le quita el mando', () async {
      final CaptureSession session = sola(FakeCaptureApi(), FakeRigApi(), CameraRole.right);
      await session.prepare();
      session.onRigRole(RigRole.slave, 3, null);
      expect(session.isRigMaster, isTrue);
      expect(session.waitsForMaster, isFalse);
    });

    test('los otros modos no son «Una cámara», y «Un solo móvil» sigue siendo el suyo', () {
      for (final LinkMode modo in <LinkMode>[LinkMode.multipeer, LinkMode.wifi, LinkMode.aware, LinkMode.ethernet]) {
        expect(CaptureSession(role: CameraRole.left, api: FakeCaptureApi(), linkMode: modo).singleCamera, isFalse);
      }
      final CaptureSession standalone = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(),
        linkMode: LinkMode.single,
        standalone: true,
      );
      expect(standalone.singleCamera, isFalse);
      expect(standalone.programMode, isFalse);
      expect(standalone.modeLabel, 'un solo móvil · SIN RELOJ');
    });

    test('el foco: automático continuo con «Una cámara», congelado con el soporte', () async {
      final FakeCaptureApi sola = FakeCaptureApi();
      await CaptureSession(role: CameraRole.left, api: sola, linkMode: LinkMode.single).prepare();
      expect(sola.lastSettings?.autoFocus, isTrue, reason: 'como la app Cámara del iPhone');

      final FakeCaptureApi soporte = FakeCaptureApi();
      await CaptureSession(role: CameraRole.left, api: soporte, linkMode: LinkMode.aware).prepare();
      expect(soporte.lastSettings?.autoFocus, isFalse, reason: 'la calibración cuenta con una focal fija');
      expect(defaultSettings(CameraRole.left).autoFocus, isFalse);
    });

    test('IOS-99: EMITIR pide al nativo la resolución elegida, 1080p de partida', () async {
      for (final ProgramResolution elegida in ProgramResolution.values) {
        final FakeRigApi rig = FakeRigApi();
        final CaptureSession session = CaptureSession(
          role: CameraRole.left,
          api: FakeCaptureApi(),
          rigApi: rig,
          linkMode: LinkMode.single,
          resolution: elegida,
        );
        await session.prepare();
        await session.toggleRecording();
        expect(rig.lastResolution, elegida);
      }
      expect(
        CaptureSession(role: CameraRole.left, api: FakeCaptureApi(), linkMode: LinkMode.single).resolution,
        ProgramResolution.p1080,
      );
    });

    test('2026-10-30: «Una cámara» pide su zoom; la lente entera (0,5×) de partida', () async {
      for (final double elegido in singleZooms) {
        final FakeRigApi rig = FakeRigApi();
        final CaptureSession session = CaptureSession(
          role: CameraRole.left,
          api: FakeCaptureApi(),
          rigApi: rig,
          linkMode: LinkMode.single,
          zoom: elegido,
        );
        await session.prepare();
        await session.toggleRecording();
        expect(rig.lastZoom, elegido);
      }
      expect(CaptureSession(role: CameraRole.left, api: FakeCaptureApi(), linkMode: LinkMode.single).zoom, 0.5);
      expect(singleZooms.map(CaptureSession.zoomLabel), <String>['0,5×', '1×', '2×']);
    });

    test('ADR 0035: la cámara se abre con la lente real, con una y con dos cámaras (enmienda del 2026-11-04)',
        () async {
      final FakeCaptureApi una = FakeCaptureApi();
      await CaptureSession(role: CameraRole.left, api: una, rigApi: FakeRigApi(), linkMode: LinkMode.single, zoom: 2)
          .prepare();
      expect(una.lastSettings!.lensZoom, 2);

      final FakeCaptureApi dos = FakeCaptureApi();
      await CaptureSession(role: CameraRole.left, api: dos, rigApi: FakeRigApi(), linkMode: LinkMode.aware, zoom: 1)
          .prepare();
      expect(dos.lastSettings!.lensZoom, 1, reason: 'con el soporte de dos también se elige la lente');

      // Sin programa (al pod por Multipeer) no hay lente que elegir: la ultra.
      final FakeCaptureApi pod = FakeCaptureApi();
      await CaptureSession(role: CameraRole.left, api: pod, linkMode: LinkMode.multipeer, zoom: 2).prepare();
      expect(pod.lastSettings!.lensZoom, singleDefaultZoom);
    });

    test('la geometría en palabras: la calibración de cada lente, la lente real y sin calibrar', () {
      expect(CaptureReadout.geometryLabel('rig.json'), 'calibrada · rig.json');
      expect(CaptureReadout.geometryLabel('rig-1x.json'), 'calibrada · rig-1x.json');
      expect(CaptureReadout.geometryLabel('nominal'), 'NOMINAL · sin Documents/rig.json');
      expect(CaptureReadout.geometryLabel('sin calibrar para 1×'), 'sin calibrar para 1×');
    });

    test('2026-10-30: el soporte de dos pide siempre la lente entera aunque le llegue otro zoom', () async {
      final FakeRigApi rig = FakeRigApi();
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(),
        rigApi: rig,
        linkMode: LinkMode.aware,
        zoom: 2,
      );
      await session.prepare();
      await session.toggleRecording();
      expect(rig.lastZoom, singleDefaultZoom);
    });

    test('IOS-99: el soporte de dos pide 1080p aunque le llegue otra', () async {
      final FakeRigApi rig = FakeRigApi();
      final CaptureSession session = CaptureSession(
        role: CameraRole.left,
        api: FakeCaptureApi(),
        rigApi: rig,
        linkMode: LinkMode.aware,
        resolution: ProgramResolution.p720,
      );
      await session.prepare();
      await session.toggleRecording();
      expect(rig.lastResolution, ProgramResolution.p1080);
    });
  });
}

/// Un subidor que no sube: dice lo que le pidieron y contesta lo que toca.
class _FakeUploader extends CalibrationUploader {
  _FakeUploader({this.calibrating = false, this.error, this.progress = const <int>[]})
      : super(panel: Uri.parse('http://nadie'), role: CameraRole.left);

  final bool calibrating;
  final String? error;
  final List<int> progress;

  /// Lo que el panel contesta cuando se le pregunta cómo fue. `null` = no contestó a
  /// tiempo, que es distinto de «falló».
  CalibrationResult? result;
  int attempts = 0;
  Completer<void>? gate;
  ({Uri panel, CameraRole role, ({String user, String password})? credentials})? seen;
  File? file;

  @override
  Future<bool> upload(File file, {void Function(int sent, int total)? onProgress}) async {
    this.file = file;
    for (final int sent in progress) {
      onProgress?.call(sent, 8 * 1048576);
    }
    await gate?.future;
    if (error != null) {
      throw CalibrationUploadException(error!);
    }
    return calibrating;
  }

  @override
  Future<int> lastAttempt() async => attempts;

  @override
  Future<CalibrationResult?> waitForResult({
    required int previousAttempt,
    Duration timeout = calibrationResultTimeout,
    Duration pollDelay = calibrationPollDelay,
  }) async =>
      result;
}
