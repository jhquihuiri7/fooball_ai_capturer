/// El protocolo del túnel v1 entre los móviles y el VPS (IOS-65; ADR 0022 §4-§9 y ADR 0023
/// §9 del repo football-ai), porte de `tools/nube/protocol.py`.
///
/// La regla es estricta: una clave de más, un tipo desconocido o un campo fuera de su
/// formato es un [TunnelError] con el código del ADR y la ruta del campo. El orden de las
/// comprobaciones es parte del contrato, porque decide qué error recibe un mensaje con dos
/// fallos. Lo prueban los dorados de `test/golden/tunnel.json`.
///
/// [encodeTunnel] relee lo que escribe: lo que el otro lado rechazaría no sale.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:football_ai_capture/src/ads/ad_pack_downloader.dart' show sha256Of;

const int tunnelVersion = 1;

/// Bytes por KiB: todos los topes del ADR 0022 van en KiB.
const int _kib = 1024;

/// Tope de cualquier mensaje, en bytes.
const int tunnelMaxBytes = 256 * _kib;

/// El mayor `rig_ms`, en ms: el mayor entero que un double guarda exacto.
const int tunnelRigMsMax = 9007199254740991;

/// La trama binaria empieza con la longitud del sobre, en un u16 big-endian.
const int _lengthBytes = 2;

/// Bytes del motivo de un cierre (RFC 6455 §5.5).
const int tunnelCloseReasonMaxBytes = 123;

/// Los cierres propios del túnel (ADR 0022 §9).
abstract final class TunnelClose {
  /// Token que no vale o caducado: hay que escanear otra vez el QR Soporte.
  static const int token = 4401;

  /// Otro soporte, sin permiso de túnel u otra versión.
  static const int scope = 4403;

  /// La conexión vieja, sustituida por una reconexión del mismo móvil.
  static const int replaced = 4408;

  /// Otro móvil dirige con un term mayor.
  static const int term = 4409;

  /// El partido está cerrado en el VPS.
  static const int matchClosed = 4410;
  static const int protocol = 1008;
  static const int tooLarge = 1009;
}

/// Quién manda la trama.
enum TunnelSender { master, slave, hub }

class TunnelError implements Exception {
  TunnelError(this.code, this.field, this.detail);

  final String code;

  /// La ruta del campo, como `data.kind`; null si es el mensaje entero.
  final String? field;
  final String detail;

  /// El `id` del mensaje, si se pudo leer.
  String? replyTo;

  Map<String, Object?> toData() => <String, Object?>{'code': code, 'field': field, 'detail': detail};

  @override
  String toString() => 'TunnelError($code en ${field ?? 'el mensaje'}: $detail)';
}

/// Un mensaje del túnel: el sobre con su `data`.
class TunnelMessage {
  const TunnelMessage({
    required this.type,
    required this.id,
    required this.data,
    this.replyTo,
    this.rigMs,
    this.jpeg,
  });

  final String type;
  final String id;
  final Map<String, Object?> data;
  final String? replyTo;

  /// El instante de envío en el reloj del soporte: siempre en lo que manda un móvil.
  final int? rigMs;

  /// Solo en `thumb`.
  final Uint8List? jpeg;

  Map<String, Object?> toJson() => <String, Object?>{
    'v': tunnelVersion,
    'type': type,
    'id': id,
    'reply_to': ?replyTo,
    'rig_ms': ?rigMs,
    'data': data,
  };
}

/// El term del motivo de un 4409, o null si no lo trae.
int? termOfReason(String? reason) {
  final Match? m = RegExp(r'^term=([0-9]{1,15})$').firstMatch(reason ?? '');
  return m == null ? null : int.parse(m.group(1)!);
}

String termReason(int term) => 'term=$term';

// --------------------------------------------------------------------------- //
// Los validadores de un campo
// --------------------------------------------------------------------------- //

/// Comprueba un valor; `at` es su ruta.
typedef _Check = void Function(Object? value, String at);

Never _bad(String at, String detail) => throw TunnelError('bad_field', at, detail);

