/// Los partidos que ya se transmitieron, para bajar su grabación (N-06). Dura siete días en la nube.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountMessage;
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

class MatchesPage extends StatefulWidget {
  const MatchesPage({required this.cloud, required this.org, this.openLink, super.key});

  final ZeroCloud cloud;
  final Org org;

  /// Sin nada, Safari: un partido son varios GB, y así sigue bajando con la app cerrada.
  final Future<void> Function(String url)? openLink;

  @override
  State<MatchesPage> createState() => _MatchesPageState();
}

class _MatchesPageState extends State<MatchesPage> with CloudAction<MatchesPage> {
  /// `null` hasta que conteste la nube.
  List<Broadcast>? _matches;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() => ask(() async {
    final List<Broadcast> all = await widget.cloud.broadcasts(widget.org.id);
    // Lo que se preparó y nunca salió no es un partido.
    _matches = all.where((Broadcast b) => !b.isRunning && (b.liveAt ?? b.recording) != null).toList();
  });

  Future<void> _download(Broadcast match) => ask(() async {
    _copied = false;
    final String url = await widget.cloud.recordingLink(widget.org.id, match.id);
    try {
      await (widget.openLink ?? CaptureHostApi().openInBrowser)(url);
    } on PlatformException {
      throw const CloudFailure('browser', 'No pudimos abrir Safari. Copia el enlace y pégalo tú.');
    }
  });

  Future<void> _copy(Broadcast match) => ask(() async {
    _copied = false;
    final String url = await widget.cloud.recordingLink(widget.org.id, match.id);
    await Clipboard.setData(ClipboardData(text: url));
    _copied = true;
  });

  @override
  Widget build(BuildContext context) {
    final List<Broadcast>? matches = _matches;
    return CloudPage(
      title: 'Partidos',
      children: <Widget>[
        if (failure case final CloudFailure problem) ...<Widget>[
          AccountMessage(problem.message, bad: true),
          const SizedBox(height: 14),
        ] else if (_copied) ...<Widget>[
          const AccountMessage(
            'Enlace copiado. Ábrelo en tu computadora en menos de una hora. Quien lo tenga puede bajar el partido.',
            bad: false,
          ),
          const SizedBox(height: 14),
        ],
        if (matches == null)
          failure == null
              ? const CloudText('Un momento…')
              : ZeroButton.secondary(label: 'Probar otra vez', onPressed: busy ? null : _load)
        else if (matches.isEmpty)
          const CloudText('Aquí saldrán tus partidos cuando terminen. La grabación se puede bajar durante siete días.')
        else
          for (final Broadcast match in matches) ...<Widget>[_card(match), const SizedBox(height: 12)],
      ],
    );
  }

  Widget _card(Broadcast match) {
    final MatchRecording? recording = match.recording;
    final bool saving = match.state == BroadcastState.ending;
    return ZeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ZeroSectionHeader(
            match.liveAt == null ? 'Sin fecha' : _day(match.liveAt!),
            trailing: saving ? const ZeroChip.mutedOnCard('GUARDANDO') : null,
          ),
          Text(
            match.plan.title,
            style: ZeroType.plex(size: 17, weight: FontWeight.w600, color: ZeroColors.ink, height: 1.3),
          ),
          const SizedBox(height: 4),
          Text(
            <String>[
              ?_closed[match.closedBy],
              if (saving)
                'Se está guardando la grabación. Suele tardar unos minutos.'
              else if (recording == null)
                'No hay grabación para bajar.'
              else
                '${_size(recording.bytes)}. Se borra el ${_day(recording.until)}.',
            ].join(' '),
            style: ZeroType.plex(size: 13, weight: FontWeight.w400, color: ZeroColors.inkSecondary, height: 1.4),
          ),
          if (recording != null) ...<Widget>[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                ZeroButton.secondary(label: 'Bajar', expand: false, onPressed: busy ? null : () => _download(match)),
                ZeroButton.secondary(
                  label: 'Copiar el enlace',
                  expand: false,
                  onPressed: busy ? null : () => _copy(match),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static const Map<String?, String> _closed = <String?, String>{
    'idle': 'Se cerró sola: no llegaba video.',
    'hours': 'Se cerró sola: llegó a su límite de horas.',
  };

  static const List<String> _months = <String>[
    ...<String>['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio'],
    ...<String>['julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'],
  ];

  static String _day(DateTime d) => '${d.day} de ${_months[d.month - 1]}';

  static String _size(int bytes) => bytes >= 1e9
      ? '${(bytes / 1e9).toStringAsFixed(1).replaceFirst('.', ',')} GB'
      : '${(bytes / 1e6).ceil()} MB';
}
