/// El túnel saliente al VPS (IOS-65; ADR 0022 §4-§10 y ADR 0023 §9): una conexión WebSocket
/// que abre el móvil, porque detrás del CGNAT de Starlink nadie puede llamarle a él.
///
/// [VpsTunnel] solo sabe de la conexión: manda el `hello`, contesta a los `ping`, atiende
/// los `command` por orden, casa cada `response` con lo que se pidió y vuelve sola. Qué se
/// contesta y qué se hace con lo que llega lo dice quien lo abre (`RigTunnel`).
///
/// - La espera entre intentos es `uniforme(0,5; 1) × min(30, 2^n)` s y vuelve a 1 s con el
///   `welcome`. Tras 4401, 4403, 4409 y 4410 no se reintenta.
/// - 30 s sin recibir nada, y la conexión se da por muerta. Eso acota también lo que puede
///   quedar por salir: el VPS cierra igual por su lado.
/// - `state` se fusiona: fuera de la conexión no se guarda ninguno, y tras el `welcome` sale
///   el vigente. Una `response` se tira si se cerró la conexión por la que llegó su orden.
/// - La compresión por mensaje va activada (la de dart:io por defecto): sin ella no se
///   cumplen los 0,25 Mbit/s (nota de NUBE-12).
///
/// El token viaja solo en la cabecera: nunca en un texto, un error o un log.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/server/api_server.dart';
import 'package:football_ai_capture/src/server/match_engine.dart' show OrderError;
import 'package:football_ai_capture/src/tunnel/tunnel_v1.dart';

enum TunnelPhase {
  /// Sin abrir, o cerrado por quien lo abrió.
  off,

  /// Abriendo la conexión, o esperando el `welcome`.
  connecting,

  /// Con `welcome`.
  up,

  /// Cortado: vuelve solo.
  retrying,

  /// El VPS lo rechazó y no se reintenta: [VpsTunnel.rejectedBy].
  rejected,
}

/// Los cierres tras los que no se reintenta.
const Set<int> _final = <int>{
  TunnelClose.token,
  TunnelClose.scope,
  TunnelClose.term,
  TunnelClose.matchClosed,
};

typedef TunnelConnect = Future<WebSocket> Function(Uri url, Map<String, String> headers);

Future<WebSocket> _connectWebSocket(Uri url, Map<String, String> headers) =>
    WebSocket.connect('$url', headers: headers);

class VpsTunnel {
  VpsTunnel({
    required this.url,
    required String token,
    required this.role,
    required this.hello,
    required this.rigMs,
    this.state,
    this.onCommand,
    this.onMessage,
    this.onChanged,
    TunnelConnect? connect,
    Random? random,
    this.retryUnit = const Duration(seconds: 1),
    this.silence = tunnelSilence,
    this.handshake = tunnelHandshakeTimeout,
  }) : _token = token,
       _connect = connect ?? _connectWebSocket,
       _random = random ?? Random();

  final Uri url;
  final String _token;

  /// Con qué papel se abre: solo el maestro manda el partido y atiende órdenes.
  final TunnelSender role;

  /// El `data` del `hello`, al día en cada conexión.
  final Map<String, Object?> Function() hello;

  /// El reloj del soporte, en ms.
  final int Function() rigMs;

  /// El DTO vigente, para mandarlo tras el `welcome`.
  final Map<String, Object?> Function()? state;

  /// Atiende un `command`. Un fallo suyo es un 500, no un túnel caído.
  final Future<CommandReply> Function(ApiRequest request)? onCommand;

  /// Lo demás que manda el VPS: `relay_state`, `ads_changed`, `master_status`, `replica`…
  final void Function(String type, Map<String, Object?> data)? onMessage;
  final void Function()? onChanged;

  final TunnelConnect _connect;
  final Random _random;

  /// La espera del primer reintento; los siguientes la doblan hasta 30 veces.
  final Duration retryUnit;
  final Duration silence;
  final Duration handshake;

  TunnelPhase phase = TunnelPhase.off;

  /// El código con el que el VPS lo rechazó para siempre, si lo hizo.
  int? rejectedBy;

  /// El term vigente que dijo el VPS, en el `welcome` o al rechazarlo.
  int? hubTerm;

  /// Errores del protocolo, de los dos lados. El último, sin datos del mensaje.
  int errors = 0;
  String? lastError;

  bool get isUp => phase == TunnelPhase.up;

  _Link? _link;
  bool _closed = false;

  /// De todos los túneles de este arranque: un `id` no se repite aunque se abra otro.
  static int _seq = 0;
  Completer<void>? _wake;
  final Map<String, Completer<Map<String, Object?>>> _asked = <String, Completer<Map<String, Object?>>>{};

  void open() {
    if (phase == TunnelPhase.off && !_closed) {
      unawaited(_run());
    }
  }

  /// Cierra y no vuelve a abrir.
  void close() {
    _closed = true;
    _wake?.complete();
    _wake = null;
    _link?.end(null);
    _set(TunnelPhase.off);
  }

