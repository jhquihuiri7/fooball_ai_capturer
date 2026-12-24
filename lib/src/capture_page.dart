/// El móvil que está en el soporte.
///
/// El orden de la pantalla es el orden en que se mira, y no al revés:
///
/// 1. **la imagen**, con lo urgente encima —grabando o no, cuánto lleva, resolución,
///    obturación y fase—, porque un encuadre torcido se ve en la imagen y en ningún
///    otro sitio;
/// 2. **GRABAR**, a 72 px de alto: el control que decide el partido se acierta sin
///    mirar y con la mano sudada;
/// 3. **el banner** debajo del botón, no encima, porque confirma lo que acabas de
///    pulsar;
/// 4. **un problema, si lo hay**, antes que cualquier dato. Si hay algo que impide
///    grabar es lo primero que hay que leer, no la fila catorce;
/// 5. **los datos**, en cuatro tarjetas con nombre. Veinte filas planas son una lista
///    donde una alarma no se distingue de la batería.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:football_ai_capture/src/ads/ad_director.dart';
import 'package:football_ai_capture/src/ads/ad_pack_downloader.dart';
import 'package:football_ai_capture/src/calibration_card.dart';
import 'package:football_ai_capture/src/capture_labels.dart';
import 'package:football_ai_capture/src/auto_emitir.dart';
import 'package:football_ai_capture/src/capture_session.dart';
import 'package:football_ai_capture/src/cloud/brand_shelf.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart' show CloudText;
import 'package:football_ai_capture/src/cloud/org_on_air.dart';
import 'package:football_ai_capture/src/cloud/server_lost_card.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/event_kind.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/generated/rig_api.g.dart';
import 'package:football_ai_capture/src/graphics/rig_overlay_sink.dart';
import 'package:football_ai_capture/src/graphics/wear_brand.dart';
import 'package:football_ai_capture/src/mando_qr_sheet.dart';
import 'package:football_ai_capture/src/match_state.dart' show matchStateKey;
import 'package:football_ai_capture/src/on_air_memory.dart';
import 'package:football_ai_capture/src/preflight.dart';
import 'package:football_ai_capture/src/server/camera_control.dart';
import 'package:football_ai_capture/src/server/master_host.dart';
import 'package:football_ai_capture/src/server/program_replay.dart';
import 'package:football_ai_capture/src/server/program_video.dart';
import 'package:football_ai_capture/src/server/replica.dart';
import 'package:football_ai_capture/src/server/rig_time.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_mark.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/tunnel/relay_channel.dart';
import 'package:football_ai_capture/src/tunnel/rig_tunnel.dart';
import 'package:football_ai_capture/src/vps_pairing.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

/// La vista nativa con la imagen de la cámara: una capa de previsualización sobre la
/// misma sesión que graba, así que enseña el encuadre real y no cuesta CPU.
const String capturePreviewViewType = 'capture-preview';

/// IOS-07: la vista previa montada, y la tarjeta que la sustituye mientras se emite.
const Key capturePreviewLiveKey = Key('capture-preview-live');
const Key capturePreviewHiddenKey = Key('capture-preview-hidden');

class CapturePage extends StatefulWidget {
  const CapturePage({
    required this.role,
    this.session,
    this.standalone = false,
    this.serverHost = '',
    this.linkOnly = false,
    this.autoRecordSeconds = 0,
    this.prefersMaster,
    this.onMasterHost,
    this.linkMode = LinkMode.multipeer,
    this.resolution = ProgramResolution.p1080,
    this.zoom = singleDefaultZoom,
    this.autoEmitir,
    this.eventKind = EventKind.football,
    this.onAir,
    super.key,
  });

  /// La organización que transmite, si la hay: su marca en el gráfico, su carpeta y, en una
  /// transmisión de la nube, cómo pedir otro servidor (ver `ServerLostCard`).
  final OrgOnAir? onAir;

  final CameraRole role;

  /// Lo que se transmite (ADR 0031): decide el gráfico y el mando del maestro.
  final EventKind eventKind;

  /// La resolución con «Una cámara» (ver `CaptureSession.resolution`).
  final ProgramResolution resolution;

  /// El zoom con «Una cámara» (ver `CaptureSession.zoom`).
  final double zoom;

  /// EMITIR sin tocar la pantalla (dart-define `AUTO_EMITIR`, ver `AutoEmitir`). null: la
  /// pantalla de siempre.
  final AutoEmitirConfig? autoEmitir;

  /// El enlace elegido en la pantalla de lado (IOS-58): con uno de Network, EMITIR es la
  /// arquitectura B.
  final LinkMode linkMode;

  /// Avisa del servidor del mando de este móvil, si lo hay: la pestaña Partido del
  /// maestro enseña su partido (IOS-87).
  final ValueChanged<MasterHost>? onMasterHost;

  /// Inyectable para los tests: sin esto habría que hablar con la cámara de verdad.
  final CaptureSession? session;

  /// Probar con un solo móvil, sin esperar reloj (ver `CaptureSession.standalone`).
  final bool standalone;

