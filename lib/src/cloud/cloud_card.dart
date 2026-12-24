/// La tarjeta del inicio que dice en qué organización estás, o qué falta para poder emitir.
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/org_page.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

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
        CloudStep.signedOut => _card('Sin cuenta', 'Solo se graba en este iPhone. Entra para emitir.', onSignIn),
        CloudStep.loading => _card('Tu organización', 'Un momento…', null),
        CloudStep.failed => _card('No pudimos ver tu organización', session.failure!.message, session.refresh),
        CloudStep.noOrg => _card('Te falta tu organización', 'Pega la invitación que te mandaron.', openOrg),
        CloudStep.ready => _card(session.org!.name, session.org!.role, openOrg),
      },
    );
  }

  static Widget _card(String title, String note, VoidCallback? onTap) {
    return Semantics(
      button: onTap != null,
      child: ZeroTappable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ZeroMetrics.cardRadius),
        decoration: BoxDecoration(
          color: ZeroColors.surface,
          border: Border.all(color: ZeroColors.border),
          borderRadius: BorderRadius.circular(ZeroMetrics.cardRadius),
        ),
        child: Padding(
          padding: ZeroMetrics.dataCardPadding,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: ZeroType.plex(size: 16, weight: FontWeight.w600, color: ZeroColors.ink, height: 1.3),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      note,
                      style: ZeroType.plex(
                        size: 13,
                        weight: FontWeight.w400,
                        color: ZeroColors.inkSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null) ...<Widget>[
                const SizedBox(width: 14),
                Text(
                  '›',
                  style: ZeroType.archivo(size: 26, weight: FontWeight.w500, color: ZeroColors.accent, height: 1.0),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
