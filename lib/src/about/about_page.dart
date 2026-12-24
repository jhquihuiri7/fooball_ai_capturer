/// Los términos, la privacidad y las licencias (IOS-136). Apple pide que la política de privacidad se
/// pueda leer desde la app, y las licencias de lo que Zero lleva de otros, que se enseñen.
library;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:football_ai_capture/src/account/firebase_account_service.dart' show readAccountConfig;
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_mark.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

/// Cómo se llama, desde donde se abre.
const String aboutLabel = 'Términos, privacidad y licencias';

/// Dónde está publicada la web de Zero, sin «https://», y qué versión es esta. Las dos vienen de
/// Info.plist. Mientras la web no esté publicada va vacía, y entonces no se enlaza a nada.
Future<({String site, String version})> readAbout() async {
  final Map<String, String>? config = await readAccountConfig();
  return (site: config?['site']?.trim() ?? '', version: config?['version']?.trim() ?? '');
}

class AboutPage extends StatefulWidget {
  const AboutPage({this.openLink, super.key});

  /// Inyectable para los tests. Sin nada, Safari.
  final Future<void> Function(String url)? openLink;

  static void open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutPage()));

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _site = '';
  String _version = '';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ({String site, String version}) about = await readAbout();
    if (!mounted) return;
    setState(() {
      _site = about.site;
      _version = about.version;
    });
  }

  Future<void> _open(String page) async {
    bool failed = false;
    try {
      await (widget.openLink ?? CaptureHostApi().openInBrowser)(Uri.https(_site, page).toString());
    } on PlatformException {
      failed = true;
    }
    if (mounted) setState(() => _failed = failed);
  }

  void _licenses() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => Localizations.override(
          context: context,
          delegates: const <LocalizationsDelegate<Object?>>[_InSpanish()],
          child: LicensePage(applicationName: 'Zero', applicationVersion: _version),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle small = ZeroType.plex(size: 14, weight: FontWeight.w400, color: ZeroColors.inkTertiary);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ZeroColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Acerca de Zero',
          style: ZeroType.archivo(size: 20, weight: FontWeight.w600, color: ZeroColors.ink),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(ZeroMetrics.gutter),
          children: <Widget>[
            const Align(alignment: Alignment.centerLeft, child: ZeroLockup(diameter: 30)),
            if (_version.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text('Versión $_version', style: small),
            ],
            const SizedBox(height: 24),
            if (_site.isNotEmpty) ...<Widget>[
              ZeroButton.secondary(label: 'Términos', onPressed: () => _open('terminos.html')),
              const SizedBox(height: 10),
              ZeroButton.secondary(label: 'Política de privacidad', onPressed: () => _open('privacidad.html')),
              const SizedBox(height: 10),
            ],
            ZeroButton.secondary(label: 'Licencias', onPressed: _licenses),
            const SizedBox(height: 24),
            Text(
              _failed
                  ? 'No pudimos abrir Safari. La página es $_site.'
                  : 'Si algo no funciona, escribe a developer@logicielapplab.com y di qué versión tienes.',
              style: small,
            ),
          ],
        ),
      ),
    );
  }
}

/// La página de licencias es la de Flutter: esto solo la pone en español.
class _InSpanish extends LocalizationsDelegate<MaterialLocalizations> {
  const _InSpanish();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture<MaterialLocalizations>(const _SpanishLabels());

  @override
  bool shouldReload(_InSpanish old) => false;
}

class _SpanishLabels extends DefaultMaterialLocalizations {
  const _SpanishLabels();

  @override
  String get licensesPageTitle => 'Licencias';

  @override
  String licensesPackageDetailText(int licenseCount) =>
      licenseCount == 1 ? '1 licencia' : '$licenseCount licencias';

  @override
  String get backButtonTooltip => 'Volver';
}
