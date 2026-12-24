/// Volver a la emisión si la app se cerró a mitad de partido (A-06).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/capture_page.dart';
import 'package:football_ai_capture/src/capture_session.dart';
import 'package:football_ai_capture/src/event_kind.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/generated/rig_api.g.dart';
import 'package:football_ai_capture/src/on_air_memory.dart';
import 'package:football_ai_capture/src/resume_gate.dart';
import 'package:football_ai_capture/src/theme/zero_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud/match_fixture.dart';
import 'fake_capture_api.dart';
import 'fake_rig_api.dart';
import 'zero_fonts.dart';

void main() {
  setUpAll(loadZeroFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  late List<OnAirMemory> vueltas;

  OnAirMemory emitia({bool directs = true, String rigId = 'rig-01'}) => OnAirMemory(
    kind: EventKind.football,
    role: CameraRole.left,
    linkMode: LinkMode.single,
    resolution: ProgramResolution.p1080,
    zoom: 1,
    directs: directs,
    saveVideo: false,
    rigId: rigId,
    inCloud: false,
    since: DateTime.now().subtract(const Duration(minutes: 12, seconds: 5)),
  );

  /// La app se abre con el acceso de `rig-01` en el Keychain.
  Future<void> abrir(WidgetTester tester) async {
    lienzo(tester, const Size(320, 568));
    vueltas = <OnAirMemory>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: zeroTheme(),
        home: ResumeGate(
          api: FakeCaptureApi()..vpsPairing = accesoBueno(),
          openCamera: vueltas.add,
          child: const Scaffold(body: Text('inicio')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<bool> guardada() async => await OnAirMemory.load(DateTime.now()) != null;

  testWidgets('si se cerró emitiendo, vuelve con un toque', (WidgetTester tester) async {
    await emitia().save();
    await abrir(tester);
    expect(find.textContaining('Empezaste hace 12 min'), findsOneWidget);
    await tester.tap(find.text('Volver al aire'));
    await tester.pumpAndSettle();
    expect(vueltas.single.rigId, 'rig-01');
    expect(await guardada(), isTrue, reason: 'si se cierra otra vez antes de salir al aire, se vuelve a ofrecer');
  });

  testWidgets('«Ahora no» no vuelve a preguntar', (WidgetTester tester) async {
    await emitia().save();
    await abrir(tester);
    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();
    expect(vueltas, isEmpty);
    expect(await guardada(), isFalse);
  });

  testWidgets('si ahora hay otro partido preparado, no se ofrece el de antes', (WidgetTester tester) async {
    await emitia(rigId: 'otro-partido').save();
    await abrir(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(await guardada(), isFalse);
  });

  testWidgets('el segundo iPhone vuelve a la cámara, y espera al que dirige', (WidgetTester tester) async {
    // Su acceso es prestado: al cerrarse la app ya no está.
    await emitia(directs: false, rigId: 'el-del-otro').save();
    await abrir(tester);
    await tester.tap(find.text('Volver a la cámara'));
    await tester.pumpAndSettle();
    expect(vueltas.single.directs, isFalse);
  });

  testWidgets('sin nada pendiente abre como siempre', (WidgetTester tester) async {
    await abrir(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('inicio'), findsOneWidget);
  });

  testWidgets('la cámara lo apunta al emitir y lo borra al parar', (WidgetTester tester) async {
    lienzo(tester, const Size(402, 874));
    // La página lee el acceso por el canal de verdad, y sin nadie al otro lado la respuesta no llega.
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      const BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.football_ai_capture.CaptureHostApi.loadVpsPairing',
        CaptureHostApi.pigeonChannelCodec,
      ),
      (_) async => <Object?>[accesoBueno()],
    );
    final CaptureSession session = CaptureSession(
      role: CameraRole.right,
      api: FakeCaptureApi(),
      rigApi: FakeRigApi(),
      linkMode: LinkMode.single,
      resolution: ProgramResolution.p720,
    );
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: CapturePage(role: CameraRole.right, session: session))),
    );
    await tester.pump();
    expect(await guardada(), isFalse);
    await session.toggleRecording();
    await tester.pump();
    final OnAirMemory apuntado = (await OnAirMemory.load(DateTime.now()))!;
    expect((apuntado.role, apuntado.linkMode), (CameraRole.right, LinkMode.single));
    expect((apuntado.resolution, apuntado.directs), (ProgramResolution.p720, true));
    expect(apuntado.rigId, 'rig-01');
    await session.toggleRecording();
    await tester.pump();
    expect(await guardada(), isFalse);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });
}
