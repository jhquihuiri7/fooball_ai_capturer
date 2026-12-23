/// El inicio de sesión: que entre quien debe y que nunca deje a nadie sin transmitir.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/main.dart';
import 'package:football_ai_capture/src/account/account_service.dart';
import 'package:football_ai_capture/src/account/firebase_account_service.dart';
import 'package:football_ai_capture/src/account/start_gate.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_capture_api.dart';
import '../zero_fonts.dart';
import 'fake_account_service.dart';

const String inicio = '¿Qué vas a transmitir?';

void lienzo(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size * 3
    ..devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

Future<void> abrir(
  WidgetTester tester,
  Future<AccountService?> Function() open, {
  Size size = const Size(402, 874),
}) async {
  lienzo(tester, size);
  await tester.pumpWidget(
    CaptureApp(
      api: FakeCaptureApi(),
      start: (Widget home) => StartGate(openAccount: open, child: home),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(onboardingTurn);
}

void main() {
  setUpAll(loadZeroFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{onboardingSeenKey: true}));

  group('la puerta', () {
    testWidgets('sin configuración se abre la app, sin botón de cuenta', (WidgetTester tester) async {
      await abrir(tester, () async => null);
      expect(find.text(inicio), findsOneWidget);
      expect(find.byTooltip('Tu cuenta'), findsNothing);
    });

    testWidgets('si Firebase falla o no contesta, se abre la app', (WidgetTester tester) async {
      await abrir(tester, () async => throw StateError('sin Firebase'));
      expect(find.text(inicio), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await abrir(tester, () => Completer<AccountService?>().future);
      expect(find.text(inicio), findsNothing);
      await tester.pump(accountOpenTimeout);
      await tester.pump();
      await tester.pump(onboardingTurn);
      expect(find.text(inicio), findsOneWidget);
    });

    testWidgets('con sesión guardada va directo', (WidgetTester tester) async {
      final FakeAccountService account = FakeAccountService(signedIn: FakeAccountService.ana);
      await abrir(tester, () async => account);
      expect(find.text(inicio), findsOneWidget);
      expect(find.byTooltip('Tu cuenta'), findsOneWidget);
    });

    testWidgets('«Continuar sin cuenta» se recuerda, y se puede volver', (WidgetTester tester) async {
      final FakeAccountService account = FakeAccountService();
      await abrir(tester, () async => account);
      expect(find.text('Entra a Zero'), findsOneWidget);
      await tester.tap(find.text('Continuar sin cuenta'));
      await tester.pumpAndSettle();
      expect(find.text(inicio), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getBool(accountSkippedKey), isTrue);

      await tester.tap(find.byTooltip('Tu cuenta'));
      await tester.pumpAndSettle();
      expect(find.text('Entra a Zero'), findsOneWidget);
    });

    testWidgets('perder la sesión no cierra la pantalla que está abierta', (WidgetTester tester) async {
      final FakeAccountService account = FakeAccountService(signedIn: FakeAccountService.ana);
      await abrir(tester, () async => account);
      await tester.tap(find.text('FÚTBOL'));
      await tester.pumpAndSettle();
      account.user.value = null;
      await tester.pumpAndSettle();
      expect(find.text('IZQUIERDA'), findsOneWidget);
      expect(find.text('Entra a Zero'), findsNothing);
    });
  });

  group('la bienvenida', () {
    setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

    for (final Size size in const <Size>[Size(402, 874), Size(320, 568), Size(874, 402)]) {
      testWidgets('se recorre entera en ${size.width.toInt()}×${size.height.toInt()}', (WidgetTester tester) async {
        await abrir(tester, () async => FakeAccountService(), size: size);
        await tester.pump(onboardingIntro);
        await tester.pump();
        expect(find.text('Dos iPhone, toda la cancha'), findsOneWidget);
        for (int i = 0; i < 3; i++) {
          await tester.tap(find.text('Siguiente'));
          await tester.pump();
          await tester.pump(onboardingTurn);
          await tester.pump(onboardingTurn);
        }
        expect(find.text('En vivo, con marcador'), findsOneWidget);
        await tester.tap(find.text('Empezar'));
        await tester.pump();
        await tester.pump(onboardingTurn);
        await tester.pump(onboardingTurn);
        expect(find.text('Entra a Zero'), findsOneWidget);
        expect((await SharedPreferences.getInstance()).getBool(onboardingSeenKey), isTrue);
      });
    }

    testWidgets('se puede saltar, y sin cuentas lleva a transmitir', (WidgetTester tester) async {
      await abrir(tester, () async => null);
      await tester.pump(onboardingIntro);
      await tester.pump();
      await tester.tap(find.text('Saltar'));
      await tester.pumpAndSettle();
      expect(find.text(inicio), findsOneWidget);
    });

    testWidgets('con «Reducir movimiento» no se mueve nada', (WidgetTester tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await abrir(tester, () async => null);
      // Se cuelga si algo sigue animándose.
      await tester.pumpAndSettle();
      expect(find.text('Dos iPhone, toda la cancha'), findsOneWidget);
    });
  });

  group('entrar', () {
    testWidgets('con correo y contraseña', (WidgetTester tester) async {
      final FakeAccountService account = FakeAccountService();
      await abrir(tester, () async => account);
      await tester.enterText(find.byKey(const Key('correo')), ' ana@ejemplo.com ');
      await tester.enterText(find.byKey(const Key('clave')), 'x');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(account.calls, <String>['entrar ana@ejemplo.com']);
      expect(find.text(inicio), findsOneWidget);
    });

    testWidgets('lo incompleto se dice sin llamar a nadie', (WidgetTester tester) async {
      final FakeAccountService account = FakeAccountService();
      await abrir(tester, () async => account);
      await tester.tap(find.text('Entrar'));
      await tester.pump();
      expect(find.text(AccountFailureKind.badEmail.message), findsOneWidget);

      await tester.tap(find.text('Crear cuenta'));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('correo')), 'ana@ejemplo.com');
      await tester.enterText(find.byKey(const Key('clave')), 'corta');
      await tester.tap(find.text('Crear cuenta'));
      await tester.pump();
      expect(find.textContaining('al menos $accountPasswordMinChars'), findsOneWidget);
      expect(account.calls, isEmpty);
    });

    testWidgets('un fallo se lee; cancelar no enseña nada', (WidgetTester tester) async {
      final FakeAccountService account = FakeAccountService()..fail = AccountFailureKind.network;
      await abrir(tester, () async => account);
      await tester.tap(find.text('Continuar con Google'));
      await tester.pumpAndSettle();
      expect(find.text(AccountFailureKind.network.message), findsOneWidget);

      account.fail = AccountFailureKind.cancelled;
      await tester.tap(find.text('Continuar con Apple'));
      await tester.pumpAndSettle();
      expect(find.text(AccountFailureKind.network.message), findsNothing);
      expect(find.text('Entrar'), findsOneWidget);
      expect(account.calls, <String>['google', 'apple']);
    });

    testWidgets('recuperar la contraseña no dice si la cuenta existe', (WidgetTester tester) async {
      final FakeAccountService account = FakeAccountService();
      await abrir(tester, () async => account);
      await tester.tap(find.text('Olvidé mi contraseña'));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('correo')), 'ana@ejemplo.com');
      await tester.tap(find.text('Enviar enlace'));
      await tester.pumpAndSettle();
      expect(account.calls, <String>['recuperar ana@ejemplo.com']);
      expect(find.textContaining('Si hay una cuenta'), findsOneWidget);
    });

    for (final Size size in const <Size>[Size(320, 568), Size(874, 402)]) {
      testWidgets('cabe en ${size.width.toInt()}×${size.height.toInt()}', (WidgetTester tester) async {
        final FakeAccountService account = FakeAccountService();
        await abrir(tester, () async => account, size: size);
        await tester.ensureVisible(find.text('Continuar sin cuenta'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continuar sin cuenta'));
        await tester.pumpAndSettle();
        expect(find.text(inicio), findsOneWidget);
      });
    }
  });

  group('tu cuenta', () {
    Future<FakeAccountService> abrirCuenta(WidgetTester tester) async {
      final FakeAccountService account = FakeAccountService(signedIn: FakeAccountService.ana);
      await abrir(tester, () async => account);
      await tester.tap(find.byTooltip('Tu cuenta'));
      await tester.pumpAndSettle();
      expect(find.text('ana@ejemplo.com'), findsOneWidget);
      return account;
    }

    testWidgets('cerrar sesión vuelve al inicio de sesión', (WidgetTester tester) async {
      final FakeAccountService account = await abrirCuenta(tester);
      await tester.tap(find.text('Cerrar sesión'));
      await tester.pumpAndSettle();
      expect(account.calls, <String>['salir']);
      expect(find.text('Entra a Zero'), findsOneWidget);
    });

    testWidgets('borrar pide confirmar con la contraseña', (WidgetTester tester) async {
      final FakeAccountService account = await abrirCuenta(tester);
      await tester.tap(find.text('Borrar cuenta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(account.calls, isEmpty);

      await tester.tap(find.text('Borrar cuenta'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'secreta');
      await tester.tap(find.text('Borrar para siempre'));
      await tester.pumpAndSettle();
      expect(account.calls, <String>['borrar secreta']);
      expect(find.text('Entra a Zero'), findsOneWidget);
    });
  });

  group('Firebase', () {
    test('la configuración incompleta no cuenta', () {
      const Map<String, String> entera = <String, String>{
        'apiKey': 'a',
        'appId': 'b',
        'projectId': 'c',
        'senderId': 'd',
        'googleClientId': 'e',
      };
      expect(accountConfigFrom(entera)?.options.projectId, 'c');
      expect(accountConfigFrom(null), isNull);
      for (final String key in entera.keys) {
        expect(accountConfigFrom(<String, String>{...entera, key: ''}), isNull, reason: key);
      }
    });

    test('los códigos conocidos se traducen', () {
      expect(accountFailureFromCode('invalid-credential'), AccountFailureKind.wrongCredentials);
      expect(accountFailureFromCode('canceled'), AccountFailureKind.cancelled);
      expect(accountFailureFromCode('network-request-failed'), AccountFailureKind.network);
      expect(accountFailureFromCode('algo-nuevo'), AccountFailureKind.unknown);
    });
  });
}
