/// Tu organización: crearla, entrar en la de otro, lo que hay en ella y elegir con cuál trabajas.
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountField, AccountMessage;
import 'package:football_ai_capture/src/cloud/brand_page.dart';
import 'package:football_ai_capture/src/cloud/channels_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/matches_page.dart';
import 'package:football_ai_capture/src/cloud/people_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

/// Lo que se puede escribir en esta pantalla.
enum _Form {
  create(
    say: 'El nombre de tu club, liga o canal. Con ella conectas tus canales e invitas a tu gente.',
    label: 'Nombre de la organización',
    action: 'Crear',
    missing: 'Escribe el nombre.',
    other: 'Me invitaron a una',
  ),
  join(
    say: 'Pega el enlace que te mandaron: vale para el correo con el que entraste.',
    label: 'Enlace de invitación',
    action: 'Entrar con la invitación',
    missing: 'Pega el enlace que te mandaron.',
    other: 'Crear la mía',
  ),
  rename(
    say: 'Sale en el gráfico de tus partidos, y es como lo ve tu gente.',
    label: 'Nombre de la organización',
    action: 'Guardar',
    missing: 'Escribe el nombre.',
    other: 'Cancelar',
  );

  const _Form({
    required this.say,
    required this.label,
    required this.action,
    required this.missing,
    required this.other,
  });

  final String say;
  final String label;
  final String action;
  final String missing;

  /// El botón de abajo: lleva a [next].
  final String other;

  _Form? get next => switch (this) {
    create => join,
    join => create,
    rename => null,
  };
}

class OrgPage extends StatefulWidget {
  const OrgPage({required this.session, super.key});

  final CloudSession session;

  @override
  State<OrgPage> createState() => _OrgPageState();
}

class _OrgPageState extends State<OrgPage> with CloudAction<OrgPage> {
  final TextEditingController _text = TextEditingController();

  /// Sin organización, lo primero es crear la suya. Con una ya elegida, el formulario solo sale si se pide.
  late _Form? _form = widget.session.org == null ? _Form.create : null;
  String? _notice;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit(_Form form) async {
    final String text = _text.text;
    final CloudSession session = widget.session;
    _notice = null;
    await ask(() async {
      if (text.trim().isEmpty) throw CloudFailure('empty', form.missing);
      await switch (form) {
        _Form.create => session.createOrg(text),
        _Form.join => session.acceptInvitation(text),
        _Form.rename => session.rename(session.org!, text),
      };
    });
    if (!mounted || failure != null) return;
    if (form == _Form.rename) {
      _show(null);
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _mailAgain() async {
    await ask(widget.session.sendEmailAgain);
    if (mounted && failure == null) {
      setState(() => _notice = 'Te lo enviamos. Abre el enlace del correo y vuelve a intentarlo aquí.');
    }
  }

  void _show(_Form? form) => setState(() {
    _form = form;
    failure = null;
    _notice = null;
    _text.text = form == _Form.rename ? widget.session.org!.name : '';
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.session,
      builder: (BuildContext context, Widget? _) {
        final Org? org = widget.session.org;
        final _Form? form = _form;
        return CloudPage(
          title: org?.name ?? 'Tu organización',
          children: form == null && org != null ? _hub(org) : _fields(form ?? _Form.create),
        );
      },
    );
  }

  List<Widget> _hub(Org org) => <Widget>[
    CloudText('Tu papel: ${org.role.toLowerCase()}.'),
    const SizedBox(height: ZeroMetrics.cardGap),
    CloudTile(
      'Canales',
      'YouTube, Facebook, TikTok: a dónde sale tu partido.',
      () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ChannelsPage(cloud: widget.session.cloud, org: org)),
      ),
    ),
    const SizedBox(height: ZeroMetrics.cardGap),
    CloudTile(
      'Partidos',
      'Baja la grabación, durante los siete días siguientes.',
      () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => MatchesPage(cloud: widget.session.cloud, org: org)),
      ),
    ),
    const SizedBox(height: ZeroMetrics.cardGap),
    CloudTile(
      'Gente',
      org.isOwner ? 'Invita a quien transmite contigo.' : 'Quién transmite contigo.',
      () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => PeoplePage(session: widget.session, org: org)),
      ),
    ),
    const SizedBox(height: ZeroMetrics.cardGap),
    if (org.isOwner) ...<Widget>[
      CloudTile(
        'Marca',
        'Los colores y el logo con los que sale tu partido.',
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => BrandPage(session: widget.session, org: org)),
        ),
      ),
      const SizedBox(height: ZeroMetrics.cardGap),
      CloudTile('Nombre', 'Cómo se llama tu organización.', () => _show(_Form.rename)),
      const SizedBox(height: ZeroMetrics.cardGap),
    ],
    if (widget.session.orgs.length > 1)
      ZeroCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const ZeroSectionHeader('Transmites con', bottomGap: 6),
            for (final Org other in widget.session.orgs)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: <Widget>[
                    ZeroPill(
                      label: '${other.name} · ${other.role}',
                      selected: other.id == org.id,
                      onTap: () => widget.session.choose(other),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    const SizedBox(height: 14),
    ZeroButton.secondary(
      label: 'Entrar en otra organización',
      onPressed: () => _show(_Form.join),
    ),
  ];

  List<Widget> _fields(_Form form) => <Widget>[
    CloudText(form.say),
    const SizedBox(height: 16),
    AccountField(controller: _text, label: form.label, enabled: !busy, onSubmitted: () => _submit(form)),
    if (failure?.message ?? _notice case final String text) ...<Widget>[
      const SizedBox(height: 14),
      AccountMessage(text, bad: failure != null),
    ],
    const SizedBox(height: 18),
    ZeroButton.primary(
      label: busy ? 'Un momento…' : form.action,
      onPressed: busy ? null : () => _submit(form),
      height: ZeroMetrics.primaryHeight,
    ),
    const SizedBox(height: 10),
    if (failure?.code == 'email_not_verified')
      ZeroButton.secondary(label: 'Enviarme el correo otra vez', onPressed: _mailAgain)
    else
      ZeroButton.secondary(label: form.other, onPressed: busy ? null : () => _show(form.next)),
  ];
}
