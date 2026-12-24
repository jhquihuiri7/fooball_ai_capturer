/// El logo de cada organización, guardado en el iPhone: que en la cancha esté, y que sea el suyo.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/brand_shelf.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';

import 'fake_zero_cloud.dart';

const String una = '00112233445566aa', otra = '99887766554433bb';

Org org(String id, String? logo) => Org(id: id, name: 'Liga', isOwner: true, brand: OrgBrand(logo: logo));

void main() {
  late Directory dir;
  late BrandShelf shelf;
  late FakeZeroCloud cloud;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('marcas');
    addTearDown(() => dir.deleteSync(recursive: true));
    shelf = BrandShelf(Directory('${dir.path}/marcas'));
    cloud = FakeZeroCloud();
  });
  List<String> guardados() =>
      shelf.directory.listSync().map((FileSystemEntity f) => f.uri.pathSegments.last).toList()..sort();

  test('se baja una vez, y otra solo cuando cambia', () async {
    expect(shelf.logoOf(org('a1', una)), isNull);
    await shelf.keep(cloud, org('a1', una));
    await shelf.keep(cloud, org('a1', una));
    expect(cloud.calls, <String>['logo a1']);
    expect(shelf.logoOf(org('a1', una))!.readAsBytesSync(), <int>[1, 2, 3]);

    cloud.png = <int>[4];
    await shelf.keep(cloud, org('a1', otra));
    expect(shelf.logoOf(org('a1', otra))!.readAsBytesSync(), <int>[4]);
    expect(guardados(), <String>['a1-$otra.png'], reason: 'el de antes se tira');
  });

  test('cada organización tiene el suyo', () async {
    await shelf.keep(cloud, org('a1', una));
    expect(shelf.logoOf(org('b2', una)), isNull);
    // «a1» no es el principio de «a12»: no es la misma.
    expect(shelf.logoOf(org('a', una)), isNull);
  });

  test('sin internet sigue el de antes, y sin logo no hay ninguno', () async {
    await shelf.keep(cloud, org('a1', una));
    cloud.fail = const CloudFailure.offline();
    await shelf.keep(cloud, org('a1', otra));
    expect(shelf.logoOf(org('a1', otra))!.path, endsWith('$una.png'));
    await shelf.keep(cloud, org('a1', null));
    expect(shelf.logoOf(org('a1', null)), isNull);
    expect(guardados(), isEmpty);
  });

  test('un identificador raro no sale de la carpeta', () async {
    await shelf.keep(cloud, org('../a1', una));
    expect(cloud.calls, isEmpty);
    expect(OrgBrand.fromJson(<String, Object?>{'logo': '../../x'}).logo, isNull);
  });
}