  /// Host o IP del servidor. Vacío: solo grabación.
  final String serverHost;

  /// Solo el enlace entre móviles, sin cámara (ver `CaptureSession.linkOnly`).
  final bool linkOnly;

  /// Grabación de prueba (IOS-15): si es >0, en cuanto la cámara está lista empieza a
  /// grabar guardando el vídeo, y para sola pasados estos segundos. Modo banco.
  final int autoRecordSeconds;

  /// «Este móvil dirige» (IOS-80); null = el izquierdo.
  final bool? prefersMaster;

  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> {
  /// La sesión que recibe ahora los avisos del nativo. Hay un solo receptor para toda la
  /// app, así que al cerrarse una pantalla solo lo quita si sigue siendo el suyo: volver
  /// atrás y entrar otra vez libera la vieja después de que la nueva se haya puesto, y
  /// quitarlo entonces dejaba a la nueva sin enlace ni reloj hasta reiniciar la app.
  static CaptureSession? _receiver;

  final CaptureHostApi _api = CaptureHostApi();

  /// Los anuncios del VPS en Documents/ads (IOS-49), en los dos móviles: el esclavo los
  /// tiene si se promueve. IOS-65 le pasa cada `ads_changed` del túnel.
  final AdPackDownloader _adPacks = AdPackDownloader(root: Directory('${appDocumentsPath()}/$adsDirectoryName'));

  /// El servidor del mando (IOS-62): solo en el soporte de verdad, no en el banco ni con
  /// un solo móvil ni con una sesión de test.
  late final MasterHost? _host =
      widget.session != null || widget.standalone || widget.linkOnly
          ? null
          : MasterHost(
              directory: matchDirectoryOf(widget.onAir?.org.id),
              broadcaster: widget.onAir?.org.name,
              controlSecret: _api.controlSecret,
              announceMatch: _api.setMatchId,
              peerAddress: _api.linkPeerAddress,
              operatorPin: _api.loadOperatorPin,
              overlaySink: RigOverlaySink(),
              panelHtml: () => rootBundle.loadString(panelAssetPath),
              thumbnail: RigHostApi().thumbnail,
              // El encuadre a mano de «Una cámara» (ADR 0033).
              camera: _cameraOrder,
              rigStatus: () => _rigStatus(),
              // El marcador de las versiones viejas no es de ninguna organización.
              legacyMatch: widget.onAir != null
                  ? null
                  : () async => (await SharedPreferences.getInstance()).getString(matchStateKey),
              replicaSink: (String json) async {
                _tunnel?.sendReplica(json);
                await _api.sendReplica(json);
              },
              term: () => _session.rigTerm,
              // El cronómetro en el reloj del soporte y su dominio (ADR 0023 §4).
              time: RigTimeSource(_api.rigClockSnapshot),
              // La franja (IOS-48/49); los paquetes los baja el túnel (IOS-65).
              adSink: RigAdSink(),
              adPacks: _adPacks,
              // Los vídeos del mando (IOS-103): el lector nativo y el disco que queda.
              videoSink: RigVideoSink(),
              // La repetición al aire (ADR 0034): el anillo del programa y su reproductor.
              replaySink: RigReplaySink(),
              freeDiskBytes: () => _session.status?.freeDiskBytes,
              localRecording: () => _session.saveVideo,
              // El estado del mando, al latido y al informe de la emisión (Bug A).
              reportState: _api.noteMandoState,
              eventKind: widget.eventKind,
            );

  /// El túnel al VPS (IOS-65), solo con el programa hecho en los móviles: con el pod no hay
  /// nada que mandar desde fuera. Nace en [initState], cuando ya hay sesión.
  RigTunnel? _tunnel;

  /// La subida hasta el servidor (A-04).
  late final UplinkMeter _uplink = UplinkMeter(() => RigHostApi().measureUplink(widget.resolution))
    ..addListener(_repaint);

  void _repaint() {
    if (mounted) {
      setState(() {});
    }
  }

  RigTunnel _openTunnel(MasterHost host) {
    final RigTimeSource reloj = RigTimeSource(_api.rigClockSnapshot);
    return RigTunnel(
      host: host,
      camera: widget.role,
      isSlave: () => _session.rigRole == RigRole.slave,
      linkUp: () => _session.linkState == LinkState.connected,
      term: () => _session.rigTerm,
      time: (nowMs: reloj.nowMs, refresh: reloj.refresh),
      pairing: () => VpsPairing.load(_api),
      deviceId: () async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final String id = prefs.getString(tunnelDeviceIdKey) ?? newTunnelDeviceId();
        await prefs.setString(tunnelDeviceIdKey, id);
        return id;
      },
      replica: () => _session.replicaStore?.latest,
      onReplica: _session.onReplica,
      telemetry: _tunnelTelemetry,
      detecting: () => (_session.program?.detectorRuns ?? 0) > 0,
      emitting: () => _session.recording && _session.programMode,
      adPacks: _adPacks,
    );
  }

