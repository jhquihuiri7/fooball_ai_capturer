/// Una transmisión en la nube: qué sale, a dónde y en qué punto está (ADR 0038 §2 de football-ai).
library;

import 'package:football_ai_capture/src/cloud/cloud_failure.dart';
import 'package:football_ai_capture/src/event_kind.dart';

enum BroadcastState {
  draft('Sin preparar'),
  preparing('Encendiendo su servidor…'),

  /// El servidor contesta: ya se puede emitir.
  ready('Lista para emitir'),
  live('Al aire'),

  /// Guardando la grabación y apagando.
  ending('Terminando'),
  ended('Terminada'),
  failed('No se pudo encender su servidor');

  const BroadcastState(this.label);
  final String label;
}

/// Cómo está el servidor de una que ya lo tiene. Lo cuenta la nube: el reloj de un iPhone puede ir mal.
enum BroadcastServer {
  ok,

  /// Lleva más de dos minutos sin contestar.
  silent,

  /// Se está encendiendo otro en su lugar.
  replacing,
}

/// Lo que se elige antes de prepararla.
class BroadcastPlan {
  const BroadcastPlan({required this.title, required this.kind, required this.cameras, required this.channels});

  final String title;
  final EventKind kind;

  /// Cuántos iPhone: uno o dos.
  final int cameras;

  /// Los identificadores de sus canales. Sin ninguno, el partido solo se graba.
  final List<String> channels;

  Map<String, Object?> toJson() => <String, Object?>{
    'title': title.trim(),
    'kind': kind.wire,
    'cameras': cameras,
    'channels': channels,
  };
}

/// El partido entero, mientras se pueda bajar.
class MatchRecording {
  const MatchRecording({required this.bytes, required this.until});

  static MatchRecording? fromJson(Object? json) => switch (json) {
    {'size': final int size, 'until': final String until} => MatchRecording(
      bytes: size,
      until: DateTime.parse(until).toLocal(),
    ),
    _ => null,
  };

  final int bytes;

  /// Cuándo se borra.
  final DateTime until;
}

class Broadcast {
  const Broadcast({
    required this.id,
    required this.plan,
    required this.state,
    this.server = BroadcastServer.ok,
    this.liveAt,
    this.closedBy,
    this.recording,
  });

  factory Broadcast.fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'title': final String title,
      'cameras': final int cameras,
      'channels': final List<Object?> channels,
      'state': final String state,
    }) {
      return Broadcast(
        id: id,
        plan: BroadcastPlan(
          title: title,
          kind: EventKind.fromWire(json['kind']),
          cameras: cameras,
          channels: channels.whereType<String>().toList(),
        ),
        // Con uno que esta versión no conoce no se puede hacer nada.
        state: BroadcastState.values.asNameMap()[state] ?? BroadcastState.ended,
        server: BroadcastServer.values.asNameMap()[json['server']] ?? BroadcastServer.ok,
        liveAt: DateTime.tryParse('${json['live_at']}')?.toLocal(),
        closedBy: json['closed_by'] as String?,
        recording: MatchRecording.fromJson(json['recording']),
      );
    }
    throw const CloudFailure.unexpected();
  }

  final String id;
  final BroadcastPlan plan;
  final BroadcastState state;
  final BroadcastServer server;

  /// Cuándo salió al aire.
  final DateTime? liveAt;

  /// Si se cerró sola, por qué: `idle`, nadie transmitía; `hours`, se pasó de sus horas.
  final String? closedBy;
  final MatchRecording? recording;

  /// Ya tiene servidor: se puede abrir la cámara y emitir.
  bool get isReady => state == BroadcastState.ready || state == BroadcastState.live;

  /// Ocupa el hueco de la organización: hasta que termine no se prepara otra.
  bool get isRunning => isReady || state == BroadcastState.preparing;

  /// Hay un servidor encendiéndose: el primero, o uno de repuesto.
  bool get isWaiting => state == BroadcastState.preparing || (isReady && server == BroadcastServer.replacing);
}

/// Lo que lleva gastado la organización este mes.
class CloudUsage {
  const CloudUsage({required this.matches, required this.matchesPerMonth, required this.hoursPerMatch});

  factory CloudUsage.fromJson(Object? json) => switch (json) {
    {
      'matches': final int matches,
      'matches_per_month': final int perMonth,
      'hours_per_match': final int hours,
    } =>
      CloudUsage(matches: matches, matchesPerMonth: perMonth, hoursPerMatch: hours),
    _ => throw const CloudFailure.unexpected(),
  };

  final int matches;
  final int matchesPerMonth;
  final int hoursPerMatch;
}
