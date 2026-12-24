/// Lo que la pantalla de captura enseña, agrupado en tarjetas y con el color que le toca.
///
/// Vive fuera de [CaptureSession] a propósito. La sesión ya da las etiquetas en
/// español (`linkLabel`, `streamLabel`, `exposureLabel`…); lo que se decide aquí es
/// solo cómo se enseñan: en qué tarjeta va cada dato, qué confirma algo que tenía que
/// estar bien y qué es una alarma. No hay ni una decisión que pueda cambiar lo que graba
/// el móvil.
///
/// Dos reglas que se siguen sin excepción:
///
/// - **No se rellena con guiones.** Si un dato no existe todavía, la fila no se dibuja
///   o dice por qué no existe. Un `—` en la pantalla se lee como «cero» a tres metros.
/// - **El acento solo confirma.** Va en lo que tenía que estar bien y lo está
///   (estabilización desactivada, exposición bloqueada, 0 frames perdidos). Un dato
///   normal va en blanco, y una alarma, en rojo.
library;

import 'package:football_ai_capture/src/capture_session.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/generated/rig_api.g.dart';
import 'package:football_ai_capture/src/preflight.dart';
import 'package:football_ai_capture/src/stream_url.dart';
import 'package:football_ai_capture/src/tunnel/relay_channel.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

/// Bits por segundo a los que el nativo escribe el fichero local.
///
/// Es una copia de `AVVideoAverageBitRateKey` en `ios/Runner/CaptureEngine.swift`, no
/// una decisión de esta pantalla. No coincide con `CaptureSettings.bitrateBps` (la de
/// la emisión) porque el fichero local no pasa por Starlink y se graba con más calidad.
/// Si el nativo cambia, esto tiene que cambiar con él: de aquí sale el aviso de disco.
const int localRecordingBitsPerSecond = 45000000;

/// Minutos de grabación que tiene que aguantar el disco: 90 de partido, 15 de
/// descanso —se sigue grabando: parar y volver a arrancar es sortear otra vez la fase—
/// y 10 de margen para la prórroga y el calentamiento.
const int matchRecordingMinutes = 115;

/// Bytes que ocupa un partido entero grabado en local.
const int matchRecordingBytes = localRecordingBitsPerSecond ~/ 8 * 60 * matchRecordingMinutes;

/// Una fila de la pantalla de captura: qué pone, qué vale y de qué color va el valor.
class CaptureReading {
  const CaptureReading(this.label, this.value, {this.tone = ZeroTone.neutral});

  final String label;
  final String value;
  final ZeroTone tone;
}

/// La fila de un canal del servidor (C-06).
CaptureReading channelReading(RelayChannel channel) => CaptureReading(
  channel.title,
  channel.text,
  tone: switch (channel.health) {
    RelayHealth.live => ZeroTone.ok,
    RelayHealth.failing => ZeroTone.bad,
    RelayHealth.waiting || RelayHealth.connecting => ZeroTone.neutral,
  },
);

/// Una fila de la lista previa (A-04).
CaptureReading preflightReading(PreflightCheck check) => CaptureReading(
  check.label,
  check.text,
  tone: switch (check.state) {
    CheckState.ok => ZeroTone.ok,
    CheckState.note => ZeroTone.neutral,
    CheckState.bad => ZeroTone.bad,
  },
);