  /// La telemetría v1 (REF-45) con lo que ya se mide en Dart. Las latencias por modelo las
  /// lleva el nativo y llegan con IOS-66.
  Map<String, Object?>? _tunnelTelemetry() {
    final CaptureStatus? st = _session.status;
    if (st == null) {
      return null;
    }
    return <String, Object?>{
      'battery_pct': (st.batteryLevel * 100).clamp(0, 100),
      'thermal': st.thermalState.name,
      'system_pressure': st.pressure.name,
      'ladder_level': st.ladderLevel,
      'capture_fps': st.actualFps,
      'dropped_frames': st.droppedFrames,
      'disk_free_gb': st.freeDiskBytes / 1e9,
      'detector_hz': const <String, Object?>{},
      'infer_ms': const <String, Object?>{},
      // El maestro es el reloj del soporte: su desfase es cero por definición.
      'clock': const <String, Object?>{'offset_ms': 0, 'uncertainty_ms': 0},
      if (_session.program case final ProgramStatus p) 'srt_send_rate_mbps': p.srtBitrateBps / 1e6,
    };
  }

  /// Lo que enseña el panel local del estado del soporte (IOS-64).
  Map<String, Object?> _rigStatus() {
    final CaptureStatus? st = _session.status;
    return <String, Object?>{
      'role': _session.rigRole?.name ?? (_session.isRigMaster ? 'master' : 'slave'),
      'term': _session.rigTerm,
      'link': _session.linkState.name,
      'peer': _session.linkPeer,
      if (st != null) ...<String, Object?>{
        'fps': st.actualFps,
        'thermal': st.thermalState.name,
        'pressure': st.pressure.name,
        'ladder': st.ladderLevel,
        'battery': st.batteryLevel,
        'dropped_frames': st.droppedFrames,
        // La 4K y el reloj del soporte: lo que esperó y los cortes por salto.
        'rec_clock_wait_frames': st.recordingClockWaitFrames,
        'rec_clock_jump_segments': st.recordingClockJumpSegments,
        'stream': st.streamState.name,
      },
      // La lente que abrió el nativo y lo que hay que avisar del soporte (ADR 0035, enmienda).
      if (_session.program case final ProgramStatus p) ...<String, Object?>{
        'lens': p.lensZoom,
        if (p.rigWarning.isNotEmpty) 'rig_warning': p.rigWarning,
      },
    };
  }

  late final CaptureSession _session =
      widget.session ??
      CaptureSession(
        role: widget.role,
        standalone: widget.standalone,
        serverHost: widget.serverHost,
        linkOnly: widget.linkOnly,
        prefersMaster: widget.prefersMaster,
        linkMode: widget.linkMode,
        resolution: widget.resolution,
        zoom: widget.zoom,
        masterHost: _host,
        replicaStore: _host == null
            ? null
            : ReplicaStore(File('${matchDirectoryOf(widget.onAir?.org.id).path}/$replicaFileName')),
      );

  /// Refresco del estado nativo. Además de traer batería, calor y frames perdidos,
  /// repinta una vez por segundo, que es lo que hace avanzar el reloj del HUD.
  Timer? _refresh;