class _Field {
  const _Field(this.check, {this.optional = false});

  final _Check check;

  /// Puede faltar. Un null, en cambio, no vale: la clave se omite.
  final bool optional;
}

_Field _req(_Check c) => _Field(c);
_Field _opt(_Check c) => _Field(c, optional: true);

_Check _nullable(_Check c) => (Object? v, String at) {
  if (v != null) {
    c(v, at);
  }
};

_Check _text({RegExp? pattern, int? maxLen}) => (Object? v, String at) {
  if (v is! String) {
    _bad(at, 'debe ser texto');
  }
  if (maxLen != null && v.runes.length > maxLen) {
    _bad(at, 'lleva $maxLen caracteres como mucho');
  }
  if (pattern != null && !_full(pattern, v)) {
    _bad(at, 'no tiene el formato');
  }
};

_Check _int({int min = 0, int? max}) => (Object? v, String at) {
  if (v is! int) {
    _bad(at, 'debe ser un entero');
  }
  if (v < min || (max != null && v > max)) {
    _bad(at, 'fuera de rango');
  }
};

void _bool(Object? v, String at) {
  if (v is! bool) {
    _bad(at, 'debe ser true o false');
  }
}

void _unit(Object? v, String at) {
  if (v is! num || !v.isFinite) {
    _bad(at, 'debe ser un número finito');
  }
  if (v < 0 || v > 1) {
    _bad(at, 'fuera de [0, 1]');
  }
}

_Check _oneOf(Set<Object> values) => (Object? v, String at) {
  if (!values.contains(v) || v is double) {
    _bad(at, 'debe ser uno de ${values.join(', ')}');
  }
};

void _anyObject(Object? v, String at) {
  if (v is! Map<String, Object?>) {
    _bad(at, 'debe ser un objeto');
  }
}

_Check _list(_Check item, {int? max, bool unique = false}) => (Object? v, String at) {
  if (v is! List<Object?>) {
    _bad(at, 'debe ser una lista');
  }
  if (max != null && v.length > max) {
    _bad(at, 'lleva $max como mucho');
  }
  for (final (int i, Object? e) in v.indexed) {
    item(e, '$at[$i]');
  }
  if (unique && v.toSet().length != v.length) {
    _bad(at, 'sin repetidos');
  }
};

_Check _object(Map<String, _Field> fields, {void Function(Map<String, Object?> v, String at)? also}) =>
    (Object? v, String at) {
      if (v is! Map<String, Object?>) {
        _bad(at, 'debe ser un objeto');
      }
      final List<String> sobran = v.keys.where((String k) => !fields.containsKey(k)).toList()..sort();
      if (sobran.isNotEmpty) {
        _bad('$at.${sobran.first}', 'clave desconocida');
      }
      for (final MapEntry<String, _Field> f in fields.entries) {
        final String ruta = '$at.${f.key}';
        if (v.containsKey(f.key)) {
          f.value.check(v[f.key], ruta);
        } else if (!f.value.optional) {
          _bad(ruta, 'falta');
        }
      }
      also?.call(v, at);
    };

/// El patrón casa con el texto entero, sin depender de anclas.
bool _full(RegExp p, String s) {
  final Match? m = p.matchAsPrefix(s);
  return m != null && m.end == s.length;
}

final RegExp _messageId = RegExp(r'[A-Za-z0-9._:-]{1,64}');
final _Check _id = _text(pattern: RegExp(r'[A-Za-z0-9_-]{1,64}'));
final _Check _device = _text(pattern: RegExp(r'[A-Za-z0-9._~-]{1,64}'));
final _Check _boot = _text(pattern: RegExp(r'[a-z0-9]{8,32}'));
final _Check _sha = _text(pattern: RegExp(r'[0-9a-f]{64}'));
final _Check _count = _int();
final _Check _rigMs = _int(max: tunnelRigMsMax);
final _Check _status = _int(min: 100, max: 599);
final _Check _role = _oneOf(<Object>{'master', 'slave'});
final _Check _side = _oneOf(<Object>{'left', 'right'});
final _Check _source = _oneOf(<Object>{'left', 'right', 'program', 'overview'});
final _Check _string = _text();

