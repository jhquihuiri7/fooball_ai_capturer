/// Iniciar sesión, crear la cuenta o recuperar la contraseña, en una sola pantalla.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:football_ai_capture/src/about/about_page.dart';
import 'package:football_ai_capture/src/account/account_service.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_mark.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

enum LoginMode {
  signIn('Entra a Zero', 'Entrar'),
  register('Crea tu cuenta', 'Crear cuenta'),
  reset('Recupera tu contraseña', 'Enviar enlace');

  const LoginMode(this.title, this.action);
  final String title;
  final String action;
}

/// Lo justo para no gastar una llamada en un correo a medias; quien decide es Firebase.
final RegExp _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

class LoginPage extends StatefulWidget {
  const LoginPage({required this.account, required this.onSkip, super.key});

  final AccountService account;
  final VoidCallback onSkip;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _emailText = TextEditingController();
  final TextEditingController _passwordText = TextEditingController();
  LoginMode _mode = LoginMode.signIn;
  bool _busy = false;
  bool _hidden = true;
  String? _error;
  String? _notice;

  /// Los términos ya se pueden leer: antes no se le pide a nadie que los acepte.
  bool _published = false;

  @override
  void initState() {
    super.initState();
    _findTerms();
  }

  Future<void> _findTerms() async {
    final bool published = (await readAbout()).site.isNotEmpty;
    if (mounted) setState(() => _published = published);
  }

  @override
  void dispose() {
    _emailText.dispose();
    _passwordText.dispose();
    super.dispose();
  }

