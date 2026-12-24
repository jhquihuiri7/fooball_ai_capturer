/// La lista previa (A-04): qué se lee según la red, la batería y los canales.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/preflight.dart';
import 'package:football_ai_capture/src/tunnel/relay_channel.dart';

void main() {
  PreflightCheck internet(String json, {bool hd = true, bool canLower = true}) =>
      UplinkReading.fromJson(json)!.check(hd: hd, canLower: canLower);
  String midio(int bps, int steps, {double resent = 0.01}) =>
      '{"confirmed_bps":$bps,"steps_passed":$steps,"resent":$resent,"rtt_ms":101.5}';

  group('la subida', () {
    test('cabe', () {
      final PreflightCheck c = internet(midio(6800000, 3));
      expect((c.text, c.state), ('bien: cabe a 1080p', CheckState.ok));
      expect(internet(midio(3400000, 3), hd: false).text, 'bien: cabe a 720p');
    });

    test('cabe, pero pierde demasiado', () {
      final PreflightCheck c = internet(midio(6400000, 3, resent: 0.148));
      expect((c.text, c.state), ('Cabe a 1080p, pero la red pierde el 15 %: puede cortarse.', CheckState.bad));
    });

    test('no cabe: dice cuánto sube y qué hacer', () {
      expect(internet(midio(5910000, 2)).text, 'Sube 5,9 Mbit/s y 1080p pide 6,9. Con 720p irá firme.');
      expect(
        internet(midio(5910000, 2), canLower: false).text,
        endsWith('La calidad bajará a ratos.'),
        reason: 'con dos iPhone no hay 720p',
      );
      expect(internet(midio(1150000, 0)).text, endsWith('Habrá cortes: busca otra red.'));
      expect(internet(midio(1900000, 1), hd: false).text, 'Sube 1,9 Mbit/s y 720p pide 3,5. Habrá cortes: busca otra red.');
      expect(internet(midio(1150000, 0)).state, CheckState.bad);
    });

    test('no llega, no lo aceptan o se corta', () {
      expect(internet('{"error":"unreachable"}').text, contains('no deja llegar al servidor'));
      expect(internet('{"error":"rejected"}').text, contains('no acepta este iPhone'));
      expect(internet('{"error":"broken"}').text, contains('va y viene'));
      expect(UplinkReading.fromJson('{}'), isNull);
    });
  });

  test('la subida se mide sola una vez, y otra al pedirlo', () async {
    final List<Completer<String>> pedidas = <Completer<String>>[];
    final UplinkMeter meter = UplinkMeter(() {
      pedidas.add(Completer<String>());
      return pedidas.last.future;
    });
    int avisos = 0;
    meter.addListener(() => avisos += 1);
    PreflightCheck fila() => meter.check(hd: true, canLower: true);
    expect(fila().text, 'sin medir');

    meter
      ..start()
      ..start();
    unawaited(meter.measure());
    expect((pedidas.length, fila().text), (1, 'midiendo la subida…'));
    pedidas.single.complete(midio(6800000, 3));
    await Future<void>.delayed(Duration.zero);
    expect((avisos, fila().state), (2, CheckState.ok));

    // EMITIR cortó la segunda: vale la de antes.
    unawaited(meter.measure());
    pedidas.last.complete('{}');
    await Future<void>.delayed(Duration.zero);
    expect(fila().state, CheckState.ok);

    unawaited(meter.measure());
    pedidas.last.completeError(Exception('sin nativo'));
    await Future<void>.delayed(Duration.zero);
    expect((meter.measuring, fila().state), (false, CheckState.ok));

    // Se cierra la cámara a mitad: nadie escucha ya.
    unawaited(meter.measure());
    meter.dispose();
    pedidas.last.complete(midio(1000000, 0));
    await Future<void>.delayed(Duration.zero);
  });

  test('la batería: solo es un problema cuando queda muy poca', () {
    expect((batteryCheck(0.92).text, batteryCheck(0.92).state), ('92 %', CheckState.ok));
    expect((batteryCheck(0.55).text, batteryCheck(0.55).state), ('55 % · sin cargador no llega al final', CheckState.note));
    expect(batteryCheck(0.2).state, CheckState.bad);
  });

  test('los canales: por dónde sale, o el que falla', () {
    List<RelayChannel> canales(List<(String, String)> de) => RelayChannel.listFrom(<Object?>[
      for (final (String nombre, String estado) in de)
        <String, Object?>{'name': nombre, 'label': '', 'on_air': false, 'status': estado},
    ]);
    expect(channelsCheck(const <RelayChannel>[]), isNull);
    expect(channelsCheck(canales(<(String, String)>[('youtube', 'en espera')]))!.text, 'YouTube');
    final PreflightCheck tres = channelsCheck(
      canales(<(String, String)>[('youtube', 'en espera'), ('facebook', 'en espera'), ('tiktok', 'en espera')]),
    )!;
    expect((tres.text, tres.state), ('YouTube, Facebook y TikTok', CheckState.ok));
    final PreflightCheck falla = channelsCheck(
      canales(<(String, String)>[('youtube', 'en espera'), ('tiktok', 'no responde')]),
    )!;
    expect((falla.text, falla.state), ('TikTok: El servidor no contesta por este canal.', CheckState.bad));
  });
}
