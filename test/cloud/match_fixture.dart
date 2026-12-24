import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/event_kind.dart';

import 'fake_zero_cloud.dart';

/// La hora a la que [accesoBueno] todavía vale.
const int ahoraDelAcceso = 1800000000;

/// Un QR Soporte de verdad, el del soporte `rig-01`.
String accesoBueno() {
  final File casos = File('ios/ZeroKit/Tests/RigCoreTests/Fixtures/vps_pairing_cases.json');
  final Map<String, Object?> doc = jsonDecode(casos.readAsStringSync()) as Map<String, Object?>;
  return (doc['cases']! as List<Object?>)
          .cast<Map<String, Object?>>()
          .firstWhere((Map<String, Object?> c) => c['name'] == 'del_vps')['qr']!
      as String;
}

/// La transmisión a la que da acceso [accesoBueno].
Broadcast partido(BroadcastState state, {int cameras = 1, BroadcastServer server = BroadcastServer.ok}) => Broadcast(
  id: 'rig-01',
  plan: BroadcastPlan(title: 'Final', kind: EventKind.football, cameras: cameras, channels: const <String>['y1']),
  state: state,
  server: server,
);

/// Uno que se está guardando, uno que se puede bajar, uno que ya no y uno que nunca salió al aire.
List<Broadcast> partidosHechos() {
  Broadcast uno(String id, String title, BroadcastState state, {int? day, String? why, MatchRecording? recording}) =>
      Broadcast(
        id: id,
        plan: BroadcastPlan(title: title, kind: EventKind.football, cameras: 1, channels: const <String>[]),
        state: state,
        liveAt: day == null ? null : DateTime(2026, 12, day, 16),
        closedBy: why,
        recording: recording,
      );
  return <Broadcast>[
    uno('d', 'Final', BroadcastState.ending, day: 24),
    uno(
      'c',
      'Semifinal',
      BroadcastState.ended,
      day: 23,
      why: 'hours',
      recording: MatchRecording(bytes: 8513888647, until: DateTime(2026, 12, 30, 19)),
    ),
    uno('b', 'Cuartos', BroadcastState.ended, day: 12),
    uno('a', 'Prueba que se canceló', BroadcastState.ended),
  ];
}

/// Con YouTube al día y un TikTok con la clave de ayer.
FakeZeroCloud nubeConCanales(List<Broadcast> matches) => FakeZeroCloud(<Org>[FakeZeroCloud.liga])
  ..matches = matches.toList()
  ..accessText = accesoBueno()
  ..connected = <Channel>[
    for (final (String id, ChannelPlatform platform, int days) in const <(String, ChannelPlatform, int)>[
      ('y1', ChannelPlatform.youtube, 9),
      ('t1', ChannelPlatform.tiktok, 1),
    ])
      Channel(
        id: id,
        platform: platform,
        name: 'Mi ${platform.label}',
        host: 'x',
        keySince: DateTime.now().subtract(Duration(days: days)),
      ),
  ];

/// Lo que la app copia, según va pasando.
List<String> portapapeles(WidgetTester tester) {
  final List<String> copiados = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
    if (call.method == 'Clipboard.setData') copiados.add((call.arguments as Map<Object?, Object?>)['text']! as String);
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return copiados;
}

void lienzo(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size * 3
    ..devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

/// Un toque, sin esperar a que se quede quieto: mientras se prepara hay una barra que no para.
Future<void> tocar(WidgetTester tester, String texto) async {
  // Tras escribir, la página vuelve sola al campo, y mientras se mueve no atiende toques.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.ensureVisible(find.text(texto));
  await tester.pump();
  await tester.tap(find.text(texto));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}
