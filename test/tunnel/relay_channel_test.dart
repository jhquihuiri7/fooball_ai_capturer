/// Lo que se lee de cada canal, con lo que de verdad dijo FFmpeg 6.1.1 en cada fallo.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/tunnel/relay_channel.dart';

Map<String, Object?> destino(
  String status, {
  String name = 'youtube',
  String label = 'rtmps://a.rtmps.youtube.com/live2/****',
  bool onAir = true,
}) => <String, Object?>{'name': name, 'label': label, 'on_air': onAir, 'status': status};

void main() {
  RelayChannel canal(String status, {bool onAir = true}) =>
      RelayChannel.listFrom(<Object?>[destino(status, onAir: onAir)]).single;

  test('los estados fijos del relé', () {
    expect(canal('emitiendo').health, RelayHealth.live);
    expect(canal('emitiendo').text, 'Al aire');
    expect(canal('conectando').text, 'Conectando…');
    expect(canal('en espera', onAir: false).text, 'En espera');
    expect(canal('en espera').text, 'Arrancando…');
    expect(canal('no responde').text, 'El servidor no contesta por este canal.');
    expect(canal('no responde').health, RelayHealth.failing);
  });

  const Map<String, String> caidas = <String, String>{
    'Error opening output files: Operation not permitted': 'no acepta la clave',
    'Error opening output files: Connection refused': 'No se llega a la plataforma',
    'Error opening output files: Connection timed out': 'No se llega a la plataforma',
    'Error opening output files: Input/output error': 'revisa la clave y la dirección',
    '[out#0/flv @ 0x5626e7186780] Error closing file: Broken pipe': 'cortó el directo',
    '[out#0/flv @ 0x5626e7186780] Error closing file: Connection reset by peer': 'cortó el directo',
    'Error opening input files: Server returned 404 Not Found': 'No llega el video del iPhone',
    'el panel dejo de publicar (fuera del aire o parado)': 'No llega el video del iPhone',
    'la fuente no trae audio: use --audio silence': 'sin sonido',
    'ffmpeg murio por SIGSEGV (fallo de segmentacion), sin decir nada': 'Falló la conexión',
  };
  for (final MapEntry<String, String> c in caidas.entries) {
    test('«${c.key}»', () {
      final RelayChannel caido = canal('caido (${c.key})');
      expect(caido.health, RelayHealth.failing);
      expect(caido.text, allOf(contains(c.value), endsWith('Se vuelve a intentar solo.')));
    });
  }

  test('se llama como su plataforma, y dos iguales llevan número', () {
    final List<RelayChannel> canales = RelayChannel.listFrom(<Object?>[
      destino('emitiendo', name: '0a1b'),
      destino('emitiendo', name: '2c3d'),
      destino('emitiendo', name: '4e5f', label: 'rtmp://push-l1.tiktokcdn.com/stage/****'),
      destino('emitiendo', name: '6a7b', label: 'rtmps://live-api-s.facebook.com:443/rtmp/****'),
      destino('emitiendo', name: 'kick', label: 'rtmps://ingest.kick.ejemplo/app/****'),
      destino('emitiendo', name: 'facebook', label: ''),
    ]);
    expect(canales.map((RelayChannel c) => c.title), <String>[
      'YouTube',
      'YouTube 2',
      'TikTok',
      'Facebook',
      'ingest.kick.ejemplo',
      'Facebook 2',
    ]);
  });
}