  void _show(LoginMode mode) => setState(() {
    _mode = mode;
    _error = null;
    _notice = null;
    _passwordText.clear();
  });

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    String? error;
    try {
      await action();
    } on AccountFailure catch (e) {
      error = e.kind.message;
    }
    // Al entrar, la pantalla de detrás ya sustituyó a esta.
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error == null || error.isEmpty ? null : error;
      _notice = error == null ? done : null;
    });
  }

  void _submit() {
    final String email = _emailText.text.trim();
    // Sin recortar: un espacio puede ser parte de la contraseña.
    final String password = _passwordText.text;
    String? problem;
    if (!_email.hasMatch(email)) {
      problem = AccountFailureKind.badEmail.message;
    } else if (_mode == LoginMode.signIn && password.isEmpty) {
      problem = 'Escribe tu contraseña.';
    } else if (_mode == LoginMode.register && password.length < accountPasswordMinChars) {
      problem = 'La contraseña necesita al menos $accountPasswordMinChars caracteres.';
    }
    if (problem != null) {
      setState(() {
        _error = problem;
        _notice = null;
      });
      return;
    }
    _run(
      () async {
        switch (_mode) {
          case LoginMode.signIn:
            await widget.account.signIn(email: email, password: password);
            TextInput.finishAutofillContext();
          case LoginMode.register:
            await widget.account.register(email: email, password: password);
            TextInput.finishAutofillContext();
          case LoginMode.reset:
            await widget.account.sendPasswordReset(email);
        }
      },
      done: _mode == LoginMode.reset
          ? 'Si hay una cuenta con ese correo, te llegará un enlace. Mira también en no deseados.'
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool reset = _mode == LoginMode.reset;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(horizontal: ZeroMetrics.gutter, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Align(alignment: Alignment.centerLeft, child: ZeroLockup(diameter: 30)),
                    const SizedBox(height: 34),
                    Text(
                      _mode.title,
                      style: ZeroType.archivo(
                        size: 30,
                        weight: FontWeight.w600,
                        color: ZeroColors.ink,
                        letterSpacing: -1.05,
                        height: 1.08,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (!reset) ...<Widget>[
                      _ProviderButton(
                        label: 'Continuar con Apple',
                        logo: const Icon(Icons.apple, color: ZeroColors.onAccent, size: 24),
                        onTap: _busy ? null : () => _run(widget.account.signInWithApple),
                      ),
                      const SizedBox(height: 10),
                      _ProviderButton(
                        label: 'Continuar con Google',
                        // El logotipo oficial, del paquete GoogleSignIn-iOS: ni se recolorea ni se
                        // redibuja (docs/CUENTAS.md).
                        logo: Image.asset('assets/brand/google.png', width: 18, height: 18),
                        onTap: _busy ? null : () => _run(widget.account.signInWithGoogle),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        'O CON TU CORREO',
                        textAlign: TextAlign.center,
                        style: ZeroType.sectionLabel(ZeroColors.inkTertiary),
                      ),
                      const SizedBox(height: 16),
                    ],
                    AccountField(
                      key: const Key('correo'),
                      controller: _emailText,
                      label: 'Correo',
                      enabled: !_busy,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const <String>[AutofillHints.username, AutofillHints.email],
                      onSubmitted: reset ? _submit : null,
                    ),
                    if (!reset) ...<Widget>[
                      const SizedBox(height: 10),
                      AccountField(
                        key: const Key('clave'),
                        controller: _passwordText,
                        label: 'Contraseña',
                        enabled: !_busy,
                        obscure: _hidden,
                        onToggleObscure: () => setState(() => _hidden = !_hidden),
                        autofillHints: <String>[
                          _mode == LoginMode.register ? AutofillHints.newPassword : AutofillHints.password,
                        ],
                        onSubmitted: _submit,
                      ),
                    ],
                    if (_error ?? _notice case final String text) ...<Widget>[
                      const SizedBox(height: 14),
                      AccountMessage(text, bad: _error != null),
                    ],
                    const SizedBox(height: 18),
                    ZeroButton.primary(
                      label: _busy ? 'Un momento…' : _mode.action,
                      onPressed: _busy ? null : _submit,
                      height: ZeroMetrics.primaryHeight,
                    ),
                    const SizedBox(height: 10),
                    if (_mode == LoginMode.signIn) ...<Widget>[
                      _Link('Crear cuenta', _busy ? null : () => _show(LoginMode.register)),
                      _Link('Olvidé mi contraseña', _busy ? null : () => _show(LoginMode.reset)),
                    ] else
                      _Link('Ya tengo cuenta', _busy ? null : () => _show(LoginMode.signIn)),
                    _Link('Continuar sin cuenta', _busy ? null : widget.onSkip, quiet: true),
                    Text(
                      <String>[
                        'Sin cuenta solo se graba en este iPhone.',
                        if (_published) 'Al entrar aceptas los términos y la política de privacidad.',
                      ].join('\n'),
                      textAlign: TextAlign.center,
                      style: ZeroType.plex(size: 13, weight: FontWeight.w400, color: ZeroColors.inkTertiary),
                    ),
                    _Link(aboutLabel, _busy ? null : () => AboutPage.open(context), quiet: true),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un campo de texto de la cuenta. Lo usan esta pantalla y el diálogo de borrarla.
class AccountField extends StatelessWidget {
  const AccountField({
    required this.controller,
    required this.label,
    this.enabled = true,
    this.obscure = false,
    this.onToggleObscure,
    this.keyboardType,
    this.autofillHints,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final bool obscure;
  final VoidCallback? onToggleObscure;
  final TextInputType? keyboardType;
  final List<String>? autofillHints;

  /// `null` pasa al campo siguiente.
  final VoidCallback? onSubmitted;

  static OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(ZeroMetrics.fieldRadius),
    borderSide: BorderSide(color: color),
  );

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      enabled: enabled,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: keyboardType,
      autofillHints: autofillHints,
      textInputAction: onSubmitted == null ? TextInputAction.next : TextInputAction.done,
      onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
      style: ZeroType.plex(size: 16, weight: FontWeight.w500, color: ZeroColors.ink),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: ZeroType.plex(size: 15, weight: FontWeight.w400, color: ZeroColors.inkTertiary),
        filled: true,
        fillColor: ZeroColors.well,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: _border(ZeroColors.outlineSoft),
        enabledBorder: _border(ZeroColors.outlineSoft),
        disabledBorder: _border(ZeroColors.border),
        focusedBorder: _border(ZeroColors.accent),
        suffixIcon: onToggleObscure == null
            ? null
            : IconButton(
                onPressed: onToggleObscure,
                tooltip: obscure ? 'Ver la contraseña' : 'Ocultar la contraseña',
                icon: Icon(
                  obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: ZeroColors.inkTertiary,
                ),
              ),
      ),
    );
  }
}

class AccountMessage extends StatelessWidget {
  const AccountMessage(this.text, {required this.bad, super.key});

  final String text;
  final bool bad;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          color: bad ? ZeroColors.dangerCard : ZeroColors.accentChip,
          border: Border.all(color: bad ? ZeroColors.dangerCardBorder : ZeroColors.accentChipBorder),
          borderRadius: BorderRadius.circular(ZeroMetrics.fieldRadius),
        ),
        child: Text(
          text,
          style: ZeroType.plex(
            size: 14,
            weight: FontWeight.w500,
            color: bad ? ZeroColors.alarm : ZeroColors.accentLight,
            height: 1.4,
          ),
        ),
      ),
    );
  }
}

/// Apple y Google con el mismo tamaño y peso: Apple pide que el suyo no quede por debajo.
class _ProviderButton extends StatelessWidget {
  const _ProviderButton({required this.label, required this.onTap, required this.logo});

  final String label;
  final Widget logo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    const Color ink = ZeroColors.onAccent;
    return Semantics(
      button: true,
      enabled: enabled,
      child: ZeroTappable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        decoration: BoxDecoration(
          color: enabled ? ZeroColors.white : ZeroColors.inactive,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: ZeroMetrics.pillHeight),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              ExcludeSemantics(child: SizedBox(width: 24, child: Center(child: logo))),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: ZeroType.plex(size: 16, weight: FontWeight.w600, color: ink, height: 1.2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.onTap, {this.quiet = false});

  final String label;
  final VoidCallback? onTap;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(minimumSize: const Size.fromHeight(ZeroMetrics.segmentHeight)),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: ZeroType.plex(
          size: 15,
          weight: FontWeight.w500,
          color: quiet || onTap == null ? ZeroColors.inkTertiary : ZeroColors.ink,
        ),
      ),
    );
  }
}
