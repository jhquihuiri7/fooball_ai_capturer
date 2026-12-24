/// El túnel del soporte (IOS-65): abre [VpsTunnel] con el papel que tenga este móvil y lo
/// ata al partido.
///
/// - **El maestro** manda su partido, atiende las órdenes del panel remoto con los mismos
///   manejadores que la LAN, pide al relé que emita y baja los anuncios nuevos.
/// - **El esclavo** abre el suyo en cuanto conoce el partido por la réplica. Guarda la
///   pizarra que le reenvía el VPS y sabe por él si el maestro sigue vivo.
///
/// **No promueve a nadie** (IOS-83/85, pendiente): si el maestro cae, [masterLost] avisa al
/// operador, con las mismas tres condiciones con las que algún día se promoverá solo.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:football_ai_capture/src/ads/ad_pack_downloader.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart' show CameraRole;
import 'package:football_ai_capture/src/server/idempotency.dart';
import 'package:football_ai_capture/src/server/master_host.dart';
import 'package:football_ai_capture/src/server/match_engine.dart';
import 'package:football_ai_capture/src/server/replica.dart';

import 'package:football_ai_capture/src/tunnel/relay_channel.dart';
import 'package:football_ai_capture/src/tunnel/tunnel_v1.dart';
import 'package:football_ai_capture/src/tunnel/vps_tunnel.dart';
import 'package:football_ai_capture/src/vps_pairing.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart' show ZeroTone;

/// La versión que va en el `hello`. La app no lee la suya en Dart: solo identifica al cliente.
const String _appVersion = 'zero';

/// Lo que decide con quién se abre: si cambia algo de esto, se abre otro.
typedef _Target = ({TunnelSender role, String matchId, int term});

class RigTunnel extends ChangeNotifier {
  RigTunnel({
    required this.host,
    required this.camera,
    required this.isSlave,
    required this.linkUp,
    required this.term,
    required this.time,
    required this.pairing,
    required this.deviceId,
    this.replica,
    this.onReplica,
    this.telemetry,
    this.detecting,
    this.emitting,
    this.adPacks,
    this.connect,
    this.retryUnit = const Duration(seconds: 1),
    this.lostAfter = serverLostAfter,
  }) {
    host.addListener(update);
    _tick = Timer.periodic(tunnelTelemetryInterval, (_) => _onTick());
  }

  final MasterHost host;
  final CameraRole camera;

  /// El enlace dijo que este móvil es el esclavo.
  final bool Function() isSlave;
  final bool Function() linkUp;

  /// El term negociado; 0 si aún no se negoció.
  final int Function() term;

  /// El reloj del soporte. `refresh` lo pone al día antes de abrir.
  final ({int Function() nowMs, Future<void> Function() refresh}) time;
  final Future<VpsPairing?> Function() pairing;
  final Future<String> Function() deviceId;

  /// La pizarra que guarda el esclavo, y por dónde entra la que manda el VPS.
  final StateReplica? Function()? replica;
  final void Function(String json)? onReplica;

  /// La telemetría v1 de este móvil, sin `side` ni `role`; null si aún no hay medidas.
  final Map<String, Object?>? Function()? telemetry;

  /// Si la IA está detectando.
  final bool Function()? detecting;

  /// Si este móvil está EMITIENDO el programa. Al empezar lo pone al aire en las plataformas y
  /// al parar lo quita (NUBE-21): quien pulsa EMITIR no tiene que ir además a «Salida al aire».
  final bool Function()? emitting;
  final AdPackDownloader? adPacks;
  final TunnelConnect? connect;
  final Duration retryUnit;
  final Duration lostAfter;

  /// Para el esclavo, que no tiene motor del partido.
  final String _slaveBoot = <String>[
    for (int i = 0; i < 12; i++) Random.secure().nextInt(16).toRadixString(16),
  ].join();

  final Stopwatch _clock = Stopwatch()..start();
  late final Timer _tick;
  _Target? _target;
  VpsTunnel? _tunnel;
  VpsPairing? _pairing;
  StreamSubscription<void>? _changes;
  bool _disposed = false;

  /// Sin QR Soporte guardado no hay a quién llamar.
  bool _unpaired = false;

  int? _downSinceMs;
  int? _linkDownSinceMs;
  int? _masterLostSinceMs;
  bool _toldLost = false;

  bool _wasEmitting = false;

