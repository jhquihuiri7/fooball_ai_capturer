/// La cuenta de quien usa la app, sin saber de Firebase.
///
/// Las pantallas hablan con [AccountService]; quien habla con Firebase es
/// `firebase_account_service.dart`. Así las pruebas no necesitan red ni proyecto.
library;

import 'package:flutter/foundation.dart';

/// Con qué entró. Decide cómo se le pide confirmar antes de borrar la cuenta.
enum AccountProvider {
  password('Correo y contraseña'),
  google('Google'),
  apple('Apple');

  const AccountProvider(this.label);
  final String label;
}

@immutable
class AccountUser {
  const AccountUser({required this.id, required this.provider, this.email, this.name});

  final String id;
  final AccountProvider provider;

  /// Con Apple puede ser una dirección oculta de Apple, o faltar.
  final String? email;
  final String? name;
}

/// Lo que puede salir mal, ya en palabras de quien lo lee.
enum AccountFailureKind {
  /// Cerró el diálogo de Google o Apple. No es un error: no se enseña nada.
  cancelled(''),
  network('No hay conexión. Revisa internet y vuelve a intentarlo.'),
  wrongCredentials('El correo o la contraseña no son correctos.'),
  emailInUse('Ya hay una cuenta con ese correo. Inicia sesión.'),
  otherProvider('Ese correo ya entró de otra forma. Usa la misma que la primera vez.'),
  weakPassword('Esa contraseña es muy fácil. Prueba con una más larga.'),
  badEmail('Revisa el correo: no parece completo.'),
  tooMany('Demasiados intentos. Espera unos minutos.'),
  disabled('Esta cuenta está desactivada.'),
  unknown('No se pudo completar. Vuelve a intentarlo.');

  const AccountFailureKind(this.message);
  final String message;
}

class AccountFailure implements Exception {
  const AccountFailure(this.kind);
  final AccountFailureKind kind;

  @override
  String toString() => 'AccountFailure(${kind.name})';
}

/// Todos los métodos lanzan [AccountFailure], y ninguna otra cosa por su cuenta.
abstract interface class AccountService {
  /// Quién está dentro; `null` si nadie. La sesión sobrevive a cerrar la app y no pide red.
  ValueListenable<AccountUser?> get user;

  Future<void> signIn({required String email, required String password});
  Future<void> register({required String email, required String password});

  /// Manda el correo para cambiar la contraseña. No dice si la cuenta existe.
  Future<void> sendPasswordReset(String email);

  Future<void> signInWithGoogle();
  Future<void> signInWithApple();
  Future<void> signOut();

  /// El permiso con el que Zero Nube sabe quién llama. Se renueva solo; con [fresh], ahora.
  Future<String> idToken({bool fresh = false});

  /// Manda otra vez el correo para confirmar la dirección.
  Future<void> sendEmailVerification();

  /// Borra la cuenta para siempre, tras volver a comprobar quién es. [password] solo hace
  /// falta con [AccountProvider.password]. [before] va entre lo uno y lo otro: si falla, la cuenta
  /// se queda como estaba y se lanza lo que él lance.
  Future<void> delete({String? password, Future<void> Function()? before});
}
