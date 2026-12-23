import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/tunnel/tunnel_v1.dart';

/// Los dorados del túnel (NUBE-05): los mismos que comprueba el VPS.
void main() {
  final Map<String, Object?> dorado =
      jsonDecode(File('test/golden/tunnel.json').readAsStringSync()) as Map<String, Object?>;
  final List<Map<String, Object?>> casos = (dorado['cases']! as List<Object?>).cast<Map<String, Object?>>();

  for (final Map<String, Object?> caso in casos.where((Map<String, Object?> c) => c['fn'] == 'tunnel.parse')) {
    test('${caso['name']}', () {
      final Map<String, Object?> entra = caso['inputs']! as Map<String, Object?>;
      final Map<String, Object?> sale = caso['expected']! as Map<String, Object?>;
      final Object trama = entra['text'] ?? base64Decode(entra['binary_b64']! as String);
      final TunnelSender quien = TunnelSender.values.byName(entra['sender']! as String);
      final Object? error = sale['error'];
      if (error is Map<String, Object?>) {
        expect(
          () => parseTunnel(trama, sender: quien),
          throwsA(
            isA<TunnelError>()
                .having((TunnelError e) => e.code, 'code', error['code'])
                .having((TunnelError e) => e.field, 'field', error['field'])
                .having((TunnelError e) => e.replyTo, 'reply_to', error['reply_to']),
          ),
        );
        return;
      }
      final TunnelMessage m = parseTunnel(trama, sender: quien);
      expect(m.toJson(), sale['message']);
      if (sale['jpeg_b64'] case final String jpeg) {
        expect(m.jpeg, base64Decode(jpeg));
      }
      // Ida y vuelta: lo que se escribe se lee igual.
      final TunnelMessage otra = parseTunnel(encodeTunnel(m, sender: quien), sender: quien);
      expect(otra.toJson(), sale['message']);
      expect(otra.jpeg, m.jpeg);
    });
  }

  test('los cierres', () {
    final Map<String, Object?> sale =
        casos.firstWhere((Map<String, Object?> c) => c['fn'] == 'tunnel.close')['expected']! as Map<String, Object?>;
    expect(sale['codes'], <String, Object?>{
      'token': TunnelClose.token,
      'scope': TunnelClose.scope,
      'replaced': TunnelClose.replaced,
      'term': TunnelClose.term,
      'match_closed': TunnelClose.matchClosed,
      'protocol': TunnelClose.protocol,
      'too_large': TunnelClose.tooLarge,
    });
    expect(termReason(3), sale['term_reason']);
    expect(termOfReason(sale['term_reason']! as String), sale['term_back']);
    expect(termOfReason('otra cosa'), isNull);
    expect(tunnelCloseReasonMaxBytes, sale['reason_max_bytes']);
  });
}
