/// La tarjeta del inicio que dice en qué organización estás, o qué falta para poder emitir.
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/org_page.dart';

class CloudCard extends StatelessWidget {
  const CloudCard({required this.session, required this.onSignIn, super.key});

  final CloudSession session;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    void openOrg() => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => OrgPage(session: session)),
    );
    return ListenableBuilder(
      listenable: session,
      builder: (BuildContext context, Widget? _) => switch (session.step) {
        CloudStep.signedOut => CloudTile('Sin cuenta', 'Solo se graba en este iPhone. Entra para emitir.', onSignIn),
        CloudStep.loading => CloudTile('Tu organización', 'Un momento…', null),
        CloudStep.failed => CloudTile('No pudimos ver tu organización', session.failure!.message, session.refresh),
        CloudStep.noOrg => CloudTile('Te falta tu organización', 'Pega la invitación que te mandaron.', openOrg),
        CloudStep.ready => CloudTile(session.org!.name, session.org!.role, openOrg),
      },
    );
  }
}