final _Check _calib = _object(<String, _Field>{
  for (final String k in const <String>['rig', 'pitch', 'band_left', 'band_right']) k: _req(_nullable(_sha)),
});

const Map<String, Set<String>> _calibrationFiles = <String, Set<String>>{
  'rig': <String>{'rig.json'},
  'pitch': <String>{'rig.json', 'pitch.json', 'band_left.json', 'band_right.json'},
};

final _Check _calibFile = _object(<String, _Field>{'sha256': _req(_sha), 'text': _req(_string)});

/// Claves de idempotencia que lleva una réplica, como mucho (ADR 0023 §7).
const int tunnelReplicaKeysMax = 64;

// --------------------------------------------------------------------------- //
// El catálogo
// --------------------------------------------------------------------------- //

enum _Reply { required, optional, forbidden }

class _Kind {
  const _Kind(this.senders, this.maxBytes, this.data, {this.reply = _Reply.forbidden});

  final Set<TunnelSender> senders;
  final int maxBytes;
  final _Check data;
  final _Reply reply;
}

const Set<TunnelSender> _master = <TunnelSender>{TunnelSender.master};
const Set<TunnelSender> _mobile = <TunnelSender>{TunnelSender.master, TunnelSender.slave};
const Set<TunnelSender> _hub = <TunnelSender>{TunnelSender.hub};
const Set<TunnelSender> _masterOrHub = <TunnelSender>{TunnelSender.master, TunnelSender.hub};
const String _thumb = 'thumb';

