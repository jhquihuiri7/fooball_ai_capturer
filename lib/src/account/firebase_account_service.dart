/// Las cuentas, en Firebase Authentication (proyecto `zero101`).
///
/// La configuración viene de Info.plist (`ZeroCuentas`), no del código: el repo es público.
/// Si falta, [FirebaseAccountService.open] devuelve `null` y la app va sin inicio de sesión.
library;

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'package:football_ai_capture/src/account/account_service.dart';

const MethodChannel _channel = MethodChannel('zero/cuentas');

/// La configuración de esta compilación, de Info.plist; `null` donde no hay cuentas.
Future<Map<String, String>?> readAccountConfig() async {
  try {
    return await _channel.invokeMapMethod<String, String>('config');
  } on MissingPluginException {
    return null; // Android, por ahora.
  }
}

/// Los códigos de Firebase que tienen algo útil que decir. El resto es [AccountFailureKind.unknown].
AccountFailureKind accountFailureFromCode(String code) => switch (code) {
  'canceled' || 'web-context-canceled' => AccountFailureKind.cancelled,
  'network-request-failed' => AccountFailureKind.network,
  'invalid-credential' ||
  'wrong-password' ||
  'user-not-found' ||
  'user-mismatch' => AccountFailureKind.wrongCredentials,
  'email-already-in-use' => AccountFailureKind.emailInUse,
  'account-exists-with-different-credential' => AccountFailureKind.otherProvider,
  'weak-password' || 'password-does-not-meet-requirements' => AccountFailureKind.weakPassword,
  'invalid-email' || 'missing-email' => AccountFailureKind.badEmail,
  'too-many-requests' => AccountFailureKind.tooMany,
  'user-disabled' => AccountFailureKind.disabled,
  _ => AccountFailureKind.unknown,
};

/// Lo que da el nativo, o `null` si esta compilación no trae configuración completa.
({FirebaseOptions options, String googleClientId})? accountConfigFrom(Map<String, String>? raw) {
  String? value(String key) {
    final String text = raw?[key]?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  final String? apiKey = value('apiKey');
  final String? appId = value('appId');
  final String? projectId = value('projectId');
  final String? senderId = value('senderId');
  final String? googleClientId = value('googleClientId');
  if (apiKey == null || appId == null || projectId == null || senderId == null || googleClientId == null) {
    return null;
  }
  return (
    options: FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: senderId,
      projectId: projectId,
      iosClientId: googleClientId,
    ),
    googleClientId: googleClientId,
  );
}

class FirebaseAccountService implements AccountService {
  FirebaseAccountService._(this._auth, this._googleClientId, User? first)
    : _user = ValueNotifier<AccountUser?>(_toUser(first)) {
    // Vive lo que vive la app: no se cancela.
    _auth.authStateChanges().listen(
      (User? user) => _user.value = _toUser(user),
      onError: (Object _) {},
    );
  }

  static Future<AccountService?> open() async {
    final ({FirebaseOptions options, String googleClientId})? config = accountConfigFrom(await readAccountConfig());
    if (config == null) return null;

    await Firebase.initializeApp(options: config.options);
    final FirebaseAuth auth = FirebaseAuth.instance;
    // El primer valor ya trae la sesión guardada en el Keychain, sin red.
    final User? first = await auth.authStateChanges().first;
    // El idioma de los correos: el de confirmar la dirección y el de la contraseña.
    unawaited(auth.setLanguageCode('es').catchError((Object _) {}));
    return FirebaseAccountService._(auth, config.googleClientId, first);
  }

  final FirebaseAuth _auth;
  final String _googleClientId;
  final ValueNotifier<AccountUser?> _user;

  /// `initialize` se llama una sola vez; si falla, el siguiente toque lo intenta de nuevo.
  Future<void>? _googleReady;

  @override
  ValueListenable<AccountUser?> get user => _user;

