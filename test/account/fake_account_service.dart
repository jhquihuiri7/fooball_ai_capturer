import 'package:flutter/foundation.dart';
import 'package:football_ai_capture/src/account/account_service.dart';

/// Una cuenta sin Firebase: apunta lo que se le pide y falla cuando se le dice.
class FakeAccountService implements AccountService {
  FakeAccountService({AccountUser? signedIn}) : user = ValueNotifier<AccountUser?>(signedIn);

  @override
  final ValueNotifier<AccountUser?> user;
  final List<String> calls = <String>[];
  AccountFailureKind? fail;

  Future<void> _do(String call, {AccountUser? enter, bool leave = false}) async {
    calls.add(call);
    if (fail case final AccountFailureKind kind) throw AccountFailure(kind);
    if (enter != null) user.value = enter;
    if (leave) user.value = null;
  }

  static const AccountUser ana = AccountUser(id: '1', provider: AccountProvider.password, email: 'ana@ejemplo.com');

  @override
  Future<void> signIn({required String email, required String password}) => _do('entrar $email', enter: ana);
  @override
  Future<void> register({required String email, required String password}) => _do('crear $email', enter: ana);
  @override
  Future<void> sendPasswordReset(String email) => _do('recuperar $email');
  @override
  Future<void> signInWithGoogle() => _do('google', enter: ana);
  @override
  Future<void> signInWithApple() => _do('apple', enter: ana);
  @override
  Future<void> signOut() => _do('salir', leave: true);
  @override
  Future<String> idToken({bool fresh = false}) async => fresh ? 'nuevo' : 'permiso';
  @override
  Future<void> sendEmailVerification() => _do('confirmar correo');
  @override
  Future<void> delete({String? password, Future<void> Function()? before}) async {
    if (fail == null) await before?.call();
    await _do('borrar $password', leave: true);
  }
}