final Map<String, _Kind> _catalog = <String, _Kind>{
  'hello': _Kind(
    _mobile,
    4 * _kib,
    _object(<String, _Field>{
      'rig_id': _req(_id),
      'match_id': _req(_id),
      'role': _req(_role),
      'side': _req(_side),
      'device_id': _req(_device),
      'term': _req(_count),
      'app_version': _req(_text(maxLen: 32)),
      'models_sha': _opt(_sha),
      'boot': _req(_boot),
      'rev': _req(_count),
      'calib': _req(_calib),
    }),
  ),
  'state': _Kind(_master, 64 * _kib, (Object? v, String at) {
    _anyObject(v, at);
    if ((v! as Map<String, Object?>).containsKey('scopes')) {
      _bad('$at.scopes', 'los ámbitos son de cada petición');
    }
  }),
  'telemetry': _Kind(
    _mobile,
    8 * _kib,
    _object(<String, _Field>{'side': _req(_side), 'role': _req(_role), 'snapshot': _req(_anyObject)}),
  ),
  'anchor': _Kind(
    _master,
    _kib ~/ 4,
    _object(<String, _Field>{'rig_ms': _req(_rigMs), 'program_pts_ms': _req(_count)}),
  ),
  'mark': _Kind(
    _master,
    _kib,
    _object(<String, _Field>{
      'kind': _req(_oneOf(<Object>{'goal', 'shot', 'corner', 'free_kick', 'mark'})),
      'rig_ms': _req(_rigMs),
      'source': _req(_oneOf(<Object>{'operator', 'rules', 'whistle', 'spotter'})),
      'confidence': _req(_nullable(_unit)),
      'auto': _req(_bool),
    }),
  ),
  'events': _Kind(
    _master,
    64 * _kib,
    _object(<String, _Field>{'side': _req(_side), 'lines': _req(_list(_anyObject)), 'dropped': _req(_count)}),
  ),
  _thumb: _Kind(
    _master,
    256 * _kib,
    _object(<String, _Field>{
      'side': _req(_source),
      'width': _req(_oneOf(<Object>{640})),
      'height': _req(_oneOf(<Object>{360})),
      'capture_rig_ms': _req(_rigMs),
    }),
  ),
  'relay_command': _Kind(
    _master,
    _kib,
    _object(<String, _Field>{
      'action': _req(_oneOf(<Object>{'start', 'stop'})),
      'destinations': _opt(_list(_string)),
    }),
  ),
  'pong': _Kind(_mobile, _kib ~/ 8, _object(const <String, _Field>{}), reply: _Reply.required),
  'response': _Kind(
    _masterOrHub,
    256 * _kib,
    _object(<String, _Field>{
      'status': _req(_status),
      'headers': _req(
        _object(<String, _Field>{
          'content-type': _req(_oneOf(<Object>{'application/json', 'application/problem+json'})),
        }),
      ),
      'body': _req(_anyObject),
    }),
    reply: _Reply.required,
  ),
  'error': _Kind(
    TunnelSender.values.toSet(),
    _kib,
    _object(<String, _Field>{
      'code': _req(
        _oneOf(<Object>{
          'bad_json',
          'bad_envelope',
          'bad_version',
          'unknown_type',
          'bad_field',
          'too_large',
          'not_allowed',
          'out_of_order',
        }),
      ),
      'field': _req(_nullable(_string)),
      'detail': _req(_string),
    }),
    reply: _Reply.optional,
  ),
  'replica': _Kind(
    _masterOrHub,
    64 * _kib,
    _object(<String, _Field>{
      'match_id': _req(_id),
      'term': _req(_count),
      'seq': _req(_count),
      'rig_ms': _req(_rigMs),
      'clock_domain': _req(_boot),
      'boot': _req(_boot),
      'rev': _req(_count),
      'match': _req(_anyObject),
      'lineups': _req(_anyObject),
      'calib': _req(_nullable(_calib)),
      'director': _req(_anyObject),
      'ai': _req(_bool),
      'ads': _req(_anyObject),
      'idempotency': _req(
        _list(
          _object(<String, _Field>{
            'key': _req(_text(pattern: RegExp(r'[A-Za-z0-9._:-]{1,128}'))),
            'status': _req(_status),
            'rev': _req(_count),
          }),
          max: tunnelReplicaKeysMax,
        ),
      ),
    }),
  ),
  'welcome': _Kind(
    _hub,
    _kib ~/ 4,
    _object(<String, _Field>{'role': _req(_role), 'term': _req(_count)}),
    reply: _Reply.required,
  ),
  'command': _Kind(
    _hub,
    256 * _kib,
    _object(
      <String, _Field>{
        'method': _req(_oneOf(<Object>{'GET', 'POST'})),
        'path': _req(_text(pattern: RegExp('/api/v1/[A-Za-z0-9._~%/-]*'))),
        'query': _opt(_text(pattern: RegExp(r'[^?#\s][^#\s]*'))),
        'headers': _req(
          _object(<String, _Field>{
            for (final String k in const <String>['authorization', 'idempotency-key', 'x-zero-device', 'content-type'])
              k: _opt(_string),
          }),
        ),
        'principal': _req(_oneOf(<Object>{'bearer', 'operator'})),
        'body': _req(_nullable(_anyObject)),
      },
      also: (Map<String, Object?> v, String at) {
        if ((v['path']! as String).split('/').contains('..')) {
          _bad('$at.path', 'sin segmentos «..»');
        }
      },
    ),
  ),
  'calibration_ready': _Kind(
    _hub,
    256 * _kib,
    _object(
      <String, _Field>{
        'pair_id': _req(_id),
        'kind': _req(_oneOf(<Object>{'rig', 'pitch'})),
        'files': _req((Object? v, String at) {
          _anyObject(v, at);
          (v! as Map<String, Object?>).forEach((String k, Object? f) => _calibFile(f, '$at.$k'));
        }),
      },
      also: (Map<String, Object?> v, String at) {
        final Map<String, Object?> files = v['files']! as Map<String, Object?>;
        final Set<String> esperados = _calibrationFiles[v['kind']]!;
        if (files.length != esperados.length || !esperados.containsAll(files.keys)) {
          _bad('$at.files', 'lleva ${esperados.join(', ')}');
        }
        files.forEach((String nombre, Object? f) {
          final Map<String, Object?> fichero = f! as Map<String, Object?>;
          if (sha256Of(utf8.encode(fichero['text']! as String)) != fichero['sha256']) {
            _bad('$at.files.$nombre.sha256', 'no es el sha256 de text');
          }
        });
      },
    ),
  ),
  'relay_state': _Kind(
    _hub,
    4 * _kib,
    _object(<String, _Field>{
      'streaming': _req(_bool),
      'can_stream': _req(_bool),
      'destinations': _req(
        _list(
          _object(<String, _Field>{
            'name': _req(_string),
            'label': _req(_string),
            'on_air': _req(_bool),
            'status': _req(_string),
          }),
        ),
      ),
    }),
  ),
  'ads_changed': _Kind(
    _hub,
    _kib,
    _object(<String, _Field>{
      'manifest_sha256': _req(_sha),
      // Una ruta del mismo dominio: nunca `//otro` ni `https://…`.
      'url': _req(_text(pattern: RegExp(r'/(?!/)\S*'))),
    }),
  ),
  'subscribe': _Kind(
    _hub,
    _kib ~/ 4,
    _object(<String, _Field>{'thumbs': _req(_list(_source, unique: true))}),
  ),
  'ping': _Kind(_hub, _kib ~/ 8, _object(const <String, _Field>{})),
  'master_status': _Kind(
    _hub,
    _kib ~/ 4,
    _object(<String, _Field>{
      'state': _req(_oneOf(<Object>{'up', 'lost', 'unknown'})),
      'term': _req(_count),
      'device_id': _req(_nullable(_device)),
      'for_ms': _req(_count),
    }),
  ),
};

