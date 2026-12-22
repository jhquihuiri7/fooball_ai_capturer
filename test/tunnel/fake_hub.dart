import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:football_ai_capture/src/tunnel/tunnel_v1.dart';

/// Un VPS de mentira en esta máquina: acepta el túnel y habla el protocolo de verdad.
class FakeHub {
  FakeHub._(this._server) {
    _server.listen(_accept);
  }

  static Future<FakeHub> start() async => FakeHub._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  static const Duration patience = Duration(seconds: 5);

  final HttpServer _server;
  final StreamController<HubPeer> _peers = StreamController<HubPeer>();
  late final StreamIterator<HubPeer> _it = StreamIterator<HubPeer>(_peers.stream);
  final List<HubPeer> _all = <HubPeer>[];

  /// Con qué se rechazan los siguientes intentos, antes de abrir.
  List<int> refuse = <int>[];

  int get connections => _all.length;
  Uri get url => Uri.parse('ws://127.0.0.1:${_server.port}/tunnel/v1');

  Future<void> _accept(HttpRequest r) async {
    if (refuse.isNotEmpty) {
      r.response.statusCode = refuse.removeAt(0);
      await r.response.close();
      return;
    }
    final String? auth = r.headers.value(HttpHeaders.authorizationHeader);
    final String? ext = r.headers.value('sec-websocket-extensions');
    final HubPeer p = HubPeer(await WebSocketTransformer.upgrade(r), auth, ext);
    _all.add(p);
    _peers.add(p);
  }

  /// La siguiente conexión.
  Future<HubPeer> next() async {
    await _it.moveNext().timeout(patience);
    return _it.current;
  }

  /// La siguiente conexión, ya aceptada.
  Future<HubPeer> welcome() async {
    final HubPeer p = await next();
    final TunnelMessage h = await p.next('hello');
    p.hello = h.data;
    p.send('welcome', <String, Object?>{'role': h.data['role'], 'term': h.data['term']}, replyTo: h.id);
    return p;
  }

  Future<void> close() async {
    for (final HubPeer p in _all) {
      unawaited(p.close());
    }
    await _server.close(force: true);
  }
}

class HubPeer {
  HubPeer(this._ws, this.authorization, this.extensions) {
    _ws.listen(_in.add, onDone: _in.close);
  }

  final WebSocket _ws;
  final String? authorization;
  final String? extensions;
  Map<String, Object?> hello = <String, Object?>{};
  final StreamController<Object?> _in = StreamController<Object?>();
  late final StreamIterator<Object?> _it = StreamIterator<Object?>(_in.stream);
  int _seq = 0;

  /// El siguiente mensaje o, con `type`, el siguiente de ese tipo.
  Future<TunnelMessage> next([String? type]) async {
    while (await _it.moveNext().timeout(FakeHub.patience)) {
      final Object? trama = _it.current;
      final String rol = (jsonDecode(trama! as String) as Map<String, Object?>)['type'] == 'hello'
          ? ((jsonDecode(trama as String) as Map<String, Object?>)['data']! as Map<String, Object?>)['role']! as String
          : hello['role'] as String? ?? 'master';
      final TunnelMessage m = parseTunnel(trama, sender: TunnelSender.values.byName(rol));
      if (type == null || m.type == type) {
        return m;
      }
    }
    throw StateError('se cerró esperando $type');
  }

  String send(String type, Map<String, Object?> data, {String? replyTo}) {
    _seq += 1;
    final TunnelMessage m = TunnelMessage(type: type, id: 'h:$_seq', data: data, replyTo: replyTo);
    _ws.add(encodeTunnel(m, sender: TunnelSender.hub));
    return m.id;
  }

  void respond(String id, int status, Map<String, Object?> body) => send('response', <String, Object?>{
    'status': status,
    'headers': <String, Object?>{
      'content-type': status < 400 ? 'application/json' : 'application/problem+json',
    },
    'body': body,
  }, replyTo: id);

  void raw(String text) => _ws.add(text);

  Future<void> close([int code = 1000, String? reason]) => _ws.close(code, reason);
}
