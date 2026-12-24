/// Conectar un canal, con su cuenta o con su clave, y cambiar la clave (A-02, C-03 y C-05).
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/account/login_page.dart' show AccountField, AccountMessage;
import 'package:football_ai_capture/src/cloud/account_link.dart';
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

/// De dónde sale la clave, consultado el 2026-12-24: las ayudas de YouTube y de Facebook, y las de
/// TikTok que publican los programas que emiten allí. Si cambian de sitio, se cambia aquí.
const Map<ChannelPlatform, String> channelGuide = <ChannelPlatform, String>{
  ChannelPlatform.youtube:
      '1. En una computadora, entra en studio.youtube.com con la cuenta de tu canal.\n'
      '2. Arriba a la derecha, en Crear, elige Transmitir en vivo.\n'
      '3. En Transmisión, copia la clave y pégala aquí.\n\n'
      'La primera vez, YouTube puede tardar hasta 24 horas en activar los directos.',
  ChannelPlatform.facebook:
      '1. En una computadora, entra en facebook.com/live/create y elige tu página.\n'
      '2. En Transmitir en vivo, elige Software de transmisión.\n'
      '3. En la configuración avanzada activa la clave persistente, cópiala y pégala aquí.\n\n'
      'El día del partido, cuando Zero ya esté emitiendo, pulsa «Transmitir en vivo» en esa misma página.',
  ChannelPlatform.tiktok:
      '1. En una computadora, entra en livecenter.tiktok.com con tu cuenta.\n'
      '2. Elige la categoría y el título, y guarda. Todavía no sales en vivo.\n'
      '3. Copia la URL del servidor y la clave, y pégalas aquí.\n\n'
      'Son otras en cada directo: hay que cambiarlas antes de cada partido. Si no las ves, TikTok todavía no se '
      'las da a tu cuenta.',
  ChannelPlatform.other:
      'Copia de tu plataforma la dirección del servidor, que empieza por rtmp:// o rtmps://, y la clave.',
};

/// Qué pasa al conectarlo con su cuenta, y qué permiso se da. Lo segundo lo piden YouTube y Meta, y el nombre
/// del permiso de YouTube es el que enseña Google.
const Map<ChannelPlatform, (String, String)> accountGuide = <ChannelPlatform, (String, String)>{
  ChannelPlatform.youtube: (
    'Se abre la página de Google: elige la cuenta de tu canal y acepta. No hay claves que copiar, y en cada partido '
        'Zero crea el directo con su título y te da el enlace para compartirlo.',
    'Google lo llama «Administrar tu cuenta de YouTube»: no tiene un permiso más pequeño para los directos. Zero solo '
        'crea, mira y borra los directos de tus partidos, y el permiso no llega a este iPhone.\n\n'
        'Al conectarlo aceptas los Términos del Servicio de YouTube: youtube.com/t/terms',
  ),
  ChannelPlatform.facebook: (
    'Se abre la página de Facebook: elige qué páginas puede usar Zero y acepta. Cada una queda como un canal. No hay '
        'claves que copiar, y en cada partido Zero crea el directo con su título.',
    'Facebook pide permiso para ver qué páginas tienes, leer lo que publican y publicar en ellas. Zero solo crea y '
        'termina los directos de tus partidos: no publica nada más ni toca tu perfil, y el permiso no llega a este '
        'iPhone.\n\n'
        'Facebook deja transmitir si tu cuenta tiene 60 días y tu página, 100 seguidores.',
  ),
};

class ChannelForm extends StatefulWidget {
  const ChannelForm({
    required this.cloud,
    required this.org,
    this.channel,
    this.accounts = const <ChannelPlatform>{},
    this.openSignIn,
    super.key,
  });

  final ZeroCloud cloud;
  final Org org;

  /// El que cambia de clave; `null` para conectar uno nuevo.
  final Channel? channel;

  /// Las que se pueden conectar con su cuenta.
  final Set<ChannelPlatform> accounts;

  /// La página de la plataforma. Sin él, la del sistema.
  final OpenSignIn? openSignIn;

  @override
  State<ChannelForm> createState() => _ChannelFormState();
}

class _ChannelFormState extends State<ChannelForm> with CloudAction<ChannelForm> {
  late ChannelPlatform _platform = widget.channel?.platform ?? ChannelPlatform.youtube;
  final TextEditingController _name = TextEditingController(text: ChannelPlatform.youtube.label);
  final TextEditingController _url = TextEditingController();
  final TextEditingController _key = TextEditingController();
  bool _hidden = true;