  static AccountUser? _toUser(User? user) {
    if (user == null) return null;
    final Set<String> ids = user.providerData.map((UserInfo i) => i.providerId).toSet();
    return AccountUser(
      id: user.uid,
      email: user.email,
      name: user.displayName,
      provider: ids.contains('password')
          ? AccountProvider.password
          : ids.contains('google.com')
          ? AccountProvider.google
          : AccountProvider.apple,
    );
  }

  Future<T> _run<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AccountFailure {
      rethrow;
    } on FirebaseException catch (e) {
      throw AccountFailure(accountFailureFromCode(e.code));
    } on GoogleSignInException catch (e) {
      throw AccountFailure(
        e.code == GoogleSignInExceptionCode.canceled ? AccountFailureKind.cancelled : AccountFailureKind.unknown,
      );
    } on PlatformException catch (e) {
      throw AccountFailure(accountFailureFromCode(e.code));
    } on Exception {
      throw const AccountFailure(AccountFailureKind.unknown);
    }
  }

  @override
  Future<void> signIn({required String email, required String password}) =>
      _run(() => _auth.signInWithEmailAndPassword(email: email, password: password));

  @override
  Future<void> register({required String email, required String password}) => _run(() async {
    final UserCredential made = await _auth.createUserWithEmailAndPassword(email: email, password: password);
    // La cuenta ya está hecha: si este correo no sale, no se deshace ni se avisa.
    unawaited(made.user?.sendEmailVerification().catchError((Object _) {}));
  });

  @override
  Future<void> sendPasswordReset(String email) => _run(() async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      // Decirlo serviría para averiguar quién tiene cuenta.
      if (e.code != 'user-not-found') rethrow;
    }
  });

  Future<OAuthCredential> _googleCredential() async {
    try {
      await (_googleReady ??= GoogleSignIn.instance.initialize(clientId: _googleClientId));
    } catch (_) {
      _googleReady = null;
      rethrow;
    }
    final GoogleSignInAccount account = await GoogleSignIn.instance.authenticate();
    return GoogleAuthProvider.credential(idToken: account.authentication.idToken);
  }

  static AppleAuthProvider get _apple => AppleAuthProvider()
    ..addScope('email')
    ..addScope('name');

  @override
  Future<void> signInWithGoogle() =>
      _run(() async => _auth.signInWithCredential(await _googleCredential()));

  @override
  Future<void> signInWithApple() => _run(() => _auth.signInWithProvider(_apple));

  @override
  Future<void> signOut() => _run(_auth.signOut);

  @override
  Future<String> idToken({bool fresh = false}) => _run(() async {
    final String? token = await _auth.currentUser?.getIdToken(fresh);
    return token ?? (throw const AccountFailure(AccountFailureKind.unknown));
  });

  @override
  Future<void> sendEmailVerification() => _run(() async => _auth.currentUser?.sendEmailVerification());

  @override
  Future<void> delete({String? password, Future<void> Function()? before}) async {
    final User? user = _auth.currentUser;
    if (user == null) return;
    final String? appleCode = await _run(() => _confirm(user, password));
    await before?.call();
    if (appleCode != null) {
      // Apple pide retirar también su permiso. Necesita la clave de Apple en Firebase
      // (docs/CUENTAS.md); sin ella falla, y la cuenta se borra igual.
      try {
        await _auth.revokeTokenWithAuthorizationCode(appleCode);
      } on Exception catch (e) {
        debugPrint('[cuentas] Apple no retiró el permiso: ${e.runtimeType}');
      }
    }
    await _run(user.delete);
  }

  /// Vuelve a comprobar quién es: Firebase no borra con una sesión vieja. Con Apple devuelve el
  /// código para retirarle el permiso.
  Future<String?> _confirm(User user, String? password) async {
    switch (_toUser(user)!.provider) {
      case AccountProvider.password:
        await user.reauthenticateWithCredential(
          EmailAuthProvider.credential(email: user.email ?? '', password: password ?? ''),
        );
      case AccountProvider.google:
        await user.reauthenticateWithCredential(await _googleCredential());
      case AccountProvider.apple:
        final UserCredential again = await user.reauthenticateWithProvider(_apple);
        return again.additionalUserInfo?.authorizationCode;
    }
    return null;
  }
}
