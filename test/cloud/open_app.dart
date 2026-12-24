import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/main.dart';
import 'package:football_ai_capture/src/account/start_gate.dart';
import 'package:football_ai_capture/src/constants.dart';

import '../account/fake_account_service.dart';
import '../fake_capture_api.dart';
import 'fake_zero_cloud.dart';

FakeAccountService conAna() => FakeAccountService(signedIn: FakeAccountService.ana);

/// La app entera, con una cuenta y una nube de mentira.
Future<void> abrirApp(
  WidgetTester tester,
  FakeAccountService account,
  FakeZeroCloud cloud, {
  Size size = const Size(402, 874),
}) async {
  tester.view
    ..physicalSize = size * 3
    ..devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    CaptureApp(
      api: FakeCaptureApi(),
      start: (Widget home) => StartGate(openAccount: () async => account, openCloud: (_) async => cloud, child: home),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(onboardingTurn);
  await tester.pumpAndSettle();
}