  /// IOS-07: mientras se emite la vista previa se desmonta (GPU y batería); un toque
  /// la enseña este rato y vuelve a esconderse sola.
  Timer? _peekTimer;
  bool _peeking = false;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onChanged);
    unawaited(wearBrand(widget.onAir?.org, BrandShelf(brandDirectory())));
    // Los avisos del nativo van a la sesión que está en pantalla.
    CaptureFlutterApi.setUp(_session);
    _receiver = _session;
    // La cámara se abre sola al entrar: en la cancha nadie tiene que saber que hay un
    // paso previo. En un microtask y no aquí mismo, porque `prepare` notifica nada más
    // empezar y eso sería un `setState` en mitad del primer build.
    unawaited(Future<void>.microtask(_session.prepare));
    final MasterHost? host = _host;
    if (host != null && _session.programMode) {
      final RigTunnel tunnel = _tunnel = _openTunnel(host)..addListener(_onChanged);
      _session.beforeStop = tunnel.goOffAir;
    }
    if (host != null) {
      // Fuera del build: el padre hace setState al saberlo.
      unawaited(Future<void>.microtask(() => widget.onMasterHost?.call(host)));
    }
    _refresh = Timer.periodic(statusRefreshInterval, (_) => unawaited(_session.refreshStatus()));
    final AutoEmitirConfig? auto = widget.autoEmitir;
    if (auto != null) {
      _auto = AutoEmitir(
        session: _session,
        config: auto,
        log: widget.session == null
            ? AutoEmitirLog.inDocuments(appDocumentsPath(), widget.role).call
            : AutoEmitirLog(null).call,
      )..start();
    }
  }

  /// El modo de prueba sin toques, si se lanzó con él.
  AutoEmitir? _auto;

  @override
  void dispose() {
    // Se sale a propósito: emitiendo no se puede.
    unawaited(OnAirMemory.forget());
    _auto?.dispose();
    _peekTimer?.cancel();
    _refresh?.cancel();
    unawaited(_adPacks.dispose());
    if (identical(_receiver, _session)) {
      CaptureFlutterApi.setUp(null);
      _receiver = null;
    }
    _session.removeListener(_onChanged);
    // La sesión la libera quien la crea. Si viene de fuera —un test—, liberarla aquí
    // dejaría al dueño con una sesión muerta.
    if (widget.session == null) {
      _session.dispose();
    }
    _tunnel?.dispose();
    _uplink.dispose();
    _host?.dispose();
    super.dispose();
  }

  /// Para que la grabación automática arranque una sola vez.
  bool _autoRecordStarted = false;

  void _maybeAutoRecord() {
    if (widget.autoRecordSeconds <= 0 || _autoRecordStarted) {
      return;
    }
    if (_session.phase != SessionPhase.lista || _session.recording) {
      return;
    }
    _autoRecordStarted = true;
    unawaited(() async {
      await _session.toggleRecording(save: true);
      await Future<void>.delayed(Duration(seconds: widget.autoRecordSeconds));
      if (_session.recording) {
        await _session.toggleRecording();
      }
    }());
  }

  bool _wasOnAir = false;

  /// Mientras se emite queda apuntado, por si la app se cierra (A-06).
  Future<void> _remember() async {
    final bool onAir = _session.programMode && _session.recording;
    if (onAir == _wasOnAir) return;
    _wasOnAir = onAir;
    if (!onAir) return OnAirMemory.forget();
    final DateTime since = DateTime.now();
    String rigId = '';
    try {
      rigId = (await VpsPairing.load(_api))?.rigId ?? '';
    } on Exception {
      // Sin nativo no hay Keychain.
    }
    // Pudo parar mientras tanto.
    if (!_wasOnAir) return;
    await OnAirMemory(
      kind: widget.eventKind,
      role: _session.role,
      linkMode: _session.linkMode,
      resolution: _session.resolution,
      zoom: _session.zoom,
      directs: _session.isRigMaster,
      saveVideo: _session.saveVideo,
      rigId: rigId,
      inCloud: widget.onAir?.replaceServer != null,
      org: widget.onAir?.org,
      since: since,
    ).save();
  }

  void _onChanged() {
    unawaited(_remember());
    _tunnel?.update();
    if (_canMeasure) {
      _uplink.start();
    }
    _maybeAutoRecord();
    // Si la emisión paró, el vistazo ya no pinta nada: la vista previa vuelve sola.
    if (!_session.recording && _peeking) {
      _peekTimer?.cancel();
      _peeking = false;
    }
    _repaint();
  }

  /// El toque sobre la tarjeta: enseña la imagen un rato, con el brillo de vuelta.
  void _peek() {
    _peekTimer?.cancel();
    _session.screenDim(false);
    setState(() => _peeking = true);
    _peekTimer = Timer(previewPeekDuration, () {
      if (!mounted) {
        return;
      }
      if (_session.recording) {
        _session.screenDim(true);
      }
      setState(() => _peeking = false);
    });
  }

  /// La subida solo la mide quien emite, y si tiene por dónde.
  bool get _canMeasure => _session.isRigMaster && !_session.recording && (_tunnel?.tunnel?.isUp ?? false);

  /// La lista previa (A-04).
  List<CaptureReading> _preflight(CaptureReadout r) {
    final CaptureStatus? st = _session.status;
    return <CaptureReading>[
      if (_canMeasure)
        preflightReading(
          _uplink.check(hd: widget.resolution == ProgramResolution.p1080, canLower: _session.singleCamera),
        ),
      if (st != null) ...<CaptureReading>[
        // Negativa, iOS no la sabe.
        if (st.batteryLevel >= 0) preflightReading(batteryCheck(st.batteryLevel)),
        if (r.diskReading(st.freeDiskBytes) case (final String texto, final ZeroTone tono))
          CaptureReading('Espacio', texto, tone: tono),
      ],
      if (_tunnel?.reading case (final String texto, final ZeroTone tono))
        CaptureReading('Servidor', texto, tone: tono),
      if (channelsCheck(_tunnel?.channels ?? const <RelayChannel>[]) case final PreflightCheck canales)
        preflightReading(canales),
    ];
  }

  Widget? _measureAgain() => _canMeasure && !_uplink.measuring
      ? Semantics(
          button: true,
          child: ZeroTappable(
            onTap: _uplink.measure,
            borderRadius: BorderRadius.circular(ZeroMetrics.cardRadius),
            child: const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: ZeroChip.mutedOnCard('MEDIR')),
          ),
        )
      : null;

  @override
  Widget build(BuildContext context) {
    final CaptureReadout r = CaptureReadout(_session);
    final List<CaptureReading> trouble = <CaptureReading>[
      ...r.troubleReadings,
      if (_tunnel?.masterLost ?? false)
        const CaptureReading(
          'El otro iPhone',
          'No responde ni por el enlace ni por internet, y es el que emite: ve a revisarlo.',
          tone: ZeroTone.bad,
        ),
    ];
    // Mientras graba no se sale. El gesto de volver de iOS se dispara con un roce en el
    // borde, y el móvil está en un soporte que alguien toca para ajustarlo: salir con
    // la grabación en marcha dejaría el fichero escribiéndose sin pantalla que lo pare.
    return PopScope(
      canPop: !_session.recording,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) {
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(content: Text('Para la grabación antes de salir.')));
        }
      },
      child: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            _Header(
              title: r.cameraTitle,
              chip: r.statusChipIsGood
                  ? ZeroChip.accent(r.statusChipLabel)
                  : ZeroChip.danger(r.statusChipLabel),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(ZeroMetrics.gutter, 14, ZeroMetrics.gutter, 28),
                children: <Widget>[
                  if (_session.recording && !_peeking)
                    _HiddenPreviewCard(readout: r, onTap: _peek)
                  else
                    _Preview(readout: r),
                  const SizedBox(height: 16),
                  _RecordButton(session: _session),
                  if (_auto?.step case AutoEmitirStep.esperando || AutoEmitirStep.asentando) ...<Widget>[
                    const SizedBox(height: ZeroMetrics.cardGap),
                    const CloudText('Sale al aire sola en cuanto la cámara esté lista.'),
                  ],
                  if (widget.onAir?.replaceServer case final Future<void> Function() replace
                      when _tunnel?.serverLost ?? false) ...<Widget>[
                    const SizedBox(height: ZeroMetrics.cardGap),
                    ServerLostCard(replace: replace),
                  ],
                  // Pegado al botón: antes de pulsarlo, si está todo; después, cómo sale por cada canal.
                  if (_session.programMode && !_session.recording) ...<Widget>[
                    const SizedBox(height: ZeroMetrics.cardGap),
                    _ReadingCard(title: 'Antes de emitir', readings: _preflight(r), trailing: _measureAgain()),
                  ] else if (_tunnel?.channels case final List<RelayChannel> channels when channels.isNotEmpty) ...<Widget>[
                    const SizedBox(height: ZeroMetrics.cardGap),
                    _ReadingCard(title: 'Canales', readings: channels.map(channelReading).toList()),
                  ],
                  if (_session.programMode &&
                      !_session.recording &&
                      !_session.singleCamera &&
                      _session.isRigMaster) ...<Widget>[
                    const SizedBox(height: ZeroMetrics.cardGap),
                    CalibrationCard(linked: _session.linkState == LinkState.connected, lens: _session.zoom),
                  ],
                  const SizedBox(height: 10),
                  _SaveVideoRow(session: _session),
                  _RecordingBanner(readout: r),
                  _CalibrationUploadButton(session: _session),
                  if (_host != null) MandoQrButton(host: _host, savePin: _api.saveOperatorPin),
                  if (trouble.isNotEmpty) ...<Widget>[
                    const SizedBox(height: ZeroMetrics.cardGap),
                    _TroubleCard(readings: trouble),
                  ],
                  const SizedBox(height: ZeroMetrics.innerGap),
                  _ReadingCard(
                    title: 'Soporte',
                    readings: <CaptureReading>[
                      ...r.rigReadings,
                      if (_session.recording)
                        if (_tunnel?.reading case (final String texto, final ZeroTone tono))
                          CaptureReading('Servidor', texto, tone: tono),
                    ],
                  ),
                  const SizedBox(height: ZeroMetrics.cardGap),
                  // IOS-58: en la arquitectura B no hay emisión al pod: el programa.
                  if (_session.programMode)
                    _ReadingCard(
                      title: 'Programa',
                      readings: r.programReadings,
                      trailing: r.programIsUp
                          ? ZeroChip.accent(r.programChipLabel)
                          : r.programInTrouble
                          ? ZeroChip.danger(r.programChipLabel)
                          : ZeroChip.mutedOnCard(r.programChipLabel),
                    )
                  else
                    _ReadingCard(
                      title: 'Emisión',
                      readings: r.streamReadings,
                      trailing: r.streamIsUp
                          ? ZeroChip.accent(r.streamChipLabel)
                          : r.streamInTrouble
                          ? ZeroChip.danger(r.streamChipLabel)
                          : ZeroChip.mutedOnCard(r.streamChipLabel),
                    ),
                  if (r.cameraReadings.isNotEmpty) ...<Widget>[
                    const SizedBox(height: ZeroMetrics.cardGap),
                    _ReadingCard(title: 'Cámara', readings: r.cameraReadings),
                  ],
                  if (r.deviceReadings.isNotEmpty) ...<Widget>[
                    const SizedBox(height: ZeroMetrics.cardGap),
                    _ReadingCard(title: 'Dispositivo', readings: r.deviceReadings),
                  ],
                  const SizedBox(height: ZeroMetrics.innerGap),
                  Text(
                    'Las grabaciones quedan en Documentos: se ven en Finder al conectar el '
                    'móvil o en la app Archivos.',
                    style: ZeroType.plex(
                      size: 12,
                      weight: FontWeight.w400,
                      color: ZeroColors.inkTertiary,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La cabecera fija, igual en Captura y en Partido.
class _Header extends StatelessWidget {
  const _Header({required this.title, required this.chip});

  final String title;
  final Widget chip;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: ZeroMetrics.gutter, vertical: 12),
      decoration: const BoxDecoration(
        color: ZeroColors.chromeFill,
        border: Border(bottom: BorderSide(color: ZeroColors.chrome)),
      ),
      child: Row(
        children: <Widget>[
          const ZeroMark(diameter: 18),
          const SizedBox(width: 10),
          // `Expanded` y no `Flexible` + `Spacer`: con los dos a flex 1 el hueco libre se
          // reparte a medias y el título se corta al lado de un espacio vacío en cuanto
          // el chip dice ESPERANDO RELOJ.
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ZeroType.archivo(
                size: 15,
                weight: FontWeight.w600,
                color: ZeroColors.ink,
                letterSpacing: -0.3,
                height: 1.0,
              ),
            ),
          ),
          const SizedBox(width: 10),
          chip,
        ],
      ),
    );
  }
}

