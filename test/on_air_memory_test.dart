/// Lo que se recuerda de una emisión, y hasta cuándo.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/event_kind.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/generated/rig_api.g.dart';
import 'package:football_ai_capture/src/on_air_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final DateTime empezo = DateTime(2026, 12, 24, 16);
  final OnAirMemory final4 = OnAirMemory(
    kind: EventKind.volleyball,
    role: CameraRole.right,
    linkMode: LinkMode.aware,
    resolution: ProgramResolution.p720,
    zoom: 0.5,
    directs: true,
    saveVideo: true,
    rigId: 'rig-01',
    inCloud: true,
    org: const Org(id: 'a1', name: 'Liga', isOwner: false, brand: OrgBrand(primary: 0xFFE3141F, logo: 'aabbccdd')),
    since: empezo,
  );

  test('vuelve tal como estaba, y al parar se olvida', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await final4.save();
    final OnAirMemory leido = (await OnAirMemory.load(empezo.add(const Duration(hours: 1))))!;
    expect((leido.kind, leido.role, leido.linkMode), (EventKind.volleyball, CameraRole.right, LinkMode.aware));
    expect((leido.resolution, leido.zoom), (ProgramResolution.p720, 0.5));
    expect((leido.directs, leido.saveVideo, leido.inCloud), (true, true, true));
    expect((leido.rigId, leido.since), ('rig-01', empezo));
    expect(leido.org?.toJson(), final4.org?.toJson(), reason: 'vuelve con su marca, aunque no haya internet');
    await OnAirMemory.forget();
    expect(await OnAirMemory.load(empezo), isNull);
  });

  test('una de otro partido no cuenta, ni lo que no se entiende', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await final4.save();
    expect(await OnAirMemory.load(empezo.add(onAirMemoryLife)), isNotNull);
    expect(await OnAirMemory.load(empezo.add(onAirMemoryLife * 1.01)), isNull);
    for (final String raro in const <String>['{}', '[]', 'x']) {
      SharedPreferences.setMockInitialValues(<String, Object>{OnAirMemory.key: raro});
      expect(await OnAirMemory.load(empezo), isNull, reason: raro);
    }
  });
}