  /// La red cambió: si está esperando para reintentar, lo hace ya.
  void retryNow() {
    _wake?.complete();
    _wake = null;
  }

  /// El partido cambió. Sin conexión no se guarda: tras el `welcome` sale el vigente.
  void sendState(Map<String, Object?> dto) => _sendUp('state', dto);

  /// 1 Hz. Es también lo que dice al VPS que el maestro sigue vivo.
  void sendTelemetry(Map<String, Object?> data) => _sendUp('telemetry', data);

  void sendReplica(Map<String, Object?> data) => _sendUp('replica', data);

  /// `stream/*` pedido desde la LAN: devuelve sin más si el relé la aplicó.
  Future<void> relay(String action) async {
    final _Link? link = _link;
    if (!isUp || link == null) {
      throw OrderError(HttpStatus.serviceUnavailable, 'sin tunel al rele: no se puede emitir');
    }
    final Completer<Map<String, Object?>> espera = Completer<Map<String, Object?>>();
    final String? id = _send(link, 'relay_command', <String, Object?>{'action': action});
    if (id == null) {
      throw OrderError(HttpStatus.badGateway, 'la orden al rele no se pudo mandar');
    }
    _asked[id] = espera;
    final Map<String, Object?> r;
    try {
      r = await espera.future.timeout(apiCommandTimeout);
    } finally {
      _asked.remove(id);
    }
    final int status = r['status']! as int;
    if (status >= HttpStatus.badRequest) {
      final Object? detalle = (r['body']! as Map<String, Object?>)['detail'];
      throw OrderError(status, detalle is String ? detalle : 'el rele no aplico la orden');
    }
  }

  // ------------------------------------------------------------------------- //
  // La conexión
  // ------------------------------------------------------------------------- //

  Future<void> _run() async {
    int fallos = 0;
    while (!_closed) {
      _set(TunnelPhase.connecting);
      final (bool hubo, int? codigo) = await _once();
      if (_closed) {
        return;
      }
      if (codigo != null && _final.contains(codigo)) {
        rejectedBy = codigo;
        _set(TunnelPhase.rejected);
        return;
      }
      fallos = hubo ? 0 : fallos;
      _set(TunnelPhase.retrying);
      final double veces = min(tunnelRetryMaxUnits, pow(2, min(fallos, 10))) * (0.5 + _random.nextDouble() / 2);
      fallos += 1;
      final Completer<void> despierta = Completer<void>();
      _wake = despierta;
      final Timer t = Timer(retryUnit * veces, () {
        if (!despierta.isCompleted) {
          despierta.complete();
        }
      });
      await despierta.future;
      t.cancel();
      if (identical(_wake, despierta)) {
        _wake = null;
      }
    }
  }

  /// Una conexión entera: si llegó a tener `welcome`, y el código con el que acabó.
  Future<(bool, int?)> _once() async {
    final WebSocket ws;
    final Future<WebSocket> abre = _connect(url, <String, String>{
      HttpHeaders.authorizationHeader: 'Bearer $_token',
    });
    try {
      ws = await abre.timeout(handshake);
    } on TimeoutException {
      // Si acaba abriéndose tarde, que no quede una conexión sin dueño.
      unawaited(abre.then((WebSocket tarde) => tarde.close(), onError: (Object _) {}));
      return (false, null);
    } on WebSocketException catch (e) {
      // Un 401 o 403 al abrir es un 4401 o 4403; un 502 o 503 de Caddy, un corte.
      return (
        false,
        switch (e.httpStatusCode) {
          HttpStatus.unauthorized => TunnelClose.token,
          HttpStatus.forbidden => TunnelClose.scope,
          _ => null,
        },
      );
    } on Exception {
      return (false, null);
    }
    if (_closed) {
      unawaited(ws.close());
      return (false, null);
    }
    final Map<String, Object?> saludo = hello();
    final _Link link = _Link(ws, silence, '${saludo['boot']}');
    _link = link;
    link.listen((Object? trama) => _received(link, trama));
    link.helloId = _send(link, 'hello', saludo);
    if (link.helloId == null) {
      // Un `hello` que el v1 no admite: no se arregla repitiéndolo deprisa.
      link.end(null);
    }
    final int? codigo = await link.done;
    _link = null;
    if (codigo == TunnelClose.term) {
      hubTerm = termOfReason(ws.closeReason) ?? hubTerm;
    }
    for (final Completer<Map<String, Object?>> c in _asked.values.toList()) {
      if (!c.isCompleted) {
        c.completeError(OrderError(HttpStatus.serviceUnavailable, 'se corto el tunel al rele'));
      }
    }
    _asked.clear();
    return (link.welcomed, codigo);
  }