// --------------------------------------------------------------------------- //
// Leer y escribir
// --------------------------------------------------------------------------- //

/// Lee una trama del WebSocket (texto o binaria) que manda `sender`.
TunnelMessage parseTunnel(Object? frame, {required TunnelSender sender}) {
  if (frame is String) {
    final int bytes = utf8.encode(frame).length;
    _checkTotal(bytes);
    return _envelope(_decode(frame), sender, bytes, null);
  }
  if (frame is! List<int>) {
    throw TunnelError('bad_envelope', null, 'ni texto ni binario');
  }
  _checkTotal(frame.length);
  final int inicio = frame.length < _lengthBytes ? _lengthBytes : _lengthBytes + (frame[0] << 8 | frame[1]);
  if (frame.length < inicio) {
    throw TunnelError('bad_envelope', null, 'la trama no trae el sobre que anuncia');
  }
  final String sobre;
  try {
    sobre = utf8.decode(frame.sublist(_lengthBytes, inicio));
  } on FormatException {
    throw TunnelError('bad_json', null, 'el sobre no es UTF-8');
  }
  return _envelope(_decode(sobre), sender, frame.length, Uint8List.fromList(frame.sublist(inicio)));
}

/// La trama de `message` tal como la manda `sender`: binaria si es `thumb`, y de texto si no.
Object encodeTunnel(TunnelMessage message, {required TunnelSender sender}) {
  final String texto = jsonEncode(message.toJson());
  final Object trama;
  if (message.type == _thumb) {
    final List<int> sobre = utf8.encode(texto);
    trama = Uint8List.fromList(<int>[sobre.length >> 8 & 0xff, sobre.length & 0xff, ...sobre, ...?message.jpeg]);
  } else {
    trama = texto;
  }
  parseTunnel(trama, sender: sender);
  return trama;
}

void _checkTotal(int bytes) {
  if (bytes > tunnelMaxBytes) {
    throw TunnelError('too_large', null, '$bytes B; el tope es $tunnelMaxBytes B');
  }
}

Object? _decode(String text) {
  // jsonDecode se queda con la última de dos claves iguales, y otro lector con la primera.
  // El `reviver` pasa por todas: si pasa por más de las que quedan, había una repetida.
  int leidas = 0;
  final Object? json;
  try {
    json = jsonDecode(text, reviver: (Object? _, Object? v) {
      leidas += 1;
      return v;
    });
  } on FormatException catch (e) {
    throw TunnelError('bad_json', null, e.message);
  }
  if (leidas != _nodes(json)) {
    throw TunnelError('bad_json', null, 'clave repetida en un objeto');
  }
  return json;
}

