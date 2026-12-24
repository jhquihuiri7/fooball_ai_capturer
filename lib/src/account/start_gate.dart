/// Lo que va antes de «¿Qué vas a transmitir?»: la bienvenida, la primera vez, e iniciar sesión.
///
/// Nunca deja a nadie sin grabar. Sin configuración, sin respuesta de Firebase o con «Continuar
/// sin cuenta», se pasa a la app; y si la sesión se cierra a mitad de partido, lo que cambia es la
/// primera pantalla, no la de captura que está abierta encima. Para emitir por la nube sí hace
/// falta la cuenta (A-01): quien lo exige es Zero Nube, y el inicio lo dice.
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:football_ai_capture/src/account/account_page.dart';
import 'package:football_ai_capture/src/account/account_service.dart';
import 'package:football_ai_capture/src/account/login_page.dart';
import 'package:football_ai_capture/src/cloud/brand_shelf.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/onboarding/onboarding_page.dart';
import 'package:football_ai_capture/src/server/master_host.dart' show brandDirectory;
import 'package:football_ai_capture/src/theme/zero_mark.dart';

/// Quien eligió seguir sin cuenta no vuelve a ver la pantalla en cada arranque.
const String accountSkippedKey = 'account.skipped';

/// La bienvenida ya se vio, o se saltó.
const String onboardingSeenKey = 'onboarding.seen';

/// Deja a la primera pantalla abrir la cuenta. Fuera de un [StartGate] no hay ninguno.
class AccountScope extends InheritedWidget {
  const AccountScope({required this.open, required super.child, this.cloud, super.key});

  final VoidCallback open;

  /// La nube; `null` si esta compilación no habla con ninguna.
  final CloudSession? cloud;

  static AccountScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountScope>();

  @override
  bool updateShouldNotify(AccountScope oldWidget) => false;
}

class StartGate extends StatefulWidget {
  const StartGate({required this.openAccount, required this.child, this.openCloud, super.key});

  final Future<AccountService?> Function() openAccount;
  final Future<ZeroCloud?> Function(AccountService account)? openCloud;
  final Widget child;

  @override
  State<StartGate> createState() => _StartGateState();
}

class _StartGateState extends State<StartGate> {
  bool _loading = true;
  bool _welcome = false;
  bool _skipped = false;
  AccountService? _account;
  CloudSession? _cloud;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    bool skipped = false;
    bool welcome = false;
    AccountService? account;
    ZeroCloud? cloud;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      skipped = prefs.getBool(accountSkippedKey) ?? false;
      welcome = !(prefs.getBool(onboardingSeenKey) ?? false);
      account = await widget.openAccount().timeout(accountOpenTimeout);
      if (account != null) cloud = await widget.openCloud?.call(account);
    } catch (e) {
      debugPrint('[cuentas] sin cuentas en este arranque: ${e.runtimeType}');
    }
    if (!mounted) return;
    account?.user.addListener(_changed);
    setState(() {
      _loading = false;
      _skipped = skipped;
      _welcome = welcome;
      _account = account;
      _cloud = account == null || cloud == null ? null : CloudSession(account, cloud, shelf: BrandShelf(brandDirectory()));
    });
  }

  @override
  void dispose() {
    _account?.user.removeListener(_changed);
    _cloud?.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _setSkipped(bool value) {
    setState(() => _skipped = value);
    _remember(accountSkippedKey, value);
  }

  void _welcomed() {
    setState(() => _welcome = false);
    _remember(onboardingSeenKey, true);
  }

  Future<void> _remember(String key, bool value) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(key, value);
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
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => AccountPage(account: account, cloud: _cloud)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AccountService? account = _account;
    final Widget page;
    if (_loading) {
      page = const Scaffold(body: Center(child: ZeroMark(diameter: 56)));
    } else if (_welcome) {
      page = OnboardingPage(onDone: _welcomed);
    } else if (account == null) {
      page = widget.child;
    } else if (account.user.value == null && !_skipped) {
      page = LoginPage(account: account, onSkip: () => _setSkipped(true));
    } else {
      page = AccountScope(open: _open, cloud: _cloud, child: widget.child);
    }
    return AnimatedSwitcher(
      duration: onboardingTurn,
      child: KeyedSubtree(key: ValueKey<Type>(page.runtimeType), child: page),
    );
  }
}
