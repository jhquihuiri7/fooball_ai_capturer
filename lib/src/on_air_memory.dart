/// Lo que se estaba transmitiendo, para volver con un toque si la app se cierra a mitad de partido
/// (A-06).
///
/// Se guarda al emitir y se borra al parar. Si al abrir la app sigue ahí, es que no llegó a parar:
/// falló, se apagó el iPhone o alguien la quitó. El marcador y el reloj no van aquí: los guarda el
/// partido (`match.json`).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:football_ai_capture/src/cloud/zero_cloud.dart' show Org;
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/event_kind.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/generated/rig_api.g.dart';

@immutable
class OnAirMemory {
  const OnAirMemory({
    required this.kind,
    required this.role,
    required this.linkMode,
    required this.resolution,
    required this.zoom,
    required this.directs,
    required this.saveVideo,
    required this.rigId,
    required this.inCloud,
    required this.since,
    this.org,
  });

  final EventKind kind;
  final CameraRole role;
  final LinkMode linkMode;
  final ProgramResolution resolution;
  final double zoom;

  /// Emitía él. El otro iPhone solo pone su cámara, y arranca cuando el que dirige se lo pide.
  final bool directs;
  final bool saveVideo;

  /// A qué servidor: el `rig_id` del acceso guardado, o vacío sin ninguno. Si al volver es otro, ese
  /// partido ya no es este.
  final String rigId;

  /// Es una transmisión de Zero Nube, y no un QR Soporte.
  final bool inCloud;

  /// La organización que transmitía: su marca y su carpeta. Nada, sin cuenta.
  final Org? org;
  final DateTime since;

  static const String key = 'on_air';

  Future<void> save() => _write((SharedPreferences p) => p.setString(key, jsonEncode(_toJson())));

  static Future<void> forget() => _write((SharedPreferences p) => p.remove(key));

  /// La última, si no es vieja.
  static Future<OnAirMemory?> load(DateTime now) async {
    try {
      final String? text = (await SharedPreferences.getInstance()).getString(key);
      final OnAirMemory? last = text == null ? null : _fromJson(jsonDecode(text));
      return last == null || now.difference(last.since) > onAirMemoryLife ? null : last;
    } on Exception {
      return null;
    }
  }

  static Future<void> _write(Future<void> Function(SharedPreferences) change) async {
    try {
      await change(await SharedPreferences.getInstance());
    } on Exception {
      // Sin guardarlo, al volver se abre como siempre.
    }
  }

  Map<String, Object?> _toJson() => <String, Object?>{
    'kind': kind.wire,
    'role': role.name,
    'link': linkMode.name,
    'resolution': resolution.name,
    'zoom': zoom,
    'directs': directs,
    'save': saveVideo,
    'rig': rigId,
    'cloud': inCloud,
    if (org case final Org o) 'org': o.toJson(),
    'since': since.millisecondsSinceEpoch,
  };

  static OnAirMemory? _fromJson(Object? json) => switch (json) {
    {
      'role': final String role,
      'link': final String link,
      'resolution': final String resolution,
      'zoom': final num zoom,
      'directs': final bool directs,
      'save': final bool saveVideo,
      'rig': final String rigId,
      'cloud': final bool inCloud,
      'since': final int since,
    } =>
      OnAirMemory(
        kind: EventKind.fromWire(json['kind']),
        role: CameraRole.values.asNameMap()[role] ?? CameraRole.left,
        linkMode: LinkMode.values.asNameMap()[link] ?? LinkMode.single,
        resolution: ProgramResolution.values.asNameMap()[resolution] ?? ProgramResolution.p1080,
        zoom: zoom.toDouble(),
        directs: directs,
        saveVideo: saveVideo,
        rigId: rigId,
        inCloud: inCloud,
        org: json['org'] == null ? null : Org.fromJson(json['org']),
        since: DateTime.fromMillisecondsSinceEpoch(since),
      ),
    _ => null,
  };
}