/// IOS-07: lo que queda en pantalla mientras se emite, a 1 Hz, sin capa de vídeo.
class _HiddenPreviewCard extends StatelessWidget {
  const _HiddenPreviewCard({required this.readout, required this.onTap});

  final CaptureReadout readout;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: capturePreviewHiddenKey,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
        decoration: BoxDecoration(
          color: ZeroColors.black,
          border: Border.all(color: ZeroColors.previewBorder),
          borderRadius: BorderRadius.circular(ZeroMetrics.previewRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'GRABANDO · ${readout.session.recordingLabel}',
              style: ZeroType.archivo(
                size: 15,
                weight: FontWeight.w600,
                color: ZeroColors.ink,
                letterSpacing: -0.2,
                height: 1.0,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Vista previa apagada para no calentar el móvil. '
              'Toca para verla ${previewPeekDuration.inSeconds} s.',
              style: ZeroType.plex(
                size: 12,
                weight: FontWeight.w400,
                color: ZeroColors.inkTertiary,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La vista previa con el HUD encima.
class _Preview extends StatelessWidget {
  const _Preview({required this.readout});

  final CaptureReadout readout;

  @override
  Widget build(BuildContext context) {
    final String? format = readout.formatChipLabel;
    final String? exposure = readout.exposureChipLabel;
    final String? phase = readout.phaseChipLabel;

    return ClipRRect(
      key: capturePreviewLiveKey,
      borderRadius: BorderRadius.circular(ZeroMetrics.previewRadius),
      child: Container(
        decoration: BoxDecoration(
          color: ZeroColors.black,
          border: Border.all(color: ZeroColors.previewBorder),
          borderRadius: BorderRadius.circular(ZeroMetrics.previewRadius),
        ),
        child: AspectRatio(
          // Vertical, la imagen gira y cabe más alta; apaisado, entera a 16:9. El diseño
          // la dibuja a 4:3 con una foto de archivo, pero lo que manda es la capa nativa.
          aspectRatio: MediaQuery.orientationOf(context) == Orientation.portrait ? 3 / 4 : 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              const _NativePreview(),
              // Sin este velo, un chip blanco sobre un plano de césped al sol
              // desaparece. Oscurece la imagen justo donde va texto y en ningún otro
              // sitio, para no falsear lo que se está encuadrando.
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      ZeroColors.scrimTop,
                      ZeroColors.scrimClear,
                      ZeroColors.scrimBottom,
                    ],
                    stops: <double>[0.0, 0.34, 1.0],
                  ),
                ),
              ),
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Row(
                  children: <Widget>[
                    _RecBadge(recording: readout.session.recording),
                    const Spacer(),
                    // Siempre visible, como en el diseño: en pausa marca 00:00 y deja
                    // claro que el reloj existe y está parado.
                    _HudChip(
                      text: formatClock(
                        readout.session.recording
                            ? readout.session.recordingElapsed
                            : Duration.zero,
                      ),
                      size: 11,
                      letterSpacing: 0,
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    // Nada de guiones de relleno: lo que no se sabe todavía, no se
                    // dibuja. Un `—` a tres metros se lee como un cero.
                    if (format != null) _HudChip(text: format),
                    if (exposure != null) _HudChip(text: exposure),
                    if (phase != null) _HudChip(text: phase, dot: ZeroColors.accent),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La vista nativa de la cámara.
///
/// Fuera de un iPhone —y en los tests, que corren en el escritorio— no hay vista nativa:
/// se dice, en vez de dejar un hueco negro o reventar con una plataforma no soportada.
class _NativePreview extends StatelessWidget {
  const _NativePreview();

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).platform == TargetPlatform.iOS) {
      return const UiKitView(viewType: capturePreviewViewType);
    }
    return ColoredBox(
      color: ZeroColors.black,
      child: Center(
        child: Text(
          'vista previa solo en iPhone',
          style: ZeroType.data(
            size: 11,
            weight: FontWeight.w400,
            color: ZeroColors.inkTertiary,
            letterSpacing: 1.0,
          ),
        ),
      ),
    );
  }
}

/// GRABANDO con un punto que late, o EN PAUSA.
class _RecBadge extends StatefulWidget {
  const _RecBadge({required this.recording});

  final bool recording;

  @override
  State<_RecBadge> createState() => _RecBadgeState();
}

class _RecBadgeState extends State<_RecBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.recording) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(_RecBadge old) {
    super.didUpdateWidget(old);
    if (widget.recording && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!widget.recording && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool on = widget.recording;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: on ? ZeroColors.danger : ZeroColors.hudFill,
        border: Border.all(color: on ? ZeroColors.danger : ZeroColors.hudBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // El punto late solo mientras graba. Es lo que se mira de reojo desde la
          // banda para saber si el móvil sigue vivo sin acercarse al soporte.
          FadeTransition(
            opacity: Tween<double>(begin: 1.0, end: 0.25).animate(_pulse),
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: on ? ZeroColors.white : ZeroColors.inkTertiary,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 7),
          Text(
            on ? 'GRABANDO' : 'EN PAUSA',
            style: ZeroType.data(
              size: 10,
              weight: FontWeight.w600,
              color: on ? ZeroColors.white : ZeroColors.hudInk,
              letterSpacing: 1.8,
              height: 1.0,
            ),
          ),
        ],
      ),
    );
  }
}

/// Un dato sobre la imagen.
///
/// Los tres chips llevan el mismo fondo negro al 60 % con borde blanco al 18 % y texto
/// blanco. En el de fase el teal va en un punto de 5 px delante del texto y no en el
/// fondo: un plato teñido al 20 % sobre césped iluminado no se lee.
class _HudChip extends StatelessWidget {
  const _HudChip({required this.text, this.dot, this.size = 10, this.letterSpacing = 1.0});

  final String text;
  final Color? dot;
  final double size;

  /// Los datos de abajo van espaciados; el reloj de arriba no, para que sus cifras se
  /// lean igual de juntas que en el banner de debajo del botón.
  final double letterSpacing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: ZeroColors.hudFill,
        border: Border.all(color: ZeroColors.hudBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (dot != null) ...<Widget>[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            text,
            style: ZeroType.data(
              size: size,
              weight: FontWeight.w500,
              color: ZeroColors.white,
              letterSpacing: letterSpacing,
              height: 1.0,
              tabularFigures: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.session});

  final CaptureSession session;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = ZeroType.archivo(
      size: 22,
      weight: FontWeight.w700,
      color: ZeroColors.onAccent,
      letterSpacing: -0.22,
      height: 1.0,
    );
    // `canRecord` es de la sesión, no de la pantalla: grabar antes de tener reloj
    // común es la forma más fácil de volver a casa con dos vídeos que no parean.
    final VoidCallback? onPressed = session.canRecord
        ? () => unawaited(session.toggleRecording())
        : null;

    // IOS-58: en la arquitectura B el botón es EMITIR, y en el esclavo lo pulsa el maestro.
    final String start = !session.programMode
        ? 'GRABAR'
        : session.waitsForMaster
        ? 'EMITE EL MAESTRO'
        : 'EMITIR';
    return session.recording
        ? ZeroButton.destructive(
            label: 'PARAR',
            onPressed: onPressed,
            height: ZeroMetrics.recordHeight,
            textStyle: style,
          )
        : ZeroButton.primary(
            label: start,
            onPressed: onPressed,
            height: ZeroMetrics.recordHeight,
            textStyle: style,
          );
  }
}

/// Sube la última grabación al panel para calibrar el soporte. Solo aparece cuando tiene
/// sentido: hay grabación, no se está grabando y hay servidor. Si falla, dice por qué.
class _CalibrationUploadButton extends StatelessWidget {
  const _CalibrationUploadButton({required this.session});

  final CaptureSession session;

  @override
  Widget build(BuildContext context) {
    final bool visible = session.canCalibrate ||
        session.canUploadForCalibration ||
        session.calibrationUpload == CalibrationUpload.subiendo;
    if (!visible) {
      return const SizedBox.shrink();
    }
    final String? problem = session.uploadProblem;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Un solo botón en el izquierdo: graba el clip en los dos móviles y lo sube.
          // El de subir a mano se queda para el derecho y para reintentar una subida.
          if (session.canCalibrate)
            ZeroButton.secondary(
              label: 'CALIBRAR SOPORTE',
              onPressed: () => unawaited(session.calibrateNow()),
            )
          else
            ZeroButton.secondary(
              label: session.calibrationUploadLabel,
              onPressed: session.canUploadForCalibration
                  ? () => unawaited(session.uploadForCalibration())
                  : null,
            ),
          // Cómo acabó la calibración, que es lo que el operador está esperando.
          if (session.calibrationResultLabel != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              session.calibrationResultLabel!,
              style: ZeroType.data(
                size: 12,
                weight: FontWeight.w500,
                color: session.calibrationWaiting
                    ? ZeroColors.inkSecondary
                    : (session.calibrationResult?.ok ?? false)
                        ? ZeroColors.accent
                        : ZeroColors.danger,
                height: 1.4,
              ),
            ),
          ],
          if (problem != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              problem,
              textAlign: TextAlign.center,
              style: ZeroType.data(size: 12, weight: FontWeight.w500, color: ZeroColors.danger),
            ),
          ],
        ],
      ),
    );
  }
}

