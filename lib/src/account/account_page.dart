/// Tu cuenta: quién eres, cerrar sesión y borrarla (Apple exige poder borrarla desde la app).
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/account_service.dart';
import 'package:football_ai_capture/src/account/login_page.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({required this.account, super.key});

  final AccountService account;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  // La de cuando se abrió: al salir, la de verdad pasa a `null` antes de cerrarse esto.
  late final AccountUser? _user = widget.account.user.value;
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } on AccountFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.kind.message.isEmpty ? null : e.kind.message;
      });
    }
  }

  Future<void> _delete() async {
    final bool asks = _user?.provider == AccountProvider.password;
    final String? password = await showDialog<String>(
      context: context,
      builder: (_) => _DeleteDialog(asksPassword: asks),
    );
    if (password == null || !mounted) return;
    await _run(() => widget.account.delete(password: asks ? password : null));
  }

  @override
  Widget build(BuildContext context) {
    final AccountUser? user = _user;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ZeroColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Tu cuenta',
          style: ZeroType.archivo(size: 20, weight: FontWeight.w600, color: ZeroColors.ink),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(ZeroMetrics.gutter),
          children: <Widget>[
            ZeroCard(
              padding: ZeroMetrics.dataCardPadding,
              child: Column(
                children: <Widget>[
                  if (user?.name case final String name when name.isNotEmpty) ZeroDataRow('Nombre', name),
                  ZeroDataRow('Correo', user?.email ?? 'Sin correo'),
                  ZeroDataRow('Entras con', user?.provider.label ?? '—'),
                ],
              ),
            ),
            if (_error case final String error) ...<Widget>[
              const SizedBox(height: ZeroMetrics.cardGap),
              AccountMessage(error, bad: true),
            ],
            const SizedBox(height: 20),
            ZeroButton.secondary(
              label: _busy ? 'Un momento…' : 'Cerrar sesión',
              onPressed: _busy ? null : () => _run(widget.account.signOut),
            ),
            const SizedBox(height: 10),
            ZeroButton.secondary(
              label: 'Borrar cuenta',
              foreground: ZeroColors.alarm,
              onPressed: _busy ? null : _delete,
            ),
          ],
        ),
      ),
    );
  }
}

/// Devuelve la contraseña escrita (vacía si no hace falta), o `null` si se echa atrás.
class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog({required this.asksPassword});

  final bool asksPassword;

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  final TextEditingController _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('¿Borrar tu cuenta?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            widget.asksPassword
                ? 'No se puede deshacer. Escribe tu contraseña para confirmar.'
                : 'No se puede deshacer. Te pediremos entrar una vez más para confirmar.',
          ),
          if (widget.asksPassword) ...<Widget>[
            const SizedBox(height: 16),
            AccountField(
              controller: _password,
              label: 'Contraseña',
              obscure: true,
              autofillHints: const <String>[AutofillHints.password],
              onSubmitted: () => FocusScope.of(context).unfocus(),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_password.text),
          style: TextButton.styleFrom(foregroundColor: ZeroColors.alarm),
          child: const Text('Borrar para siempre'),
        ),
      ],
    );
  }
}
