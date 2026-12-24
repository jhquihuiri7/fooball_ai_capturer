/// La transmisión de la organización: elegir qué sale y a dónde, preparar su servidor, abrir la
/// cámara y terminarla (A-03).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountField, AccountMessage;
import 'package:football_ai_capture/src/cloud/broadcast_desk.dart';
import 'package:football_ai_capture/src/cloud/channels_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/server_lost_card.dart';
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
  BroadcastPrivacy _privacy = BroadcastPrivacy.public;

  /// El último enlace que se copió.
  String? _copied;
  List<Channel>? _channels;
  CloudUsage? _usage;

  /// Los que se marcaron. La primera vez, todos los que hoy sirven.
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
        if (c.isUsable(now)) c.id,
    };
  });

  Future<void> _openChannels() async {
    final Widget page = ChannelsPage(cloud: widget.cloud, org: widget.org);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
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

  Future<void> _copy(String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (mounted) setState(() => _copied = link);
  }

  Future<void> _finish(Broadcast broadcast) async {
    final bool sure =
        !broadcast.isReady ||
        await confirmCloud(
          context,
          title: '¿Terminar el partido?',
          text: 'El servidor se apaga y los canales dejan de emitir. No se puede volver a abrir.',
          yes: 'Terminar',
          no: 'Seguir',
        );
    if (!sure || !mounted) return;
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
    if (broadcast.isWaiting) ...<Widget>[
      const LinearProgressIndicator(color: ZeroColors.accent, backgroundColor: ZeroColors.surface),
      const SizedBox(height: 20),
      CloudText(
        broadcast.isReady
            ? 'Encendiendo otro servidor. Suele tardar unos dos minutos, y los iPhone y los canales vuelven solos.'
            : 'Encendiendo tu servidor. Suele tardar unos dos minutos: mientras tanto, monta el trípode.',
      ),
      const SizedBox(height: 10),
    ] else if (broadcast.server == BroadcastServer.silent)
      ServerLostCard(replace: () => widget.desk.replaceServer(broadcast.id))
    else if (broadcast.isReady)
      const CloudText('Tu servidor está listo. Abre la cámara y pulsa EMITIR cuando quieras salir al aire.'),
    if (broadcast.isReady) ...<Widget>[
      const SizedBox(height: 20),
      ZeroButton.primary(
        label: busy ? 'Un momento…' : 'Abrir la cámara',
        onPressed: busy ? null : () => _open(broadcast),
        height: ZeroMetrics.primaryHeight,
      ),
    ] else if (!broadcast.isWaiting) ...<Widget>[
      const CloudText('No se pudo encender el servidor. No cuenta como partido.'),
      const SizedBox(height: 20),
      ZeroButton.primary(
        label: busy ? 'Un momento…' : 'Probar otra vez',
        onPressed: busy ? null : () => _prepare(broadcast.plan),
        height: ZeroMetrics.primaryHeight,
      ),
    ],
    if (broadcast.links.isNotEmpty) ...<Widget>[const SizedBox(height: 20), _share(broadcast.links)],
    const SizedBox(height: 10),
    ZeroButton.secondary(
      label: broadcast.isReady ? 'Terminar el partido' : 'Cancelar',
      foreground: broadcast.isReady ? ZeroColors.alarm : ZeroColors.ink,
      onPressed: busy ? null : () => _finish(broadcast),
    ),
  ];

  Widget _share(Map<String, String> links) => ZeroCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const ZeroSectionHeader('Para compartir'),
        CloudText(
          links.containsValue(_copied)
              ? 'Enlace copiado. Pégalo donde quieras.'
              : 'El directo ya tiene su enlace: mándalo antes de empezar.',
        ),
        for (final MapEntry<String, String>(:String key, :String value) in links.entries) ...<Widget>[
          const SizedBox(height: 12),
          ZeroButton.secondary(
            label: links.length == 1 ? 'Copiar el enlace' : 'Copiar el de ${_nameOf(key)}',
            onPressed: () => _copy(value),
          ),
        ],
      ],
    ),
  );

  String _nameOf(String channel) =>
      _channels?.where((Channel c) => c.id == channel).firstOrNull?.name ?? 'un canal';

  /// Lo que Zero va a hacer en el canal de alguien se dice antes de hacerlo, y quién lo verá.
  List<Widget> _byAccount(List<Channel> channels) => <Widget>[
    CloudText('Al preparar, Zero crea el directo en ${_and(channels.map((Channel c) => c.name))} con ese título.'),
    const SizedBox(height: 14),
    const ZeroSectionHeader('Quién lo ve'),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final BroadcastPrivacy privacy in BroadcastPrivacy.values)
          ZeroPill(
            label: privacy.label,
            selected: privacy == _privacy,
            expand: false,
            onTap: busy ? null : () => setState(() => _privacy = privacy),
          ),
      ],
    ),
    if (_privacy != BroadcastPrivacy.public &&
        channels.any((Channel c) => c.platform == ChannelPlatform.facebook)) ...<Widget>[
      const SizedBox(height: 10),
      const CloudText('Una página de Facebook solo transmite para todos. Elígelo, o quita ese canal.'),
    ],
    const SizedBox(height: 14),
  ];

  static String _and(Iterable<String> names) {
    final List<String> all = names.toList();
    if (all.length < 2) return all.join();
    return '${all.take(all.length - 1).join(', ')} y ${all.last}';
  }

  Widget _camerasPill(int count, String label) => ZeroPill(
    label: label,
    selected: _cameras == count,
    onTap: busy ? null : () => setState(() => _cameras = count),
  );

  List<Widget> _form() {
    final List<Channel> channels = _channels ?? const <Channel>[];
    final Set<String> chosen = _chosen ?? const <String>{};
    final List<Channel> byAccount = <Channel>[
      for (final Channel c in channels)
        if (c.byAccount && chosen.contains(c.id)) c,
    ];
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
                    label: channel.lost
                        ? '${channel.name} · hay que volver a conectarlo'
                        : channel.isStale(now)
                        ? '${channel.name} · clave de otro día'
                        : channel.name,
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
            if (byAccount.isNotEmpty) ..._byAccount(byAccount),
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
              Row(spacing: 10, children: <Widget>[_camerasPill(1, 'Un iPhone'), _camerasPill(2, 'Dos iPhone')]),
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
                  privacy: byAccount.isEmpty ? BroadcastPrivacy.public : _privacy,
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