/// Una sola línea debajo del botón: minutos, segmento y dónde queda el fichero.
/// Guardar el vídeo en el móvil, además de emitirlo.
///
/// Apagado por defecto: un partido son ~40 GB por móvil y llenaba el teléfono en dos. Se
/// enciende para volver con el partido en local cuando la red del campo no es de fiar.
class _SaveVideoRow extends StatelessWidget {
  const _SaveVideoRow({required this.session});

  final CaptureSession session;

  @override
  Widget build(BuildContext context) {
    // Grabando no se cambia: el nativo ya abrió (o no) el fichero de esta grabación.
    final VoidCallback? onTap =
        session.recording ? null : () => session.setSaveVideo(!session.saveVideo);
    return Semantics(
      toggled: session.saveVideo,
      label: 'Guardar vídeo en el móvil',
      onTap: onTap,
      excludeSemantics: true,
      child: ZeroTappable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ZeroMetrics.cardRadius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Guardar vídeo',
                      style: ZeroType.plex(
                        size: 14,
                        weight: FontWeight.w600,
                        color: session.recording ? ZeroColors.inkTertiary : ZeroColors.ink,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      session.saveVideo
                          ? 'se guarda en el móvil: ~20 GB por hora'
                          : 'solo se transmite, sin llenar el móvil',
                      style: ZeroType.data(
                        size: 11,
                        weight: FontWeight.w400,
                        color: ZeroColors.inkTertiary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              _SaveSwitch(value: session.saveVideo, enabled: !session.recording),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaveSwitch extends StatelessWidget {
  const _SaveSwitch({required this.value, required this.enabled});

  final bool value;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Container(
        width: 52,
        height: 32,
        decoration: BoxDecoration(
          color: value ? ZeroColors.accent : ZeroColors.switchTrack,
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.all(3),
            width: 26,
            height: 26,
            decoration: const BoxDecoration(color: ZeroColors.white, shape: BoxShape.circle),
          ),
        ),
      ),
    );
  }
}

class _RecordingBanner extends StatelessWidget {
  const _RecordingBanner({required this.readout});

  final CaptureReadout readout;

  @override
  Widget build(BuildContext context) {
    final bool on = readout.session.recording;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: on ? ZeroColors.dangerFill : ZeroColors.surface,
        border: Border.all(color: on ? ZeroColors.dangerBorder : ZeroColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        readout.recordingBannerLabel,
        textAlign: TextAlign.center,
        style: ZeroType.data(
          size: 12,
          weight: FontWeight.w500,
          color: on ? ZeroColors.alarm : ZeroColors.inkTertiary,
          height: 1.4,
          tabularFigures: true,
        ),
      ),
    );
  }
}

/// Una tarjeta de datos con su nombre y, si hace falta, un chip de estado.
class _ReadingCard extends StatelessWidget {
  const _ReadingCard({required this.title, required this.readings, this.trailing});

