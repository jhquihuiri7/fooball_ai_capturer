/// La gente de la organización: quién está, invitar, cambiar el papel y salir (N-02).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountField, AccountMessage;
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

class PeoplePage extends StatefulWidget {
  const PeoplePage({required this.session, required this.org, super.key});

  final CloudSession session;
  final Org org;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> with CloudAction<PeoplePage> {
  final TextEditingController _email = TextEditingController();
  bool _asOwner = false;
  String? _notice;

  /// `null` hasta que conteste la nube.
  List<Person>? _people;
  List<Invitation> _pending = const <Invitation>[];

  ZeroCloud get _cloud => widget.session.cloud;
  String get _org => widget.org.id;

  bool _isMe(Person person) => person.uid == widget.session.account.user.value?.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _change(() async {}));
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  /// Hace algo y vuelve a leer quién está.
  Future<void> _change(Future<void> Function() action) => ask(() async {
    _notice = null;
    await action();
    final List<Person> people = await _cloud.people(_org);
    _pending = widget.org.isOwner ? await _cloud.invitations(_org) : const <Invitation>[];
    _people = people;
  });

  Future<void> _invite() => _change(() async {
    if (!_email.text.contains('@')) {
      throw const CloudFailure('incomplete', 'Escribe su correo: la invitación solo vale para él.');
    }
    final Invitation made = await _cloud.invite(_org, _email.text, owner: _asOwner);
    await Clipboard.setData(ClipboardData(text: made.link));
    _notice = 'Enlace copiado. Mándaselo a ${made.email}: vale siete días y solo para ese correo.';
    _email.clear();
  });

  Future<void> _remove(Person person) async {
    final bool me = _isMe(person);
    final bool sure = await confirmCloud(
      context,
      title: me ? '¿Salir de ${widget.org.name}?' : '¿Sacar a ${person.label}?',
      text: me ? 'Para volver te tendrán que invitar.' : 'Ya no podrá transmitir con esta organización.',
      yes: me ? 'Salir' : 'Sacar',
    );
    if (!sure || !mounted) return;
    if (!me) return _change(() => _cloud.removePerson(_org, person.uid));
    await ask(() => _cloud.removePerson(_org, person.uid));
    if (!mounted || failure != null) return;
    Navigator.of(context).popUntil((Route<void> route) => route.isFirst);
    await widget.session.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final List<Person>? people = _people;
    return CloudPage(
      title: 'Gente',
      children: <Widget>[
        if (failure?.message ?? _notice case final String text) ...<Widget>[
          AccountMessage(text, bad: failure != null),
          const SizedBox(height: 14),
        ],
        if (people == null)
          failure == null
              ? const CloudText('Un momento…')
              : ZeroButton.secondary(label: 'Probar otra vez', onPressed: busy ? null : () => _change(() async {}))
        else ...<Widget>[
          for (final Person person in people) ...<Widget>[_person(person), const SizedBox(height: 12)],
          for (final Invitation i in _pending) ...<Widget>[_invitation(i), const SizedBox(height: 12)],
          if (widget.org.isOwner) _form(),
        ],
      ],
    );
  }

  Widget _card(String name, String note, {required bool isOwner, required List<Widget> actions}) => ZeroCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ZeroSectionHeader(roleName(isOwner: isOwner), bottomGap: 8),
        Text(name, style: ZeroType.plex(size: 17, weight: FontWeight.w600, color: ZeroColors.ink, height: 1.3)),
        if (note.isNotEmpty) ...<Widget>[const SizedBox(height: 4), CloudText(note)],
        if (actions.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ],
    ),
  );

  Widget _action(String label, VoidCallback onPressed, {Color foreground = ZeroColors.ink}) => ZeroButton.secondary(
    label: label,
    expand: false,
    foreground: foreground,
    onPressed: busy ? null : onPressed,
  );

  Widget _person(Person person) => _card(
    person.label,
    _isMe(person) ? 'Eres tú.' : '',
    isOwner: person.isOwner,
    actions: <Widget>[
      if (widget.org.isOwner && !_isMe(person))
        _action(
          person.isOwner ? 'Hacer operador' : 'Hacer dueño',
          () => _change(() => _cloud.changeRole(_org, person.uid, owner: !person.isOwner)),
        ),
      if (widget.org.isOwner || _isMe(person))
        _action(_isMe(person) ? 'Salir' : 'Sacar', () => _remove(person), foreground: ZeroColors.alarm),
    ],
  );

  Widget _invitation(Invitation invitation) => _card(
    invitation.email,
    'Invitación sin aceptar. Si perdió el enlace, bórrala y haz otra.',
    isOwner: invitation.isOwner,
    actions: <Widget>[
      _action('Borrar', () => _change(() => _cloud.cancelInvitation(_org, invitation.id)), foreground: ZeroColors.alarm),
    ],
  );

  Widget _rolePill(bool owner) => ZeroPill(
    label: roleName(isOwner: owner),
    selected: _asOwner == owner,
    onTap: busy ? null : () => setState(() => _asOwner = owner),
  );

  Widget _form() => ZeroCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: <Widget>[
        const ZeroSectionHeader('Invitar', bottomGap: 0),
        AccountField(
          controller: _email,
          label: 'Su correo',
          enabled: !busy,
          keyboardType: TextInputType.emailAddress,
          onSubmitted: _invite,
        ),
        Row(spacing: 10, children: <Widget>[_rolePill(false), _rolePill(true)]),
        const CloudText('El operador transmite. El dueño, además, conecta los canales e invita.'),
        ZeroButton.primary(
          label: busy ? 'Un momento…' : 'Copiar su invitación',
          onPressed: busy ? null : _invite,
          height: ZeroMetrics.primaryHeight,
        ),
      ],
    ),
  );
}
