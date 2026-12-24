/// Cómo va cada canal, en palabras claras (C-06).
///
/// Lo cuenta el relé del servidor en `relay_state` (NUBE-21): un estado fijo o, si se cayó, la última
/// línea de FFmpeg entre paréntesis (`tools/stream_relay.py` de football-ai). Las frases salen de lo
/// que dijo FFmpeg 6.1.1, el del servidor, al provocarle cada fallo.
library;

enum RelayHealth { waiting, connecting, live, failing }

class RelayChannel {
  const RelayChannel({required this.title, required this.onAir, required this.status});

  /// Los de un `relay_state`, que ya pasó por la comprobación del túnel. Dos de la misma plataforma
  /// se distinguen con un número.
  static List<RelayChannel> listFrom(List<Object?> destinations) {
    final Map<String, int> seen = <String, int>{};
    return <RelayChannel>[
      for (final Object? d in destinations)
        if (d case {
          'name': final String name,
          'label': final String label,
          'on_air': final bool onAir,
          'status': final String status,
        })
          RelayChannel(
            title: _numbered(_platform(name, label), seen),
            onAir: onAir,
            status: status,
          ),
    ];
  }

  final String title;

  /// Lo que se pidió. [health] es lo que de verdad pasa.
  final bool onAir;
  final String status;

  RelayHealth get health => switch (status) {
    'emitiendo' => RelayHealth.live,
    'conectando' => RelayHealth.connecting,
    'en espera' || 'parado' => RelayHealth.waiting,
    _ => RelayHealth.failing,
  };

  String get text => switch (health) {
    RelayHealth.live => 'Al aire',
    RelayHealth.connecting => 'Conectando…',
    RelayHealth.waiting => onAir ? 'Arrancando…' : 'En espera',
    RelayHealth.failing when status == 'no responde' => 'El servidor no contesta por este canal.',
    RelayHealth.failing => '${_why(status.toLowerCase())} Se vuelve a intentar solo.',
  };

  static String _why(String status) {
    bool says(List<String> marks) => marks.any(status.contains);
    if (says(<String>['dejo de publicar', 'opening input', '404 not found'])) return 'No llega el video del iPhone.';
    if (says(<String>['no trae audio'])) return 'El video llega sin sonido.';
    if (says(<String>['not permitted', 'authentication', 'unauthorized', 'forbidden'])) {
      return 'La plataforma no acepta la clave: cámbiala en Canales.';
    }
    if (says(<String>['broken pipe', 'reset by peer', 'end of file'])) return 'La plataforma cortó el directo.';
    if (says(<String>['refused', 'timed out', 'unreachable', 'no route'])) return 'No se llega a la plataforma.';
    // Vale para un nombre que no existe y para quien cuelga al ver la clave: no se distinguen.
    if (says(<String>['input/output error'])) {
      return 'No se pudo entrar en la plataforma: revisa la clave y la dirección.';
    }
    return 'Falló la conexión con la plataforma.';
  }

  /// De la dirección, que llega con la clave tapada. Un canal de la nube se llama como su documento,
  /// que no dice nada a nadie.
  static String _platform(String name, String label) {
    final String host = Uri.tryParse(label)?.host ?? '';
    for (final (String mark, String title) in const <(String, String)>[
      ('youtube', 'YouTube'),
      ('facebook', 'Facebook'),
      ('tiktok', 'TikTok'),
    ]) {
      if (host.contains(mark) || name == mark) return title;
    }
    return host.isEmpty ? name : host;
  }

  static String _numbered(String title, Map<String, int> seen) {
    final int count = seen.update(title, (int n) => n + 1, ifAbsent: () => 1);
    return count == 1 ? title : '$title $count';
  }
}