  final String title;
  final List<CaptureReading> readings;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ZeroCard(
      padding: ZeroMetrics.dataCardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ZeroSectionHeader(title, trailing: trailing, bottomGap: 8),
          for (final CaptureReading r in readings) ZeroDataRow(r.label, r.value, tone: r.tone),
        ],
      ),
    );
  }
}

/// Lo que impide grabar, o lo que se interrumpió. Va arriba y con el fondo rojo porque
/// es lo primero que hay que leer, y casi siempre no está.
class _TroubleCard extends StatelessWidget {
  const _TroubleCard({required this.readings});

  final List<CaptureReading> readings;

  @override
  Widget build(BuildContext context) {
    return ZeroCard(
      padding: ZeroMetrics.dataCardPadding,
      background: ZeroColors.dangerCard,
      border: ZeroColors.dangerCardBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const ZeroSectionHeader('Atención', bottomGap: 8),
          for (final CaptureReading r in readings) ZeroDataRow(r.label, r.value, tone: r.tone),
        ],
      ),
    );
  }
}

/// El encuadre a mano por Pigeon (ADR 0033 y 0035): la orden al nativo y lo que
/// contesta, en los tipos del maestro.
Future<CameraReply?> _cameraOrder(String kind, List<double> values, bool cut) async {
  final CameraFraming? f = await RigHostApi().cameraOrder(CameraOrder(kind: kind, values: values, cut: cut));
  if (f == null) {
    return null;
  }
  final CameraState estado = CameraState(
    centerU: f.centerU,
    centerV: f.centerV,
    zoom: f.zoom,
    outline: f.outline,
    moving: f.moving,
    soft: f.soft,
    panorama: f.panorama,
    auto: f.auto,
    calibration: f.calibration,
  );
  return CameraReply(estado, f.error);
}
