/// Conectar un canal con su cuenta: lo que vuelve de la página va a la nube, y nada más.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/account_link.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';

import 'fake_zero_cloud.dart';

void main() {
  final Channel canal = Channel(
    id: 'c1',
    platform: ChannelPlatform.youtube,
    name: 'Liga',
    host: '',
    keySince: DateTime(2026, 12, 24),
    byAccount: true,
  );

  late FakeZeroCloud cloud;
  final List<String> opened = <String>[];
  setUp(() {
    cloud = FakeZeroCloud()..linked = <Channel>[canal];
    opened.clear();
  });

  Future<List<Channel>> conectar(String vuelta) => linkAccount(cloud, 'a1', ChannelPlatform.youtube, (
    String url,
    String scheme,
  ) async {
    opened.add('$scheme $url');
    return vuelta;
  });

  test('el código y el estado llegan a la nube tal como vinieron', () async {
    final List<Channel> made = await conectar('zero-canal://vuelta?state=ab%2Dc_1&code=4%2F0Ab%2Bcd&scope=x');
    expect(made, <Channel>[canal]);
    expect(opened, <String>['zero-canal https://youtube.ejemplo/permiso']);
    expect(cloud.calls, <String>['pedir-permiso a1 youtube', 'vuelta a1 ab-c_1 4/0Ab+cd']);
  });

  test('cerrar la página o decir que no, no es un error', () async {
    expect(await conectar(''), isEmpty);
    expect(await conectar('zero-canal://vuelta?error=access_denied&state=x'), isEmpty);
    expect(cloud.calls, <String>['pedir-permiso a1 youtube', 'pedir-permiso a1 youtube']);
  });

  test('lo demás se dice, y no llega a la nube', () async {
    final Matcher falla = throwsA(isA<CloudFailure>().having((CloudFailure e) => e.code, 'code', 'sign_in'));
    await expectLater(conectar('zero-canal://vuelta?error=server_error&state=x'), falla);
    await expectLater(conectar('zero-canal://vuelta?code=sin-estado'), falla);
    await expectLater(
      linkAccount(cloud, 'a1', ChannelPlatform.youtube, (_, _) async => throw const FormatException('nativo')),
      falla,
    );
    expect(cloud.calls, everyElement(startsWith('pedir-permiso')));
  });
}
