/// Los canales de la organización: conectarlos, probarlos, cambiar su clave y quitarlos (A-02 y C-03).
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountMessage;
import 'package:football_ai_capture/src/cloud/account_link.dart';
import 'package:football_ai_capture/src/cloud/channel_form.dart';
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

class ChannelsPage extends StatefulWidget {
  const ChannelsPage({required this.cloud, required this.org, this.openSignIn, super.key});

  final ZeroCloud cloud;
  final Org org;

  /// La página de la plataforma. Sin él, la del sistema.
  final OpenSignIn? openSignIn;

  @override
  State<ChannelsPage> createState() => _ChannelsPageState();
}

class _ChannelsPageState extends State<ChannelsPage> with CloudAction<ChannelsPage> {
  /// `null` hasta que conteste la nube.
  List<Channel>? _channels;

  /// Las que se conectan con su cuenta. Ninguna mientras no se sepa: queda la clave a mano.
  Set<ChannelPlatform> _accounts = const <ChannelPlatform>{};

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
    if (found == null || !mounted) return;
    setState(() => _channels = found);
    if (!widget.org.isOwner) return;
    try {
      _accounts = await widget.cloud.accountPlatforms(widget.org.id);
    } on CloudFailure {
      // Una nube anterior no las tiene.
    }
  }

  /// Conecta uno nuevo o cambia la clave de [channel], y lo prueba.
  Future<void> _edit([Channel? channel]) async {
    final Channel? saved = await Navigator.of(context).push(
      MaterialPageRoute<Channel>(
        builder: (_) => ChannelForm(
          cloud: widget.cloud,
          org: widget.org,
          channel: channel,
          accounts: _accounts,
          openSignIn: widget.openSignIn,
        ),
      ),
    );
    if (saved == null || !mounted) return;
    await _load();
    if (mounted && failure == null) await _try(saved);
  }

  /// Otra vez el permiso de uno que lo perdió. Sigue siendo el mismo canal.
  Future<void> _relink(Channel channel) async {
    final OpenSignIn open = widget.openSignIn ?? CaptureHostApi().openSignIn;
    final List<Channel>? made = await ask(
      () => linkAccount(widget.cloud, widget.org.id, channel.platform, open),
    );
    if (made != null && made.isNotEmpty && mounted) await _load();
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
    // Al preguntar, la nube pudo enterarse de que perdió el permiso.
    if (channel.byAccount && result != null && !result.ok) await _load();
  }

  Future<void> _disconnect(Channel channel) async {
    final bool sure = await confirmCloud(
      context,
      title: '¿Quitar «${channel.name}»?',
      text: switch (channel) {
        Channel(byAccount: false) => 'Zero olvida su clave. En la plataforma no cambia nada.',
        // El permiso de Facebook es de la persona, y vale para todas sus páginas.
        Channel(platform: ChannelPlatform.facebook) =>
          'Zero borra el permiso de esta página. Para quitarlo del todo, en Facebook abre Configuración → Integraciones '
              'comerciales. Tus videos siguen allí.',
        _ => 'Zero borra el permiso y lo retira en ${channel.platform.label}. Tus videos siguen allí.',
      },
      yes: 'Quitar',
    );
    if (!sure || !mounted) return;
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

  /// Lo que hay que saber de uno.
  String _about(Channel channel, DateTime now) {
    final String platform = channel.platform.label;
    if (channel.lost) {
      return widget.org.isOwner
          ? '$platform pide que lo vuelvas a conectar.'
          : '$platform pide que un dueño lo vuelva a conectar.';
    }
    if (channel.byAccount) return 'Conectado con su cuenta';
    final String since = switch (channel.keyDays(now)) {
      <= 0 => 'de hoy',
      1 => 'de ayer',
      final int days => 'de hace $days días',
    };
    return channel.isStale(now)
        ? 'La clave es $since. TikTok da otra en cada directo: pon la nueva antes de transmitir.'
        : '${channel.host} · clave $since';
  }

  Widget _card(Channel channel) {
    final ProbeResult? tried = _tried[channel.id];
    final DateTime now = DateTime.now();
    return ZeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ZeroSectionHeader(
            channel.platform.label,
            trailing: tried == null
                ? null
                : tried.ok
                ? ZeroChip.accent(channel.byAccount ? 'CONECTADO' : 'ACEPTA LA CLAVE')
                : const ZeroChip.danger('NO FUNCIONA'),
          ),
          Text(
            channel.name,
            style: ZeroType.plex(size: 17, weight: FontWeight.w600, color: ZeroColors.ink, height: 1.3),
          ),
          const SizedBox(height: 4),
          Text(
            _about(channel, now),
            style: ZeroType.plex(
              size: 13,
              weight: FontWeight.w400,
              color: channel.isUsable(now) ? ZeroColors.inkSecondary : ZeroColors.alarm,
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
              if (!channel.lost)
                ZeroButton.secondary(
                  label: _trying == channel.id ? 'Probando…' : 'Probar',
                  expand: false,
                  onPressed: busy ? null : () => _try(channel),
                )
              else if (widget.org.isOwner)
                ZeroButton.secondary(
                  label: 'Volver a conectar',
                  expand: false,
                  onPressed: busy ? null : () => _relink(channel),
                ),
              if (!channel.byAccount)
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
