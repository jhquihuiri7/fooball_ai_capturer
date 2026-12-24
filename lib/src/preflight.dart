/// Lo que se mira antes de pulsar EMITIR (A-04): la subida, la batería y los canales. El espacio y el
/// servidor ya se contaban. Avisa y no impide: en la cancha decide quien transmite.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/tunnel/relay_channel.dart';

enum CheckState { ok, note, bad }

class PreflightCheck {
  const PreflightCheck(this.label, this.text, this.state);

  final String label;
  final String text;
  final CheckState state;
}

/// Lo que dijo la prueba de subida del nativo (`measureUplink`).
class UplinkReading {
  const UplinkReading({this.confirmedBps = 0, this.stepsPassed = 0, this.resent = 0, this.problem});

  /// `null` si no midió: sin servidor, o porque EMITIR la cortó.
  static UplinkReading? fromJson(String json) => switch (jsonDecode(json)) {
    {'error': final String problem} => UplinkReading(problem: problem),
    {'confirmed_bps': final int bps, 'steps_passed': final int steps, 'resent': final num resent} => UplinkReading(
      confirmedBps: bps,
      stepsPassed: steps,
      resent: resent.toDouble(),
    ),
    _ => null,
  };

  final int confirmedBps;
  final int stepsPassed;
  final double resent;
  final String? problem;

  /// [canLower]: se puede elegir 720p, que con dos iPhone no.
  PreflightCheck check({required bool hd, required bool canLower}) {
    final String quality = hd ? '1080p' : '720p';
    if (problem case final String p) {
      return PreflightCheck('Internet', switch (p) {
        'unreachable' => 'Esta red no deja llegar al servidor. Prueba con los datos del teléfono.',
        'rejected' => 'El servidor no acepta este iPhone. Prepara otra vez la transmisión.',
        _ => 'La prueba se cortó: la conexión va y viene.',
      }, CheckState.bad);
    }
    if (stepsPassed >= uplinkSteps) {
      return resent < uplinkResentMax
          ? PreflightCheck('Internet', 'bien: cabe a $quality', CheckState.ok)
          : PreflightCheck(
              'Internet',
              'Cabe a $quality, pero la red pierde el ${(resent * 100).round()} %: puede cortarse.',
              CheckState.bad,
            );
    }
    final String advice = hd && canLower && confirmedBps >= uplinkFor720pBps
        ? 'Con 720p irá firme.'
        : stepsPassed == uplinkSteps - 1
        ? 'La calidad bajará a ratos.'
        : 'Habrá cortes: busca otra red.';
    return PreflightCheck(
      'Internet',
      'Sube ${_mbps(confirmedBps)} Mbit/s y $quality pide ${_mbps(hd ? uplinkFor1080pBps : uplinkFor720pBps)}. $advice',
      CheckState.bad,
    );
  }

  static String _mbps(int bps) => (bps / 1e6).toStringAsFixed(1).replaceFirst('.', ',');
}

/// Mide la subida una vez, en cuanto hay servidor, y otra cada vez que se pide: gasta datos.
class UplinkMeter extends ChangeNotifier {
  UplinkMeter(this._measure);

  final Future<String> Function() _measure;
  bool _started = false;
  bool _disposed = false;

  bool get measuring => _measuring;
  bool _measuring = false;
  UplinkReading? _reading;

  /// La primera medida. Llamarlo de más no cuesta nada.
  void start() {
    if (_started) return;
    _started = true;
    unawaited(measure());
  }

  Future<void> measure() async {
    if (_measuring) return;
    _measuring = true;
    notifyListeners();
    UplinkReading? now;
    try {
      now = UplinkReading.fromJson(await _measure());
    } on Exception {
      // El nativo no contestó: se queda como estaba.
    }
    if (_disposed) return;
    _measuring = false;
    _reading = now ?? _reading;
    notifyListeners();
  }

  PreflightCheck check({required bool hd, required bool canLower}) => _measuring
      ? const PreflightCheck('Internet', 'midiendo la subida…', CheckState.note)
      : _reading?.check(hd: hd, canLower: canLower) ??
            const PreflightCheck('Internet', 'sin medir', CheckState.note);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// iOS no dice aquí si está cargando: por eso solo es un problema cuando queda muy poca.
PreflightCheck batteryCheck(double level) {
  final String percent = '${(level * 100).round()} %';
  return switch (level) {
    >= batteryForMatch => PreflightCheck('Batería', percent, CheckState.ok),
    >= batteryLow => PreflightCheck('Batería', '$percent · sin cargador no llega al final', CheckState.note),
    _ => PreflightCheck('Batería', '$percent · ponle un cargador ya', CheckState.bad),
  };
}

/// `null` si el servidor no dice qué canales tiene.
PreflightCheck? channelsCheck(List<RelayChannel> channels) {
  if (channels.isEmpty) return null;
  for (final RelayChannel c in channels) {
    if (c.health == RelayHealth.failing) return PreflightCheck('Canales', '${c.title}: ${c.text}', CheckState.bad);
  }
  final List<String> names = <String>[for (final RelayChannel c in channels) c.title];
  final String last = names.removeLast();
  return PreflightCheck('Canales', names.isEmpty ? last : '${names.join(', ')} y $last', CheckState.ok);
}