/// `04:12`. Sin horas: un partido no llega, y `00:04:12` ocupa el doble a la misma
/// distancia de lectura. Nunca negativo: un reloj que se corrige hacia atrás no puede
/// pintar `00:-4` en el HUD.
String formatClock(Duration d) {
  final Duration safe = d.isNegative ? Duration.zero : d;
  final int minutes = safe.inMinutes;
  final int seconds = safe.inSeconds.remainder(60);
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

/// Todo lo que la pantalla de captura enseña en un instante.
///
/// Se construye en cada `build`: es barato y así nunca enseña un dato viejo.
class CaptureReadout {
  const CaptureReadout(this.session);

  final CaptureSession session;

  CaptureStatus? get _status => session.status;

  String get sideWord => session.role == CameraRole.left ? 'izquierda' : 'derecha';

  /// El título de la cabecera. En modo de un solo móvil lo dice ahí mismo: es lo que
  /// hace que lo grabado no sirva para el soporte, y no puede quedarse en la fila 4.
  String get cameraTitle =>
      session.standalone ? 'Cámara $sideWord · SIN RELOJ' : 'Cámara $sideWord';

  // ------------------------------------------------------------------------- //
  // Cabecera y HUD
  // ------------------------------------------------------------------------- //

  /// El chip de la cabecera. Solo `LISTA` y `GRABANDO` van en acento; lo demás es una
  /// espera o un fallo, y ninguna de las dos cosas merece el color de «esto está bien».
  /// El esclavo LISTO que perdió el enlace dice `SIN ENLACE`: con la hora retenida podría
  /// grabar, pero el maestro no lo ve.
  String get statusChipLabel => switch (session.phase) {
    SessionPhase.preparando => 'ABRIENDO CÁMARA',
    SessionPhase.esperandoReloj => 'ESPERANDO RELOJ',
    SessionPhase.ajustandoFase => 'AJUSTANDO FASE',
    SessionPhase.lista => session.clockHeldWithoutLink ? 'SIN ENLACE' : 'LISTA',
    SessionPhase.grabando => session.programMode ? 'EMITIENDO' : 'GRABANDO',
    SessionPhase.fallo => 'FALLO',
  };

  bool get statusChipIsGood =>
      (session.phase == SessionPhase.lista && !session.clockHeldWithoutLink) ||
      session.phase == SessionPhase.grabando;

  /// `3840×2160 · 30p`. `null` mientras no haya `status`: el chip no se dibuja.
  String? get formatChipLabel {
    final CaptureStatus? applied = _status;
    if (applied == null) {
      return null;
    }
    return '${applied.width}×${applied.height} · ${applied.actualFps.round()}p';
  }

  /// `1/100 · ISO 320`: lo que el nativo dice que quedó aplicado, no lo pedido.
  String? get exposureChipLabel {
    final CaptureStatus? applied = _status;
    if (applied == null || !applied.exposureLocked || applied.exposureSeconds <= 0) {
      return null;
    }
    return '1/${(1 / applied.exposureSeconds).round()} · ISO ${applied.iso}';
  }

  /// `FASE 3.2 ms`. `null` mientras no se haya medido.
  String? get phaseChipLabel {
    final int? measured = session.exposurePhaseNs;
    if (measured == null) {
      return null;
    }
    return 'FASE ${(measured / 1e6).toStringAsFixed(1)} ms';
  }

  // ------------------------------------------------------------------------- //
  // Banner de grabación
  // ------------------------------------------------------------------------- //

  /// Grabando: minutos, archivo y segmento, tal como los da la sesión. Parado: el
  /// último archivo, que es lo que se busca en Finder al acabar.
  String get recordingBannerLabel {
    if (session.recording) {
      return session.recordingLabel;
    }
    final String? last = session.recordingFileName;
    if (last != null) {
      return 'no está grabando · último: $last';
    }
    return session.canRecord ? 'no está grabando' : 'cámara no lista';
  }

  // ------------------------------------------------------------------------- //
  // Tarjeta SOPORTE
  // ------------------------------------------------------------------------- //

  ZeroTone get _linkTone {
    switch (session.linkState) {
      case LinkState.connected:
        return ZeroTone.ok;
      case LinkState.searching:
        // El maestro puede grabar solo: que espere al derecho no es una alarma. El
        // derecho sin maestro no tiene hora, y eso sí lo es.
        return session.isClockMaster ? ZeroTone.neutral : ZeroTone.bad;
      case LinkState.off:
        // Con motivo, el enlace se rechazó: no va a arrancar solo (IOS-97).
        return session.linkPeer.isEmpty ? ZeroTone.neutral : ZeroTone.bad;
      case LinkState.conflict:
        return ZeroTone.bad;
    }
  }

  ZeroTone get _clockTone {
    if (session.standalone) {
      return ZeroTone.neutral;
    }
    return session.clockLabel == 'sin reloj' || session.clockHeldWithoutLink ? ZeroTone.bad : ZeroTone.ok;
  }

  List<CaptureReading> get rigReadings => <CaptureReading>[
    CaptureReading('Enlace', session.linkLabel, tone: _linkTone),
    CaptureReading('Reloj', session.clockLabel, tone: _clockTone),
    CaptureReading(
      'Fase de exposición',
      session.phaseLabel,
      tone: session.exposurePhaseNs == null ? ZeroTone.neutral : ZeroTone.ok,
    ),
    CaptureReading(
      'Modo',
      session.modeLabel,
      tone: session.standalone ? ZeroTone.bad : ZeroTone.neutral,
    ),
  ];

  // ------------------------------------------------------------------------- //
  // Tarjeta EMISIÓN
  // ------------------------------------------------------------------------- //

  StreamState get _streamState => _status?.streamState ?? StreamState.off;

  /// El chip de la tarjeta: la palabra, sin el detalle, que va en su fila.
  String get streamChipLabel => switch (_streamState) {
    StreamState.off => 'APAGADA',
    StreamState.connecting => 'CONECTANDO',
    StreamState.streaming => 'EMITIENDO',
    StreamState.reconnecting => 'RECONECTANDO',
    StreamState.failed => 'FALLO',
  };

  bool get streamIsUp => _streamState == StreamState.streaming;

  bool get streamInTrouble => session.streamInTrouble;

  /// `srt · mediamtx.local/rig/izquierda`: protocolo, servidor y canal, sin la clave.
  /// Es la forma de leerlo, no la URL que se entrega al nativo (`streamUrl`).
  String get streamDestinationLabel {
    final String server = session.serverHost.trim();
    if (server.isEmpty) {
      return 'sin servidor · solo graba en el móvil';
    }
    final Uri? uri = Uri.tryParse(server.contains('://') ? server : 'srt://$server');
    if (uri == null || uri.host.isEmpty || session.streamUrl.isEmpty) {
      return 'no se entiende «$server» · solo graba';
    }
    final String port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme} · ${uri.host}$port/${streamPath(session.role)}';
  }

  /// Fracción del bitrate de emisión por calor. Copia de `bitrateFraction` en
  /// `ios/Runner/CaptureEngine.swift`: el nativo la aplica, aquí solo se enseña.
  double get _heatFraction => switch (_status?.thermalState ?? ThermalState.nominal) {
    ThermalState.nominal || ThermalState.fair => 1.0,
    ThermalState.serious => 2.0 / 3.0,
    ThermalState.critical => 0.4,
  };

  String get bitrateLabel {
    final int ceiling = (defaultSettings(session.role).bitrateBps * _heatFraction).round();
    final int actual = _status?.streamBitrateBps ?? 0;
    // Emitiendo, lo que dice el nativo; si no, el techo con el que arrancaría.
    if (actual > 0 && actual < ceiling) {
      return '${CaptureSession.formatMbps(actual)} Mbit/s · ajustado a la red';
    }
    final String value = CaptureSession.formatMbps(actual > 0 ? actual : ceiling);
    return _heatFraction < 1 ? '$value Mbit/s · bajada por calor' : '$value Mbit/s · máximo';
  }

  ZeroTone get _localNetworkTone => switch (session.localNetworkAllowed) {
    null => ZeroTone.neutral,
    true => ZeroTone.ok,
    false => ZeroTone.bad,
  };

  List<CaptureReading> get streamReadings {
    final CaptureStatus? applied = _status;
    final bool live = _streamState != StreamState.off;
    return <CaptureReading>[
      CaptureReading(
        'Destino',
        streamDestinationLabel,
        tone: session.serverHost.trim().isNotEmpty && session.streamUrl.isEmpty
            ? ZeroTone.bad
            : ZeroTone.neutral,
      ),
      // El detalle de un corte (qué dijo el servidor) solo cuando lo hay: en reposo,
      // el chip ya lo dice todo.
      if (streamInTrouble) CaptureReading('Estado', session.streamLabel, tone: ZeroTone.bad),
      CaptureReading(
        'Bitrate',
        bitrateLabel,
        tone: streamIsUp && _heatFraction == 1 ? ZeroTone.ok : ZeroTone.neutral,
      ),
      if (applied != null && live)
        CaptureReading(
          'Frames perdidos',
          '${applied.streamDroppedFrames}',
          tone: applied.streamDroppedFrames == 0 ? ZeroTone.ok : ZeroTone.bad,
        ),
      CaptureReading('Red local', session.localNetworkLabel, tone: _localNetworkTone),
    ];
  }

  // ------------------------------------------------------------------------- //
  // Tarjeta PROGRAMA (IOS-58): la arquitectura B, en lugar de la emisión al pod
  // ------------------------------------------------------------------------- //

  ProgramStatus? get _program => session.program;

  /// El enlace, en palabras de la cancha.
  static String linkModeLabel(LinkMode mode) => switch (mode) {
    LinkMode.multipeer => 'Multipeer',
    LinkMode.ethernet => 'Ethernet',
    LinkMode.wifi => 'Wi-Fi',
    LinkMode.aware => 'Wi-Fi Aware',
    LinkMode.single => 'Una cámara',
  };

  /// `1,5 Mbit/s` con un decimal; `6 Mbit/s` sin él.
  static String _mbps(double mbps) =>
      mbps.toStringAsFixed(mbps >= 10 || mbps == mbps.roundToDouble() ? 0 : 1);

  /// Lo que dice el chip de la tarjeta: lo que pasa con el programa.
  String get programChipLabel {
    final ProgramStatus? p = _program;
    if (!session.recording || p == null || !p.running) {
      return session.recording ? 'ARRANCANDO' : 'APAGADO';
    }
    if (!p.master) {
      return 'PARTE';
    }
    return switch (p.srtState) {
      'publishing' => 'EN EL VPS',
      'connecting' => 'CONECTANDO',
      'waiting' => 'RECONECTANDO',
      'failed' => 'FALLO',
      'none' => 'SIN DESTINO',
      _ => 'COMPONIENDO',
    };
  }

  bool get programIsUp => _program?.srtState == 'publishing';

  bool get programInTrouble =>
      session.recording &&
      (_program?.problem.isNotEmpty == true ||
          const <String>{'failed', 'none', 'waiting'}.contains(_program?.srtState));

  /// `publicando a 192.0.2.1:8890 · latencia 1,5 s`, o qué le falta para salir al VPS. El
  /// detalle, publicando o conectando, es la latencia SRT en uso (sube sola cuando la red lo
  /// pide, 2026-10-15); reconectando o fallado, el porqué.
  String get _srtLabel {
    final ProgramStatus p = _program!;
    final String destino = p.srtTarget;
    final String detalle = p.srtDetail.isEmpty ? '' : ' · ${p.srtDetail}';
    final String reconexiones = p.srtReconnects > 0 ? ' · ${p.srtReconnects} reconexiones' : '';
    return switch (p.srtState) {
      'publishing' => 'publicando a $destino$detalle$reconexiones',
      'connecting' => 'conectando a $destino$detalle…',
      'waiting' => 'RECONECTANDO a $destino$detalle',
      'failed' => 'FALLO$detalle',
      // Sin VPS (la cancha sin internet) el programa sigue y se graba en el maestro.
      'none' => 'SIN DESTINO · se graba en este móvil; el QR Soporte lo sube al VPS',
      _ => 'arrancando',
    };
  }

  /// La geometría en palabras: la calibración de la lente (`rig.json`, `rig-1x.json`…), la lente
  /// real de «Una cámara», una lente sin calibrar con dos cámaras o el soporte nominal.
  static String geometryLabel(String rigSource) => switch (rigSource) {
        'nominal' => 'NOMINAL · sin Documents/rig.json',
        'lente real' => 'lente real · su campo, sin cosido',
        final String f when f.startsWith('rig') && f.endsWith('.json') => 'calibrada · $f',
        final String otra => otra,
      };

  static ZeroTone _geometryTone(String rigSource) =>
      rigSource == 'lente real' || (rigSource.startsWith('rig') && rigSource.endsWith('.json'))
          ? ZeroTone.ok
          : ZeroTone.bad;

  List<CaptureReading> get programReadings {
    final ProgramStatus? p = session.recording ? _program : null;
    final int ladder = _status?.ladderLevel ?? 0;
    return <CaptureReading>[
      // IOS-99: con una cámara, la resolución elegida (el soporte va siempre a 1080p).
      if (session.singleCamera)
        CaptureReading('Resolución', CaptureSession.resolutionLabel(session.resolution)),
      // La lente física (ADR 0035): la que abrió el nativo, en cuanto hay pasada; antes, la pedida.
      if (session.programMode) CaptureReading('Lente', CaptureSession.zoomLabel(p?.lensZoom ?? session.zoom)),
      if (p == null)
        CaptureReading(
          'Programa',
          session.isRigMaster
              ? 'apagado · EMITIR compone y sube el programa'
              : 'apagado · lo pone en marcha el maestro',
        )
      else if (p.master) ...<CaptureReading>[
        CaptureReading(
          'Programa',
          '${p.programFps.round()} fps · ${CaptureSession.formatMbps(p.srtBitrateBps)} Mbit/s · '
              'RTT ${p.srtRttMs.round()} ms',
          tone: p.programFps >= programFpsFloor ? ZeroTone.ok : ZeroTone.bad,
        ),
        CaptureReading('SRT', _srtLabel, tone: programIsUp ? ZeroTone.ok : ZeroTone.bad),
        // «Una cámara»: no hay parte que esperar, y no es una alarma.
        if (session.singleCamera)
          const CaptureReading('Parte', 'sin pareja: el programa sale de esta cámara')
        else
          CaptureReading(
            'Parte',
            '${_mbps(p.partMbps)} Mbit/s · ${p.partFallbacks} retrocesos · ${p.partsLost} perdidas',
            tone: session.linkState == LinkState.connected ? ZeroTone.neutral : ZeroTone.bad,
          ),
      ] else
        CaptureReading(
          'Parte',
          '${_mbps(p.partMbps)} Mbit/s al maestro · ${p.partFallbacks} retrocesos',
          tone: p.partMbps > 0 ? ZeroTone.ok : ZeroTone.bad,
        ),
      if (p != null)
        CaptureReading(
          'Detector',
          p.detectorNote.isNotEmpty ? p.detectorNote : '${p.detectorRuns} pasadas',
          tone: p.detectorNote.isEmpty ? ZeroTone.neutral : ZeroTone.bad,
        ),
      if (p != null && p.rigSource.isNotEmpty)
        CaptureReading('Geometría', geometryLabel(p.rigSource), tone: _geometryTone(p.rigSource)),
      // Con dos cámaras (ADR 0035, enmienda): sin calibrar con esta lente, sin solape o lentes distintas.
      if (p != null && p.rigWarning.isNotEmpty) CaptureReading('Aviso del soporte', p.rigWarning, tone: ZeroTone.bad),
      if (p != null && p.problem.isNotEmpty) CaptureReading('Problema', p.problem, tone: ZeroTone.bad),
      CaptureReading(
        'Enlace',
        '${linkModeLabel(session.linkMode)} · ${session.linkLabel}',
        tone: _linkTone,
      ),
      CaptureReading('Escalera', _ladderLabel(ladder), tone: ladder >= 2 ? ZeroTone.bad : ZeroTone.ok),
    ];
  }

  // ------------------------------------------------------------------------- //
  // Tarjeta CÁMARA
  // ------------------------------------------------------------------------- //

  List<CaptureReading> get cameraReadings {
    final CaptureStatus? applied = _status;
    if (applied == null) {
      return const <CaptureReading>[];
    }
    return <CaptureReading>[
      // `running` solo es verdad un rato después de configurar. Mientras no lo sea, es
      // lo primero de la tarjeta; cuando lo es, sobra.
      if (!applied.running)
        const CaptureReading('Cámara en marcha', 'todavía no', tone: ZeroTone.bad),
      CaptureReading('Resolución', '${applied.width}×${applied.height}'),
      CaptureReading('Cadencia real', applied.actualFps.toStringAsFixed(2)),
      CaptureReading(
        'Estabilización',
        applied.stabilizationDisabled ? 'desactivada' : 'ACTIVA',
        tone: applied.stabilizationDisabled ? ZeroTone.ok : ZeroTone.bad,
      ),
      CaptureReading(
        'Exposición',
        session.exposureLabel,
        tone: applied.exposureLocked ? ZeroTone.ok : ZeroTone.bad,
      ),
      CaptureReading(
        'Balance de blancos',
        session.whiteBalanceLabel,
        tone: applied.whiteBalanceLocked ? ZeroTone.ok : ZeroTone.bad,
      ),
      // Con «Una cámara» el foco automático es lo pedido, como en la app Cámara; con el
      // soporte, uno sin bloquear mueve la focal que da por buena la calibración.
      if (session.singleCamera)
        const CaptureReading('Foco', 'automático, como la cámara del iPhone', tone: ZeroTone.ok)
      else
        CaptureReading(
          'Foco',
          applied.focusLocked ? 'bloqueado' : 'AUTOMÁTICO',
          tone: applied.focusLocked ? ZeroTone.ok : ZeroTone.bad,
        ),
      // Tener intrínsecas es lo normal, no una confirmación: va neutro, como en el
      // diseño. Solo su ausencia merece color.
      CaptureReading(
        'Intrínsecas',
        applied.intrinsicsAvailable ? 'por frame' : 'NO DISPONIBLES',
        tone: applied.intrinsicsAvailable ? ZeroTone.neutral : ZeroTone.bad,
      ),
      CaptureReading(
        'Código de tiempo',
        session.timecodeLabel,
        tone: applied.timecodeFailures == 0 ? ZeroTone.ok : ZeroTone.bad,
      ),
    ];
  }

  // ------------------------------------------------------------------------- //
  // Tarjeta DISPOSITIVO
  // ------------------------------------------------------------------------- //

  String _thermalLabel(ThermalState state) => switch (state) {
    ThermalState.nominal => 'nominal',
    ThermalState.fair => 'templado',
    ThermalState.serious => 'serious · busca sombra',
    ThermalState.critical => 'critical · el móvil va a cortar',
  };

  /// La presión de la sesión de captura (IOS-06): avisa antes que la térmica.
  String _pressureLabel(SystemPressure pressure) => switch (pressure) {
    SystemPressure.nominal => 'nominal',
    SystemPressure.fair => 'templada',
    SystemPressure.serious => 'serious · suelta carga',
    SystemPressure.critical => 'critical · al borde del corte',
    SystemPressure.shutdown => 'shutdown · iOS corta la cámara',
  };

  /// El nivel de la escalera de degradación, legible (IOS-06).
  String _ladderLabel(int level) => switch (level) {
    0 => 'L0 · todo encendido',
    1 => 'L1 · balón global fuera, jugadores a 5 Hz',
    2 => 'L2 · IA apagada',
    3 => 'L3 · programa a 720p',
    _ => 'L4 · soltando la emisión',
  };

  List<CaptureReading> get deviceReadings {
    final CaptureStatus? applied = _status;
    if (applied == null) {
      return const <CaptureReading>[];
    }
    final bool hot = applied.thermalState.index >= ThermalState.serious.index;
    final (String diskText, ZeroTone diskTone) = diskReading(applied.freeDiskBytes);
    return <CaptureReading>[
      CaptureReading(
        'Temperatura',
        _thermalLabel(applied.thermalState),
        tone: hot ? ZeroTone.bad : ZeroTone.ok,
      ),
      CaptureReading(
        'Presión',
        _pressureLabel(applied.pressure),
        tone: applied.pressure.index >= SystemPressure.serious.index
            ? ZeroTone.bad
            : ZeroTone.ok,
      ),
      CaptureReading(
        'Escalera',
        _ladderLabel(applied.ladderLevel),
        tone: applied.ladderLevel >= 2 ? ZeroTone.bad : ZeroTone.ok,
      ),
      CaptureReading(
        'Batería',
        '${(applied.batteryLevel * 100).round()} %',
        tone: applied.batteryLevel < 0.2 ? ZeroTone.bad : ZeroTone.neutral,
      ),
      CaptureReading('Disco libre', diskText, tone: diskTone),
      CaptureReading(
        'Frames perdidos',
        '${applied.droppedFrames}',
        tone: applied.droppedFrames == 0 ? ZeroTone.ok : ZeroTone.bad,
      ),
    ];
  }

  // ------------------------------------------------------------------------- //
  // Tarjeta de atención
  // ------------------------------------------------------------------------- //

  /// Lo que hay que leer antes que nada: lo que impide grabar y lo que acaba de cortar
  /// la sesión. Vacío casi siempre, que es como tiene que ser.
  List<CaptureReading> get troubleReadings => <CaptureReading>[
    if (session.problem != null) CaptureReading('Problema', session.problem!, tone: ZeroTone.bad),
    if (session.interruption != null)
      CaptureReading('Interrupción', session.interruption!, tone: ZeroTone.bad),
    if (lowDiskWarning != null) CaptureReading('Espacio', lowDiskWarning!, tone: ZeroTone.bad),
  ];

  /// El aviso de poco disco en palabras de cualquiera (2026-10-24: el disco lleno se llevó
  /// la emisión y nadie en la cancha sabía por qué). Nil con sitio de sobra.
  String? get lowDiskWarning {
    final int? free = _status?.freeDiskBytes;
    if (free == null || free >= programCopyTargetFreeBytes) {
      return null;
    }
    final String gb = (free / 1e9).toStringAsFixed(1);
    if (free < programCopyFloorBytes) {
      return 'Al teléfono solo le quedan $gb GB: Zero ya no guarda la copia del partido en el '
          'teléfono, pero la emisión sigue. Libera espacio cuando puedas.';
    }
    return 'Al teléfono le quedan $gb GB. Zero borra solo las copias viejas del partido para '
        'hacer sitio; si no basta, deja de guardar la copia y la emisión sigue.';
  }

  /// La fila «Disco libre»: con la 4K encendida, si llega al final del partido (va a
  /// 45 Mbit/s, ~39 GB con descanso); sin ella, para cuánta copia del programa queda.
  (String, ZeroTone) diskReading(int freeBytes) {
    final String free = '${(freeBytes / 1e9).toStringAsFixed(1)} GB';
    if (freeBytes < programCopyFloorBytes) {
      return ('$free · copia local parada, la emisión sigue', ZeroTone.bad);
    }
    if (session.saveVideo) {
      final bool tight = freeBytes < matchRecordingBytes;
      return (tight ? '$free · la 4K no llega al final del partido' : free, tight ? ZeroTone.bad : ZeroTone.neutral);
    }
    final double hours = (freeBytes - programCopyFloorBytes) / programCopyBytesPerHour;
    final String forCopy = '$free · copia del partido para ~${hours.floor()} h';
    return (forCopy, freeBytes < programCopyTargetFreeBytes ? ZeroTone.bad : ZeroTone.neutral);
  }
}
