/// La transmisión de la organización: elegir qué sale y a dónde, preparar su servidor, abrir la
/// cámara y terminarla (A-03).
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountField, AccountMessage;
import 'package:football_ai_capture/src/cloud/broadcast_desk.dart';
import 'package:football_ai_capture/src/cloud/channels_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/event_kind.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/vps_pairing.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

class BroadcastPage extends StatefulWidget {
  const BroadcastPage({
    required this.cloud,
    required this.org,
    required this.desk,
    required this.kind,
    required this.api,
    required this.openCamera,
    this.clockS = wallClockS,
    super.key,
  });

  final ZeroCloud cloud;
  final Org org;
  final BroadcastDesk desk;

  /// Lo que se eligió en el inicio. Si ya hay una en marcha, manda lo que diga ella.
  final EventKind kind;
  final CaptureHostApi api;

  /// Sin transmisión (`null`) la cámara solo graba, o emite con un QR Soporte.
  final void Function(EventKind kind, Broadcast? broadcast) openCamera;
  final int Function() clockS;

  @override
  State<BroadcastPage> createState() => _BroadcastPageState();
}

class _BroadcastPageState extends State<BroadcastPage> with CloudAction<BroadcastPage> {
  final TextEditingController _title = TextEditingController();
  int _cameras = 1;
  List<Channel>? _channels;
  CloudUsage? _usage;

  /// Los que se marcaron. La primera vez, todos los que tienen la clave al día.
  Set<String>? _chosen;

