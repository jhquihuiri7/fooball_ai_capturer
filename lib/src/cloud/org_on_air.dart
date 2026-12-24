/// La organización que transmite, para la cámara (A-05).
library;

import 'package:football_ai_capture/src/cloud/zero_cloud.dart';

class OrgOnAir {
  const OrgOnAir(this.org, {this.replaceServer});

  final Org org;

  /// Enciende otro servidor si el del partido muere. Con un QR Soporte no lo hay: no lo encendió la nube.
  final Future<void> Function()? replaceServer;
}