int _nodes(Object? v) => switch (v) {
  final Map<String, Object?> m => m.values.fold(1, (int n, Object? e) => n + _nodes(e)),
  final List<Object?> l => l.fold(1, (int n, Object? e) => n + _nodes(e)),
  _ => 1,
};

TunnelMessage _envelope(Object? raw, TunnelSender sender, int bytes, Uint8List? jpeg) {
  if (raw is! Map<String, Object?>) {
    throw TunnelError('bad_envelope', null, 'un mensaje es un objeto JSON');
  }
  try {
    return _message(raw, sender, bytes, jpeg);
  } on TunnelError catch (e) {
    final Object? id = raw['id'];
    if (id is String && _full(_messageId, id)) {
      e.replyTo = id;
    }
    rethrow;
  }
}

Never _badEnvelope(String field, String detail) => throw TunnelError('bad_envelope', field, detail);

TunnelMessage _message(Map<String, Object?> raw, TunnelSender sender, int bytes, Uint8List? jpeg) {
  if (!raw.containsKey('v')) {
    _badEnvelope('v', 'falta');
  }
  final Object? v = raw['v'];
  if (v is! int || v != tunnelVersion) {
    throw TunnelError('bad_version', 'v', 'este lado habla v$tunnelVersion');
  }
  final Object? type = raw['type'];
  if (type is! String) {
    _badEnvelope('type', 'falta o no es texto');
  }
  final _Kind? kind = _catalog[type];
  if (kind == null) {
    throw TunnelError('unknown_type', 'type', 'tipo desconocido');
  }
  if ((type == _thumb) != (jpeg != null)) {
    _badEnvelope('type', 'thumb va en una trama binaria, y solo thumb');
  }
  if (!kind.senders.contains(sender)) {
    throw TunnelError('not_allowed', 'type', '$type no lo manda ${sender.name}');
  }
  if (bytes > kind.maxBytes) {
    throw TunnelError('too_large', null, '$type admite ${kind.maxBytes} B y son $bytes');
  }
  const Set<String> claves = <String>{'v', 'type', 'id', 'reply_to', 'rig_ms', 'data'};
  final List<String> sobran = raw.keys.where((String k) => !claves.contains(k)).toList()..sort();
  if (sobran.isNotEmpty) {
    _badEnvelope(sobran.first, 'clave desconocida en el sobre');
  }
  final Object? id = raw['id'];
  if (id is! String || !_full(_messageId, id)) {
    _badEnvelope('id', 'no tiene el formato');
  }
  final Object? replyTo = raw['reply_to'];
  if (raw.containsKey('reply_to')) {
    if (kind.reply == _Reply.forbidden) {
      _badEnvelope('reply_to', '$type no contesta a nada');
    }
    if (replyTo is! String || !_full(_messageId, replyTo)) {
      _badEnvelope('reply_to', 'no tiene el formato');
    }
  } else if (kind.reply == _Reply.required) {
    _badEnvelope('reply_to', '$type contesta a un id y no lo dice');
  }
  final Object? rigMs = raw['rig_ms'];
  if (sender == TunnelSender.hub) {
    if (raw.containsKey('rig_ms')) {
      _badEnvelope('rig_ms', 'el hub no tiene el reloj del soporte');
    }
  } else if (rigMs is! int || rigMs < 0 || rigMs > tunnelRigMsMax) {
    _badEnvelope('rig_ms', 'un móvil lo manda siempre');
  }
  final Object? data = raw['data'];
  if (data is! Map<String, Object?>) {
    _badEnvelope('data', 'falta o no es un objeto');
  }
  kind.data(data, 'data');
  if (jpeg != null && (jpeg.length < 2 || jpeg[0] != 0xff || jpeg[1] != 0xd8)) {
    _bad('jpeg', 'lo que sigue al sobre no es un JPEG');
  }
  return TunnelMessage(
    type: type,
    id: id,
    data: data,
    replyTo: replyTo as String?,
    rigMs: rigMs as int?,
    jpeg: jpeg,
  );
}