  /// Lo que el relé aún no ha aplicado: `start`, `stop` o nada. Se repite hasta que conteste: con la
  /// tarjeta de espera (NUBE-18), un `stop` perdido la dejaría al aire.
  String? _relayOrder;
  bool _askingRelay = false;

  /// [goOffAir] ya pidió el `stop` de este PARAR.
  bool _offAirFirst = false;
  int _sinceRefresh = 0;

  VpsTunnel? get tunnel => _tunnel;

  /// Los canales del servidor y cómo va cada uno. Vacía sin túnel, o con un servidor sin relé.
  List<RelayChannel> get channels => _channels;
  List<RelayChannel> _channels = const <RelayChannel>[];

  /// El maestro no contesta ni por el enlace ni por el VPS (ADR 0023 §8). Sin túnel nunca
  /// lo dice: puede que el aislado sea este.
  bool get masterLost {
    final int ahora = _clock.elapsedMilliseconds;
    final int? enlace = _linkDownSinceMs;
    final int? hub = _masterLostSinceMs;
    return (_tunnel?.isUp ?? false) &&
        _target?.role == TunnelSender.slave &&
        enlace != null &&
        ahora - enlace >= masterLostLinkDown.inMilliseconds &&
        hub != null &&
        ahora - hub >= masterLostHubSays.inMilliseconds;
  }

  /// Quien dirige lleva un rato sin túnel. Puede ser el servidor, o el internet de este iPhone.
  bool get serverLost =>
      _target?.role == TunnelSender.master &&
      _downSinceMs != null &&
      _clock.elapsedMilliseconds - _downSinceMs! >= lostAfter.inMilliseconds;

  /// La fila «Servidor» de la pantalla; null si no hay nada que contar.
  (String, ZeroTone)? get reading {
    if (_unpaired) {
      return ('ninguno: solo se graba en este iPhone', ZeroTone.neutral);
    }
    return switch (_tunnel?.phase) {
      null || TunnelPhase.off => null,
      TunnelPhase.connecting => ('conectando…', ZeroTone.neutral),
      TunnelPhase.up => ('conectado', ZeroTone.ok),
      TunnelPhase.retrying => ('sin conexión: reintentando', ZeroTone.bad),
      TunnelPhase.rejected => (
        switch (_tunnel?.rejectedBy) {
          TunnelClose.token => 'este acceso caducó: prepara otra vez la transmisión, o escanea otro QR Soporte',
          TunnelClose.scope => 'este acceso es de otro servidor: prepara otra vez la transmisión, o escanea otro QR Soporte',
          TunnelClose.term => 'otro iPhone ya ocupa este puesto',
          _ => 'ya cerró este partido',
        },
        ZeroTone.bad,
      ),
    };
  }

  /// Mira otra vez con qué papel toca estar. Llamarlo de más no cuesta nada.
  void update() {
    if (_disposed) {
      return;
    }
    _linkDownSinceMs = linkUp() ? null : _linkDownSinceMs ?? _clock.elapsedMilliseconds;
    final MatchEngine? engine = host.engine;
    final StateReplica? pizarra = replica?.call();
    final _Target? quiere = host.serving && engine != null
        // El term de un maestro es ≥1 (ADR 0023 §7): el que arranca solo aún no ha negociado.
        ? (role: TunnelSender.master, matchId: engine.matchId, term: max(1, term()))
        : isSlave() && pizarra != null
        // El hub no compara el term de un esclavo: uno nuevo no es motivo para reconectar.
        ? (role: TunnelSender.slave, matchId: pizarra.matchId, term: 0)
        : null;
    if (quiere != _target) {
      _close();
      _target = quiere;
      if (quiere != null) {
        unawaited(_open(quiere));
      }
      notifyListeners();
    }
    _followEmitting();
  }

  /// Una orden por cada EMITIR y por cada PARAR. Si entre medias alguien lo quita del aire desde
  /// un mando, se queda quitado: no se vuelve a pedir.
  void _followEmitting() {
    final bool emite = emitting?.call() ?? false;
    if (emite != _wasEmitting) {
      _wasEmitting = emite;
      if (emite) {
        // Solo el que dirige: un esclavo que toma el relevo no puede volver a poner al aire lo
        // que el operador había quitado.
        _relayOrder = host.engine == null ? null : 'start';
      } else if (!_offAirFirst) {
        _relayOrder = 'stop';
      }
      _offAirFirst = false;
    }
    // Puede no haber túnel aún: sale en cuanto el VPS diga que tiene relé. Con un VPS que no lo
    // dice, que emite solo, no se manda nada.
    if (_relayOrder case final String order when !_askingRelay && (host.engine?.canStream ?? false)) {
      unawaited(_askRelay(order));
    }
  }

