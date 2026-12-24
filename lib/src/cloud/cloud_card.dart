/// La tarjeta del inicio que dice en qué organización estás, o qué falta para poder emitir.
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/org_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';

class CloudCard extends StatelessWidget {
  const CloudCard({required this.session, required this.onSignIn, required this.onBroadcast, super.key});

  final CloudSession session;
  final VoidCallback onSignIn;

  /// Vuelve a la transmisión en marcha.
  final ValueChanged<Broadcast> onBroadcast;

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
        CloudStep.noOrg => CloudTile('Crea tu organización', 'Tu club, liga o canal. Con ella transmites.', openOrg),
        CloudStep.ready => ListenableBuilder(
          listenable: session.desk!,
          builder: (BuildContext context, Widget? _) => Column(
            children: <Widget>[
              CloudTile(session.org!.name, session.org!.role, openOrg),
              if (session.desk!.current case final Broadcast running) ...<Widget>[
                const SizedBox(height: ZeroMetrics.cardGap),
                CloudTile(running.plan.title, running.state.label, () => onBroadcast(running)),
              ],
            ],
          ),
        ),
      },
    );
  }
}
