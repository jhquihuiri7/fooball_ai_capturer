/// Tu organización: entrar con una invitación, crear la tuya y elegir con cuál trabajas.
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/account_service.dart';
import 'package:football_ai_capture/src/account/login_page.dart' show AccountField, AccountMessage;
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

class OrgPage extends StatefulWidget {
  const OrgPage({required this.session, super.key});

  final CloudSession session;

  @override
  State<OrgPage> createState() => _OrgPageState();
}

class _OrgPageState extends State<OrgPage> {
  final TextEditingController _text = TextEditingController();
  bool _creating = false;
  bool _busy = false;
  bool _mailMissing = false;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Hace algo en la nube y enseña por qué no se pudo, si no se pudo. Devuelve si salió bien.
  Future<bool> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _mailMissing = false;
      _error = null;
      _notice = null;
    });
    String? error;
    bool mailMissing = false;
    try {
      await action();
    } on CloudFailure catch (e) {
      error = e.message;
      mailMissing = e.code == 'email_not_verified';
    } on AccountFailure catch (e) {
      error = e.kind.message;
    }
    if (!mounted) return false;
    setState(() {
      _busy = false;
      _mailMissing = mailMissing;
      _error = error;
    });
    return error == null;
  }

  Future<void> _submit() async {
    final String text = _text.text.trim();
    if (text.isEmpty) {
      setState(() => _error = _creating ? 'Escribe el nombre.' : 'Pega el enlace que te mandaron.');
      return;
    }
    final CloudSession session = widget.session;
    final bool done = await _run(() => _creating ? session.createOrg(text) : session.acceptInvitation(text));
    if (done && mounted) Navigator.of(context).pop();
  }

  Future<void> _mailAgain() async {
    if (await _run(widget.session.account.sendEmailVerification)) {
      setState(() => _notice = 'Te lo enviamos. Abre el enlace del correo y vuelve a intentarlo aquí.');
    }
  }

  void _switch() => setState(() {
    _creating = !_creating;
    _mailMissing = false;
    _error = null;
    _notice = null;
    _text.clear();
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ZeroColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Tu organización',
          style: ZeroType.archivo(size: 20, weight: FontWeight.w600, color: ZeroColors.ink),
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.session,
          builder: (BuildContext context, Widget? _) => ListView(
            padding: const EdgeInsets.all(ZeroMetrics.gutter),
            children: <Widget>[
              if (widget.session.orgs.isNotEmpty) ...<Widget>[
                ZeroCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const ZeroSectionHeader('Transmites con', bottomGap: 6),
                      for (final Org org in widget.session.orgs)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            children: <Widget>[
                              ZeroPill(
                                label: '${org.name} · ${org.role}',
                                selected: org.id == widget.session.org?.id,
                                onTap: () => widget.session.choose(org),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),
              ],
              Text(
                _creating
                    ? 'El nombre de tu club, liga o canal. Mientras dure el piloto hace falta el permiso de Zero.'
                    : 'Zero funciona con invitación. Pega el enlace que te mandaron: vale para el correo con el que '
                          'entraste.',
                style: ZeroType.plex(size: 15, weight: FontWeight.w400, color: ZeroColors.inkSecondary, height: 1.5),
              ),
              const SizedBox(height: 16),
              AccountField(
                controller: _text,
                label: _creating ? 'Nombre de la organización' : 'Enlace de invitación',
                enabled: !_busy,
                onSubmitted: _submit,
              ),
              if (_error ?? _notice case final String text) ...<Widget>[
                const SizedBox(height: 14),
                AccountMessage(text, bad: _error != null),
              ],
              const SizedBox(height: 18),
              ZeroButton.primary(
                label: _busy
                    ? 'Un momento…'
                    : _creating
                    ? 'Crear'
                    : 'Entrar con la invitación',
                onPressed: _busy ? null : _submit,
                height: ZeroMetrics.primaryHeight,
              ),
              const SizedBox(height: 10),
              if (_mailMissing)
                ZeroButton.secondary(label: 'Enviarme el correo otra vez', onPressed: _busy ? null : _mailAgain)
              else
                ZeroButton.secondary(
                  label: _creating ? 'Tengo una invitación' : 'Crear una organización',
                  onPressed: _busy ? null : _switch,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