  @override
  void initState() {
    super.initState();
    widget.desk.load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _load() => ask(() async {
    final List<Channel> channels = await widget.cloud.channels(widget.org.id);
    final CloudUsage usage = await widget.cloud.usage(widget.org.id);
    if (!mounted) return;
    final DateTime now = DateTime.now();
    _channels = channels;
    _usage = usage;
    _chosen ??= <String>{
      for (final Channel c in channels)
        if (!c.isStale(now)) c.id,
    };
  });

  Future<void> _openChannels() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ChannelsPage(cloud: widget.cloud, org: widget.org)),
    );
    if (mounted) await _load();
  }

  Future<void> _prepare(BroadcastPlan plan) => ask(() async {
    if (plan.title.trim().length < 2) {
      throw const CloudFailure('incomplete', 'Ponle un título: es lo que verá el público.');
    }
    await widget.desk.prepare(plan);
  });

  /// Lo que hay guardado en este iPhone, si es de [broadcast].
  Future<bool> _hasAccess(Broadcast broadcast) async {
    try {
      return (await VpsPairing.load(widget.api))?.rigId == broadcast.id;
    } on Exception {
      return false;
    }
  }

  /// Guarda el acceso en este iPhone, como si se hubiera escaneado el QR Soporte, y abre la cámara.
  Future<void> _open(Broadcast broadcast) async {
    await ask(() async {
      if (await _hasAccess(broadcast)) return;
      final String access = await widget.cloud.access(widget.org.id, broadcast.id);
      try {
        VpsPairing.parse(access, nowS: widget.clockS());
        await widget.api.saveVpsPairing(access);
      } on Exception {
        throw const CloudFailure('access_invalid', 'No pudimos guardar el acceso en este iPhone. Actualiza Zero.');
      }
    });
    if (mounted && failure == null) widget.openCamera(broadcast.plan.kind, broadcast);
  }

  Future<void> _finish(Broadcast broadcast) async {
    if (broadcast.isReady) {
      final bool? sure = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialog) => AlertDialog(
          title: const Text('¿Terminar el partido?'),
          content: const Text('El servidor se apaga y los canales dejan de emitir. No se puede volver a abrir.'),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Seguir')),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              style: TextButton.styleFrom(foregroundColor: ZeroColors.alarm),
              child: const Text('Terminar'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    await ask(widget.desk.finish);
    if (!mounted || failure != null || !await _hasAccess(broadcast)) return;
    try {
      await widget.api.clearVpsPairing();
    } on Exception {
      // Ya no sirve: su servidor se apaga.
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.desk,
      builder: (BuildContext context, Widget? _) {
        final Broadcast? current = widget.desk.current;
        return CloudPage(
          title: current?.plan.title ?? 'Nueva transmisión',
          children: <Widget>[
            ...current == null ? _form() : _running(current),
            if (failure ?? widget.desk.failure case final CloudFailure problem) ...<Widget>[
              const SizedBox(height: 14),
              AccountMessage(problem.message, bad: true),
            ],
          ],
        );
      },
    );
  }

  List<Widget> _running(Broadcast broadcast) => <Widget>[
    if (broadcast.state == BroadcastState.preparing) ...<Widget>[
      const LinearProgressIndicator(color: ZeroColors.accent, backgroundColor: ZeroColors.surface),
      const SizedBox(height: 20),
      const CloudText('Encendiendo tu servidor. Suele tardar unos dos minutos: mientras tanto, monta el trípode.'),
    ] else if (broadcast.isReady) ...<Widget>[
      const CloudText('Tu servidor está listo. Abre la cámara y pulsa EMITIR cuando quieras salir al aire.'),
      const SizedBox(height: 20),
      ZeroButton.primary(
        label: busy ? 'Un momento…' : 'Abrir la cámara',
        onPressed: busy ? null : () => _open(broadcast),
        height: ZeroMetrics.primaryHeight,
      ),
    ] else ...<Widget>[
      const CloudText('No se pudo encender el servidor. No cuenta como partido.'),
      const SizedBox(height: 20),
      ZeroButton.primary(
        label: busy ? 'Un momento…' : 'Probar otra vez',
        onPressed: busy ? null : () => _prepare(broadcast.plan),
        height: ZeroMetrics.primaryHeight,
      ),
    ],
    const SizedBox(height: 10),
    ZeroButton.secondary(
      label: broadcast.isReady ? 'Terminar el partido' : 'Cancelar',
      foreground: broadcast.isReady ? ZeroColors.alarm : ZeroColors.ink,
      onPressed: busy ? null : () => _finish(broadcast),
    ),
  ];

  List<Widget> _form() {
    final List<Channel> channels = _channels ?? const <Channel>[];
    final Set<String> chosen = _chosen ?? const <String>{};
    final DateTime now = DateTime.now();
    return <Widget>[
      AccountField(controller: _title, label: 'Título', enabled: !busy, onSubmitted: () {}),
      const SizedBox(height: 20),
      ZeroCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const ZeroSectionHeader('Sale por'),
            for (final Channel channel in channels) ...<Widget>[
              Row(
                children: <Widget>[
                  ZeroPill(
                    label: channel.isStale(now) ? '${channel.name} · clave de otro día' : channel.name,
                    selected: chosen.contains(channel.id),
                    onTap: busy
                        ? null
                        : () => setState(
                            () => _chosen = chosen.contains(channel.id)
                                ? chosen.difference(<String>{channel.id})
                                : <String>{...chosen, channel.id},
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            if (_channels != null && chosen.isEmpty)
              const CloudText('Sin ningún canal, el partido solo se graba en el servidor.'),
            const SizedBox(height: 8),
            ZeroButton.secondary(label: 'Ver los canales', onPressed: busy ? null : _openChannels),
          ],
        ),
      ),
      if (widget.kind.usesRig) ...<Widget>[
        const SizedBox(height: ZeroMetrics.cardGap),
        ZeroCard(
          child: Column(
            children: <Widget>[
              const ZeroSectionHeader('Con'),
              Row(
                children: <Widget>[
                  for (final (int count, String label) in const <(int, String)>[(1, 'Un iPhone'), (2, 'Dos iPhone')])
                    ZeroPill(
                      label: label,
                      selected: _cameras == count,
                      onTap: busy ? null : () => setState(() => _cameras = count),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 20),
      ZeroButton.primary(
        label: busy ? 'Un momento…' : 'Preparar',
        height: ZeroMetrics.primaryHeight,
        onPressed: busy || _channels == null
            ? null
            : () => _prepare(
                BroadcastPlan(
                  title: _title.text,
                  kind: widget.kind,
                  cameras: widget.kind.usesRig ? _cameras : 1,
                  channels: <String>[for (final Channel c in channels) if (chosen.contains(c.id)) c.id],
                ),
              ),
      ),
      if (_usage case final CloudUsage usage) ...<Widget>[
        const SizedBox(height: 10),
        CloudText(
          'Este mes llevas ${usage.matches} de ${usage.matchesPerMonth} partidos, de hasta ${usage.hoursPerMatch} horas.',
        ),
      ],
      const SizedBox(height: 10),
      ZeroButton.secondary(
        label: 'Solo grabar, o usar un QR Soporte',
        onPressed: () => widget.openCamera(widget.kind, null),
      ),
    ];
  }
}