  /// Prefirió pegar la clave.
  bool _byHand = false;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  void _choose(ChannelPlatform platform) => setState(() {
    // El nombre propuesto sigue a la plataforma hasta que alguien escribe otro.
    if (_name.text.trim().isEmpty || _name.text == _platform.label) _name.text = platform.label;
    _platform = platform;
    failure = null;
  });

  /// Lo que falta, para no gastar un viaje. Quien decide es la nube.
  String? _missing() {
    if (widget.channel == null && _name.text.trim().length < 2) return 'Ponle un nombre para reconocerlo.';
    if (_platform.asksUrl && !RegExp(r'^rtmps?://\S+$').hasMatch(_url.text.trim())) {
      return 'La dirección empieza por rtmp:// o rtmps:// y no lleva espacios.';
    }
    final String key = _key.text.trim();
    return key.isEmpty || key.contains(RegExp(r'\s')) ? 'Pega la clave entera, sin espacios.' : null;
  }

  Future<void> _save() async {
    final Channel? channel = widget.channel;
    final ChannelTarget target = ChannelTarget(key: _key.text, url: _platform.asksUrl ? _url.text : '');
    final Channel? saved = await ask(() {
      if (_missing() case final String problem) throw CloudFailure('incomplete', problem);
      return channel == null
          ? widget.cloud.connectChannel(widget.org.id, _platform, _name.text, target)
          : widget.cloud.changeTarget(widget.org.id, channel.id, target);
    });
    if (saved != null && mounted) Navigator.of(context).pop(saved);
  }

  Future<void> _link() async {
    final OpenSignIn open = widget.openSignIn ?? CaptureHostApi().openSignIn;
    final List<Channel>? made = await ask(() => linkAccount(widget.cloud, widget.org.id, _platform, open));
    if (made case [final Channel first, ...] when mounted) Navigator.of(context).pop(first);
  }

  List<Widget> _byAccount((String, String) guide) => <Widget>[
    CloudText(guide.$1),
    if (failure case final CloudFailure problem) ...<Widget>[
      const SizedBox(height: 14),
      AccountMessage(problem.message, bad: true),
    ],
    const SizedBox(height: 20),
    ZeroButton.primary(
      label: busy ? 'Un momento…' : 'Conectar con ${_platform.label}',
      onPressed: busy ? null : _link,
      height: ZeroMetrics.primaryHeight,
    ),
    const SizedBox(height: 10),
    ZeroButton.secondary(
      label: 'Prefiero pegar la clave',
      onPressed: busy ? null : () => setState(() => _byHand = true),
    ),
    const SizedBox(height: 20),
    CloudText(guide.$2),
  ];

  @override
  Widget build(BuildContext context) {
    final Channel? channel = widget.channel;
    final (String, String)? account = channel == null && !_byHand && widget.accounts.contains(_platform)
        ? accountGuide[_platform]
        : null;
    return CloudPage(
      title: channel == null ? 'Conectar un canal' : channel.name,
      children: <Widget>[
        if (channel == null) ...<Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final ChannelPlatform platform in ChannelPlatform.values)
                ZeroPill(
                  label: platform.label,
                  selected: platform == _platform,
                  expand: false,
                  onTap: busy ? null : () => _choose(platform),
                ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        ...account == null ? _byKey(channel) : _byAccount(account),
      ],
    );
  }

  List<Widget> _byKey(Channel? channel) => <Widget>[
    CloudText(channelGuide[_platform]!),
    const SizedBox(height: 20),
    if (channel == null) ...<Widget>[
      AccountField(key: const Key('nombre'), controller: _name, label: 'Nombre', enabled: !busy),
      const SizedBox(height: 10),
    ],
    if (_platform.asksUrl) ...<Widget>[
      AccountField(
        key: const Key('direccion'),
        controller: _url,
        label: 'URL del servidor',
        enabled: !busy,
        keyboardType: TextInputType.url,
      ),
      const SizedBox(height: 10),
    ],
    AccountField(
      key: const Key('clave'),
      controller: _key,
      label: 'Clave',
      enabled: !busy,
      obscure: _hidden,
      onToggleObscure: () => setState(() => _hidden = !_hidden),
      onSubmitted: _save,
    ),
    if (failure case final CloudFailure problem) ...<Widget>[
      const SizedBox(height: 14),
      AccountMessage(problem.message, bad: true),
    ],
    const SizedBox(height: 18),
    ZeroButton.primary(
      label: busy ? 'Un momento…' : 'Guardar y probar',
      onPressed: busy ? null : _save,
      height: ZeroMetrics.primaryHeight,
    ),
    const SizedBox(height: 14),
    const CloudText('La clave se guarda cifrada en Zero y no vuelve a este iPhone.'),
  ];
}