  /// PARAR: primero fuera del aire y después se corta el programa. Al revés, lo último que vería el
  /// público es la tarjeta de espera. Sin internet no espera: la orden saldrá cuando vuelva.
  Future<void> goOffAir() async {
    if (host.engine == null) {
      return;
    }
    _offAirFirst = true;
    _relayOrder = 'stop';
    if (_askingRelay || !host.engine!.canStream) {
      return;
    }
    await _askRelay('stop').timeout(offAirWait, onTimeout: () {});
    if (_relayOrder == null) {
      await Future<void>.delayed(offAirSettle);
    }
  }

  Future<void> _askRelay(String action) async {
    final VpsTunnel? t = _tunnel;
    if (t == null) {
      return;
    }
    _askingRelay = true;
    try {
      await t.relay(action);
      if (_relayOrder == action) {
        _relayOrder = null;
      }
    } on Exception {
      // Sin respuesta o con un problema: se repite en el siguiente tic, que es de un segundo.
    } finally {
      _askingRelay = false;
    }
  }

  Future<void> _open(_Target t) async {
    final VpsPairing? p;
    final String id;
    try {
      p = await pairing();
      id = await deviceId();
      await time.refresh();
    } on Exception {
      // El canal nativo no contestó: el siguiente tic lo vuelve a intentar.
      if (_target == t) {
        _target = null;
      }
      return;
    }
    if (_disposed || _target != t || _tunnel != null) {
      return;
    }
    _pairing = p;
    _unpaired = p == null;
    if (p == null) {
      notifyListeners();
      return;
    }
    final MatchEngine? engine = t.role == TunnelSender.master ? host.engine : null;
    final VpsTunnel nuevo = VpsTunnel(
      url: p.tunnel,
      token: p.rigKey,
      role: t.role,
      hello: () => _hello(t, p!, id, engine),
      rigMs: time.nowMs,
      state: engine == null ? null : () => host.api!.stateDto(),
      onCommand: engine == null ? null : (request) => host.api!.command(request),
      onMessage: _received,
      onChanged: _onPhase,
      connect: connect,
      retryUnit: retryUnit,
    );
    _tunnel = nuevo;
    if (engine != null) {
      host.api?.relay = nuevo.relay;
      _changes = engine.changes.listen((_) {
        if (host.api case final api?) {
          nuevo.sendState(api.stateDto());
        }
      });
    }
    nuevo.open();
  }

  Map<String, Object?> _hello(_Target t, VpsPairing p, String id, MatchEngine? engine) => <String, Object?>{
    'rig_id': p.rigId,
    'match_id': t.matchId,
    'role': t.role.name,
    'side': camera.name,
    'device_id': id,
    'term': t.role == TunnelSender.master ? t.term : replica?.call()?.term ?? 0,
    'app_version': _appVersion,
    'boot': engine?.boot ?? _slaveBoot,
    'rev': engine?.rev ?? replica?.call()?.rev ?? 0,
    // Guardar la calibración que calcula el VPS es IOS-71: hasta entonces, ninguna.
    'calib': const <String, Object?>{'rig': null, 'pitch': null, 'band_left': null, 'band_right': null},
  };