  void _received(_Link link, Object? trama) {
    final TunnelMessage m;
    try {
      m = parseTunnel(trama, sender: TunnelSender.hub);
    } on TunnelError catch (e) {
      _note('${e.code} ${e.field ?? ''}');
      _send(link, 'error', <String, Object?>{...e.toData(), 'detail': _short(e.detail)}, replyTo: e.replyTo);
      return;
    }
    switch (m.type) {
      case 'welcome':
        if (m.replyTo != link.helloId || link.welcomed) {
          return;
        }
        link.welcomed = true;
        hubTerm = m.data['term'] as int?;
        _set(TunnelPhase.up);
        final Map<String, Object?> Function()? dto = state;
        if (dto != null && role == TunnelSender.master) {
          _send(link, 'state', dto());
        }
      case 'ping':
        _send(link, 'pong', const <String, Object?>{}, replyTo: m.id);
      case 'command':
        unawaited(_command(link, m));
      case 'response':
        final Completer<Map<String, Object?>>? c = _asked[m.replyTo];
        if (c != null && !c.isCompleted) {
          c.complete(m.data);
        }
      case 'error':
        _note('el VPS dice ${m.data['code']} ${m.data['field'] ?? ''}');
        final Completer<Map<String, Object?>>? c = _asked[m.replyTo];
        if (c != null && !c.isCompleted) {
          c.completeError(OrderError(HttpStatus.badGateway, 'el VPS no entendio la orden'));
        }
      default:
        onMessage?.call(m.type, m.data);
    }
  }

  Future<void> _command(_Link link, TunnelMessage m) async {
    CommandReply reply;
    try {
      final Future<CommandReply> Function(ApiRequest)? atiende = onCommand;
      reply = atiende == null
          ? CommandReply(null, ApiResponse.problem(HttpStatus.serviceUnavailable, 'este movil no dirige'))
          : await atiende(ApiRequest.fromCommand(m.data));
    } on Object {
      reply = CommandReply(null, ApiResponse.problem(HttpStatus.internalServerError, 'el maestro no pudo con la orden'));
    }
    // El `state` antes que la `response`: el VPS los lee en orden (ver [CommandReply]).
    if (reply.state case final Map<String, Object?> dto) {
      _send(link, 'state', dto);
    }
    if (_send(link, 'response', reply.responseData, replyTo: m.id) == null) {
      final ApiResponse fallo = ApiResponse.problem(HttpStatus.internalServerError, 'la respuesta no cabe en el tunel');
      _send(link, 'response', CommandReply(null, fallo).responseData, replyTo: m.id);
    }
  }

  void _sendUp(String type, Map<String, Object?> data) {
    final _Link? link = _link;
    if (link != null && isUp) {
      _send(link, type, data);
    }
  }

  /// Manda un mensaje y devuelve su `id`, o null si no salió: la conexión ya no es la
  /// vigente, o el v1 no lo admite.
  String? _send(_Link link, String type, Map<String, Object?> data, {String? replyTo}) {
    if (!link.isOpen) {
      return null;
    }
    _seq += 1;
    final TunnelMessage m = TunnelMessage(
      type: type,
      id: '${link.boot}:$_seq',
      data: data,
      replyTo: replyTo,
      rigMs: max(0, rigMs()),
    );
    try {
      link.ws.add(encodeTunnel(m, sender: role));
      return m.id;
    } on TunnelError catch (e) {
      _note('no sale $type: ${e.code} ${e.field ?? ''}');
    } on JsonUnsupportedObjectError {
      _note('no sale $type: no es JSON');
    }
    return null;
  }

  static String _short(String s) => s.length <= 200 ? s : s.substring(0, 200);

  void _note(String error) {
    errors += 1;
    lastError = error.trim();
  }

  void _set(TunnelPhase p) {
    if (phase != p) {
      phase = p;
      onChanged?.call();
    }
  }
}

/// Una conexión abierta. Acaba cuando la cierra el otro, cuando calla o cuando se le dice.
class _Link {
  _Link(this.ws, this._silence, this.boot);

  final WebSocket ws;

  /// El `boot` del `hello`: con él empieza el `id` de cada mensaje (ADR 0022 §4).
  final String boot;
  final Duration _silence;
  final Completer<int?> _done = Completer<int?>();
  StreamSubscription<Object?>? _sub;
  Timer? _watch;
  String? helloId;
  bool welcomed = false;

  Future<int?> get done => _done.future;
  bool get isOpen => !_done.isCompleted;

  void listen(void Function(Object? frame) onFrame) {
    _heard();
    _sub = ws.listen(
      (Object? f) {
        if (isOpen) {
          _heard();
          onFrame(f);
        }
      },
      onError: (Object _) => end(null),
      onDone: () => end(ws.closeCode),
    );
  }

  void _heard() {
    _watch?.cancel();
    _watch = Timer(_silence, () => end(null));
  }

  /// Sin esperar al cierre: con la red caída, tardaría lo que tarde TCP en rendirse.
  void end(int? code) {
    if (!isOpen) {
      return;
    }
    _done.complete(code);
    _watch?.cancel();
    unawaited(_sub?.cancel());
    unawaited(ws.close().then<void>((_) {}, onError: (Object _) {}));
  }
}
