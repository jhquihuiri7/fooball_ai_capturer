/// Lo que va antes de «¿Qué vas a transmitir?»: iniciar sesión.
///
/// Nunca deja a nadie sin transmitir. Sin configuración, sin respuesta de Firebase o con
/// «Continuar sin cuenta», se pasa a la app; y si la sesión se cierra a mitad de partido,
/// lo que cambia es la primera pantalla, no la de captura que está abierta encima.
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:football_ai_capture/src/account/account_page.dart';
import 'package:football_ai_capture/src/account/account_service.dart';
import 'package:football_ai_capture/src/account/login_page.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/theme/zero_mark.dart';

/// Quien eligió seguir sin cuenta no vuelve a ver la pantalla en cada arranque.
const String accountSkippedKey = 'account.skipped';

/// Deja a la primera pantalla abrir la cuenta. Fuera de un [StartGate] no hay ninguno.
class AccountScope extends InheritedWidget {
  const AccountScope({required this.open, required super.child, super.key});

  final VoidCallback open;

  static AccountScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountScope>();

  @override
  bool updateShouldNotify(AccountScope oldWidget) => false;
}

class StartGate extends StatefulWidget {
  const StartGate({required this.openAccount, required this.child, super.key});

  final Future<AccountService?> Function() openAccount;
  final Widget child;

  @override
  State<StartGate> createState() => _StartGateState();
}

class _StartGateState extends State<StartGate> {
  bool _loading = true;
  bool _skipped = false;
  AccountService? _account;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    bool skipped = false;
    AccountService? account;
    try {
      skipped = (await SharedPreferences.getInstance()).getBool(accountSkippedKey) ?? false;
      account = await widget.openAccount().timeout(accountOpenTimeout);
    } catch (e) {
      debugPrint('[cuentas] sin cuentas en este arranque: ${e.runtimeType}');
    }
    if (!mounted) return;
    account?.user.addListener(_changed);
    setState(() {
      _loading = false;
      _skipped = skipped;
      _account = account;
    });
  }

  @override
  void dispose() {
    _account?.user.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _setSkipped(bool value) async {
    setState(() => _skipped = value);
    try {
      await (await SharedPreferences.getInstance()).setBool(accountSkippedKey, value);
    } on Exception catch (_) {
      // Se volverá a preguntar en el próximo arranque.
    }
  }

  void _open() {
    final AccountService? account = _account;
    if (account == null) return;
    if (account.user.value == null) {
      _setSkipped(false);
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AccountPage(account: account)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AccountService? account = _account;
    final Widget page;
    if (_loading) {
      page = const Scaffold(body: Center(child: ZeroMark(diameter: 56)));
    } else if (account == null) {
      page = widget.child;
    } else if (account.user.value == null && !_skipped) {
      page = LoginPage(account: account, onSkip: () => _setSkipped(true));
    } else {
      page = AccountScope(open: _open, child: widget.child);
    }
    return page;
  }
}
