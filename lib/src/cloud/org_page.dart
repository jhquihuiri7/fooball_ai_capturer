/// Tu organización: sus canales, entrar con una invitación, crear la tuya y elegir con cuál
/// trabajas.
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

class OrgPage extends StatefulWidget {
  const OrgPage({required this.session, super.key});

  final CloudSession session;

  @override
  State<OrgPage> createState() => _OrgPageState();
}

class _OrgPageState extends State<OrgPage> with CloudAction<OrgPage> {
  final TextEditingController _text = TextEditingController();
  bool _creating = false;

  /// Con una organización ya elegida, el formulario solo sale si se pide.
  late bool _entering = widget.session.org == null;
  String? _notice;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final String text = _text.text;
    final CloudSession session = widget.session;
    _notice = null;
    await ask(() async {
      if (text.trim().isEmpty) {
        throw CloudFailure('empty', _creating ? 'Escribe el nombre.' : 'Pega el enlace que te mandaron.');
      }
      await (_creating ? session.createOrg(text) : session.acceptInvitation(text));
    });
    if (mounted && failure == null) Navigator.of(context).pop();
  }

  Future<void> _mailAgain() async {
    await ask(widget.session.sendEmailAgain);
    if (mounted && failure == null) {
      setState(() => _notice = 'Te lo enviamos. Abre el enlace del correo y vuelve a intentarlo aquí.');
    }
  }

  void _switch() => setState(() {
    _creating = !_creating;
    failure = null;
    _notice = null;
    _text.clear();
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.session,
      builder: (BuildContext context, Widget? _) {
        final Org? org = widget.session.org;
        return CloudPage(
          title: org?.name ?? 'Tu organización',
          children: _entering || org == null ? _form() : _hub(org),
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
      onPressed: () => setState(() => _entering = true),
    ),
  ];

  List<Widget> _form() => <Widget>[
    CloudText(
      _creating
          ? 'El nombre de tu club, liga o canal. Mientras dure el piloto hace falta el permiso de Zero.'
          : 'Zero funciona con invitación. Pega el enlace que te mandaron: vale para el correo con el que '
                'entraste.',
    ),
    const SizedBox(height: 16),
    AccountField(
      controller: _text,
      label: _creating ? 'Nombre de la organización' : 'Enlace de invitación',
      enabled: !busy,
      onSubmitted: _submit,
    ),
    if (failure?.message ?? _notice case final String text) ...<Widget>[
      const SizedBox(height: 14),
      AccountMessage(text, bad: failure != null),
    ],
    const SizedBox(height: 18),
    ZeroButton.primary(
      label: busy
          ? 'Un momento…'
          : _creating
          ? 'Crear'
          : 'Entrar con la invitación',
      onPressed: busy ? null : _submit,
      height: ZeroMetrics.primaryHeight,
    ),
    const SizedBox(height: 10),
    if (failure?.code == 'email_not_verified')
      ZeroButton.secondary(label: 'Enviarme el correo otra vez', onPressed: _mailAgain)
    else
      ZeroButton.secondary(
        label: _creating ? 'Tengo una invitación' : 'Crear una organización',
        onPressed: busy ? null : _switch,
      ),
  ];
}