  void _onPhase() {
    final bool arriba = _tunnel?.isUp ?? false;
    // Si no deja entrar, contesta: otro servidor no arregla eso.
    final bool contesta = arriba || _tunnel?.phase == TunnelPhase.rejected;
    _downSinceMs = contesta ? null : _downSinceMs ?? _clock.elapsedMilliseconds;
    if (!arriba) {
      _masterLostSinceMs = null;
      // Sin oír al servidor no se sabe cómo van: no se enseña un «Al aire» viejo.
      _channels = const <RelayChannel>[];
      if (host.engine case final MatchEngine e) {
        // El relé sigue en el VPS aunque no le oigamos; lo que no se puede es mandarle.
        e.setRelay(streaming: e.streaming, canStream: false);
      }
    }
    if (_target?.role == TunnelSender.master) {
      host.vpsUrl = arriba ? _base : null;
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// El VPS por HTTPS: el mismo dominio del túnel.
  Uri? get _base {
    final Uri? t = _pairing?.tunnel;
    return t == null ? null : Uri(scheme: 'https', host: t.host, port: t.hasPort ? t.port : null);
  }

  void _received(String type, Map<String, Object?> data) {
    switch (type) {
      case 'relay_state':
        host.engine?.setRelay(streaming: data['streaming']! as bool, canStream: data['can_stream']! as bool);
        _channels = RelayChannel.listFrom(data['destinations']! as List<Object?>);
        _followEmitting();
        notifyListeners();
      case 'ads_changed':
        unawaited(_ads(data));
      case 'master_status':
        _masterLostSinceMs = data['state'] == 'lost' ? _clock.elapsedMilliseconds - (data['for_ms']! as int) : null;
      case 'replica':
        // Al maestro le llega la suya de antes: adoptarla al arrancar es del relevo.
        if (_target?.role == TunnelSender.slave) {
          onReplica?.call(jsonEncode(<String, Object?>{...data, 'version': replicaVersion}));
        }
      default:
        // `subscribe` (miniaturas, IOS-66) y `calibration_ready` (IOS-71) aún no se atienden.
        break;
    }
  }

  Future<void> _ads(Map<String, Object?> data) async {
    final Uri? base = _base;
    final String? token = _pairing?.rigKey;
    if (adPacks == null || base == null || token == null) {
      return;
    }
    try {
      await adPacks!.onAdsChanged(data, base: base, token: token);
    } on Exception {
      // Lo bajado se queda, y el VPS lo vuelve a decir tras el siguiente `welcome`.
    }
  }

  /// La pizarra del maestro, también al VPS: la misma que va al esclavo por el enlace.
  void sendReplica(String json) {
    final VpsTunnel? t = _tunnel;
    if (t == null || !t.isUp || _target?.role != TunnelSender.master) {
      return;
    }
    final Map<String, Object?> r = jsonDecode(json) as Map<String, Object?>;
    t.sendReplica(<String, Object?>{
      ...r..remove('version'),
      // El modo del director y el plan de anuncios los lleva el nativo y aún no los cuenta.
      'director': const <String, Object?>{},
      'ads': const <String, Object?>{},
      'ai': detecting?.call() ?? false,
      'idempotency': <Object?>[
        for (final Object? e in r['idempotency'] as List<Object?>? ?? const <Object?>[])
          if (e case {'key': final String k, 'status': final int s, 'rev': final int v})
            // La caché la guarda como «orden clave»; el contrato lleva solo la clave.
            if (validIdempotencyKey(k.split(' ').last))
              <String, Object?>{'key': k.split(' ').last, 'status': s, 'rev': v},
      ],
    });
  }

  void _onTick() {
    update();
    _sinceRefresh += 1;
    if (_tunnel != null && _sinceRefresh >= 30) {
      _sinceRefresh = 0;
      unawaited(time.refresh().then((_) {}, onError: (Object _) {}));
    }
    if (_target?.role == TunnelSender.master) {
      if (telemetry?.call() case final Map<String, Object?> foto) {
        final Map<String, Object?> quien = <String, Object?>{'side': camera.name, 'role': TunnelSender.master.name};
        _tunnel?.sendTelemetry(<String, Object?>{
          ...quien,
          'snapshot': <String, Object?>{...foto, ...quien},
        });
      }
    }
    if (_toldLost != masterLost) {
      _toldLost = masterLost;
      notifyListeners();
    }
  }

  void _close() {
    unawaited(_changes?.cancel());
    _changes = null;
    final VpsTunnel? t = _tunnel;
    _tunnel = null;
    _unpaired = false;
    _downSinceMs = null;
    _masterLostSinceMs = null;
    if (t != null) {
      host
        ..vpsUrl = null
        ..api?.relay = null;
      t.close();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _tick.cancel();
    host.removeListener(update);
    _close();
    super.dispose();
  }
}

/// Un nombre propio y estable de este móvil para el VPS, guardado la primera vez.
String newTunnelDeviceId() {
  final Random azar = Random.secure();
  return 'z-${<String>[for (int i = 0; i < 16; i++) azar.nextInt(16).toRadixString(16)].join()}';
}
