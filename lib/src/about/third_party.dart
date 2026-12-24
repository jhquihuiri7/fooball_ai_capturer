/// Lo que Zero lleva dentro de otros y no llega por un paquete de Dart, con su licencia (IOS-136).
/// La de cada paquete de Dart, y la de Flutter, ya las junta Flutter.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ThirdParty {
  const ThirdParty(this.names, this.asset, {this.note});

  final List<String> names;

  /// El texto de su licencia, tal como lo publica su autor.
  final String asset;

  /// Lo que esa licencia pide decir además de su texto.
  final String? note;
}

const List<ThirdParty> thirdParty = <ThirdParty>[
  ThirdParty(<String>['HaishinKit'], 'assets/licencias/haishinkit.txt'),
  ThirdParty(<String>['Logboard'], 'assets/licencias/logboard.txt'),
  ThirdParty(
    <String>['SRT'],
    'ios/ZeroKit/Frameworks/licenses/libsrt-1.5.7-MPL-2.0.txt',
    note: 'Zero lo usa sin cambios. Su código fuente está en github.com/Haivision/srt, en las versiones 1.5.4 y 1.5.7.',
  ),
  ThirdParty(<String>[
    'Mbed TLS',
    'OpenSSL',
    'Firebase',
    'GoogleSignIn',
    'AppAuth',
    'GTMAppAuth',
    'GTMSessionFetcher',
    'App Check',
    'Promises',
    'RecaptchaInterop',
    'MobileNetV4',
  ], 'assets/licencias/apache-2.0.txt'),
  ThirdParty(<String>['GoogleUtilities'], 'assets/licencias/googleutilities.txt'),
  ThirdParty(<String>['Archivo'], 'assets/fonts/OFL-Archivo.txt'),
  ThirdParty(<String>['IBM Plex Sans', 'IBM Plex Mono'], 'assets/fonts/OFL-IBMPlex.txt'),
  ThirdParty(<String>['Barlow Condensed'], 'assets/fonts/OFL-BarlowCondensed.txt'),
  ThirdParty(<String>['Inter'], 'assets/fonts/OFL-Inter.txt'),
  ThirdParty(<String>['Fotos del detector de jugadores'], 'assets/licencias/fotos-del-detector.txt'),
];

/// Para `LicenseRegistry.addLicense`: solo se leen si alguien abre las licencias.
Stream<LicenseEntry> thirdPartyLicenses() async* {
  for (final ThirdParty piece in thirdParty) {
    final String text = await rootBundle.loadString(piece.asset, cache: false);
    yield LicenseEntryWithLineBreaks(piece.names, <String>[?piece.note, text].join('\n\n'));
  }
}
