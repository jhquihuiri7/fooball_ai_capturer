/// Los canales de la organización: probarlos, cambiar su clave y quitarlos (A-02).
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountMessage;
import 'package:football_ai_capture/src/cloud/channel_form.dart';
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

class ChannelsPage extends StatefulWidget {
  const ChannelsPage({required this.cloud, required this.org, super.key});

  final ZeroCloud cloud;
  final Org org;

  @override
  State<ChannelsPage> createState() => _ChannelsPageState();
}

class _ChannelsPageState extends State<ChannelsPage> with CloudAction<ChannelsPage> {
  /// `null` hasta que conteste la nube.
  List<Channel>? _channels;

  /// Lo que contestó cada plataforma, por el identificador del canal.
  final Map<String, ProbeResult> _tried = <String, ProbeResult>{};
  String? _trying;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final List<Channel>? found = await ask(() => widget.cloud.channels(widget.org.id));
    if (found != null) setState(() => _channels = found);
  }

  /// Conecta uno nuevo o cambia la clave de [channel], y lo prueba.
  Future<void> _edit([Channel? channel]) async {
    final Channel? saved = await Navigator.of(context).push(
      MaterialPageRoute<Channel>(
        builder: (_) => ChannelForm(cloud: widget.cloud, org: widget.org, channel: channel),
      ),
    );
    if (saved == null || !mounted) return;
    await _load();
    if (mounted && failure == null) await _try(saved);
  }

  Future<void> _try(Channel channel) async {
    _trying = channel.id;
    _tried.remove(channel.id);
    final ProbeResult? result = await ask(() => widget.cloud.tryChannel(widget.org.id, channel.id));
    if (!mounted) return;
    setState(() {
      _trying = null;
      if (result != null) _tried[channel.id] = result;
    });
  }

  Future<void> _disconnect(Channel channel) async {
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        title: Text('¿Quitar «${channel.name}»?'),
        content: const Text('Zero olvida su clave. En la plataforma no cambia nada.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            style: TextButton.styleFrom(foregroundColor: ZeroColors.alarm),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await ask(() => widget.cloud.disconnectChannel(widget.org.id, channel.id));
    if (mounted && failure == null) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final List<Channel>? channels = _channels;
    return CloudPage(
      title: 'Canales',
      children: <Widget>[
        if (failure case final CloudFailure problem) ...<Widget>[
          AccountMessage(problem.message, bad: true),
          const SizedBox(height: 14),
        ],
        if (channels == null)
          failure == null
              ? const CloudText('Un momento…')
              : ZeroButton.secondary(label: 'Probar otra vez', onPressed: busy ? null : _load)
        else if (channels.isEmpty)
          CloudText(
            widget.org.isOwner
                ? 'Todavía no hay ninguno. Sin canales, el partido se graba y no sale en ningún sitio.'
                : 'Todavía no hay ninguno. Los conecta el dueño de la organización.',
          )
        else
          for (final Channel channel in channels) ...<Widget>[_card(channel), const SizedBox(height: 12)],
        if (channels != null && widget.org.isOwner) ...<Widget>[
          const SizedBox(height: 14),
          ZeroButton.primary(label: 'Conectar un canal', onPressed: busy ? null : _edit),
        ],
      ],
    );
  }

  Widget _card(Channel channel) {
    final ProbeResult? tried = _tried[channel.id];
    final DateTime now = DateTime.now();
    final String since = switch (channel.keyDays(now)) {
      <= 0 => 'de hoy',
      1 => 'de ayer',
      final int days => 'de hace $days días',
    };
    return ZeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ZeroSectionHeader(
            channel.platform.label,
            trailing: tried == null
                ? null
                : tried.ok
                ? const ZeroChip.accent('ACEPTA LA CLAVE')
                : const ZeroChip.danger('NO FUNCIONA'),
          ),
          Text(
            channel.name,
            style: ZeroType.plex(size: 17, weight: FontWeight.w600, color: ZeroColors.ink, height: 1.3),
          ),
          const SizedBox(height: 4),
          Text(
            channel.isStale(now)
                ? 'La clave es $since. TikTok da otra en cada directo: pon la nueva antes de transmitir.'
                : '${channel.host} · clave $since',
            style: ZeroType.plex(
              size: 13,
              weight: FontWeight.w400,
              color: channel.isStale(now) ? ZeroColors.alarm : ZeroColors.inkSecondary,
              height: 1.4,
            ),
          ),
          if (tried != null && !tried.ok) ...<Widget>[
            const SizedBox(height: 12),
            AccountMessage(tried.detail, bad: true),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              ZeroButton.secondary(
                label: _trying == channel.id ? 'Probando…' : 'Probar',
                expand: false,
                onPressed: busy ? null : () => _try(channel),
              ),
              ZeroButton.secondary(
                label: 'Cambiar clave',
                expand: false,
                onPressed: busy ? null : () => _edit(channel),
              ),
              if (widget.org.isOwner)
                ZeroButton.secondary(
                  label: 'Quitar',
                  expand: false,
                  foreground: ZeroColors.alarm,
                  onPressed: busy ? null : () => _disconnect(channel),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
