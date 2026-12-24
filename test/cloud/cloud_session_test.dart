/// De qué organización es quien entró: que se recuerde sin internet y que nadie vea la de otro.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/account/account_service.dart';
import 'package:football_ai_capture/src/cloud/brand_shelf.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../account/fake_account_service.dart';
import 'fake_zero_cloud.dart';

const AccountUser ana = FakeAccountService.ana;
const AccountUser luis = AccountUser(id: '2', provider: AccountProvider.google);

/// Deja que termine lo que no espera a nadie.
Future<void> reposo() => Future<void>.delayed(Duration.zero);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<CloudSession> abrir(FakeAccountService account, FakeZeroCloud cloud) async {
    final CloudSession session = CloudSession(account, cloud);
    addTearDown(session.dispose);
    await reposo();
    return session;
  }

  test('sin cuenta no se pregunta nada', () async {
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[FakeZeroCloud.liga]);
    final CloudSession session = await abrir(FakeAccountService(), cloud);
    expect(session.step, CloudStep.signedOut);
    expect(cloud.calls, isEmpty);
  });

  test('al entrar pregunta, y se queda en la primera', () async {
    final FakeAccountService account = FakeAccountService();
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[FakeZeroCloud.liga, FakeZeroCloud.club])..gate = Completer<void>();
    final CloudSession session = await abrir(account, cloud);
    account.user.value = ana;
    await reposo();
    expect(session.step, CloudStep.loading);
    cloud.gate!.complete();
    await reposo();
    expect(session.step, CloudStep.ready);
    expect(session.org?.name, 'Liga Barrial');
    expect(session.orgs, hasLength(2));
  });

  test('sin organización lo dice, y al aceptar la invitación entra en ella', () async {
    final FakeZeroCloud cloud = FakeZeroCloud();
    final CloudSession session = await abrir(FakeAccountService(signedIn: ana), cloud);
    expect(session.step, CloudStep.noOrg);
    await session.acceptInvitation('enlace');
    expect(session.step, CloudStep.ready);
    expect(session.org?.name, 'Club Norte');
    await session.createOrg('La mía');
    expect(session.org?.name, 'La mía');
    expect(session.orgs, hasLength(2));
    expect(cloud.calls, <String>['organizaciones', 'entrar enlace', 'crear La mía']);
  });

  test('al elegir una organización se baja su logo, con internet y no en la cancha', () async {
    final Directory dir = Directory.systemTemp.createTempSync('marcas');
    addTearDown(() => dir.deleteSync(recursive: true));
    const Org club = Org(id: 'b2', name: 'Club', isOwner: false, brand: OrgBrand(logo: '00112233445566aa'));
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[FakeZeroCloud.liga, club]);
    final CloudSession session = CloudSession(FakeAccountService(signedIn: ana), cloud, shelf: BrandShelf(dir));
    addTearDown(session.dispose);
    await reposo();
    expect(cloud.calls, <String>['organizaciones'], reason: 'la primera no tiene');
    session.choose(club);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(cloud.calls.last, 'logo b2');
    expect(session.shelf!.logoOf(club), isNotNull);
  });

  test('al cambiar la marca la usa ya, y la recuerda', () async {
    final FakeAccountService account = FakeAccountService(signedIn: ana);
    final CloudSession session = await abrir(account, FakeZeroCloud(<Org>[FakeZeroCloud.liga, FakeZeroCloud.club]));
    await session.setColours(session.org!, 0xFFE3141F, null);
    await session.setLogo(session.org!, <int>[1, 2]);
    const OrgBrand puesta = OrgBrand(primary: 0xFFE3141F, logo: 'aabbccdd');
    expect(session.org!.brand, puesta);
    expect(session.orgs.map((Org o) => o.brand), <OrgBrand>[puesta, const OrgBrand()]);
    await reposo();
    final CloudSession otra = await abrir(account, FakeZeroCloud()..fail = const CloudFailure.offline());
    expect(otra.org!.brand, puesta);
  });

  test('sin internet abre con la última que se eligió', () async {
    final FakeAccountService account = FakeAccountService(signedIn: ana);
    final CloudSession antes = await abrir(account, FakeZeroCloud(<Org>[FakeZeroCloud.liga, FakeZeroCloud.club]));
    antes.choose(FakeZeroCloud.club);
    await reposo();

    final FakeZeroCloud cloud = FakeZeroCloud()..fail = const CloudFailure.offline();
    final CloudSession session = await abrir(account, cloud);
    expect(session.step, CloudStep.ready);
    expect(session.org?.id, 'b2');
    expect(session.org?.isOwner, isFalse);
    expect(session.failure?.code, 'offline');

    // Ya no es de ella: en cuanto la nube contesta, se nota.
    cloud
      ..fail = null
      ..mine = <Org>[FakeZeroCloud.liga];
    await session.refresh();
    expect(session.org?.id, 'a1');
    expect(session.failure, isNull);
  });

  test('sin internet y sin nada guardado, dice por qué', () async {
    final FakeZeroCloud cloud = FakeZeroCloud()..fail = const CloudFailure.offline();
    final CloudSession session = await abrir(FakeAccountService(signedIn: ana), cloud);
    expect(session.step, CloudStep.failed);
    expect(session.failure?.message, contains('No hay conexión'));
  });

  test('otra persona en el mismo iPhone no ve la organización de la anterior', () async {
    final FakeAccountService account = FakeAccountService(signedIn: ana);
    final FakeZeroCloud cloud = FakeZeroCloud(<Org>[FakeZeroCloud.liga]);
    final CloudSession session = await abrir(account, cloud);
    expect(session.org?.id, 'a1');

    final Completer<void> lenta = cloud.gate = Completer<void>();
    unawaited(session.refresh());
    cloud
      ..gate = null
      ..mine = const <Org>[];
    account.user.value = luis;
    await reposo();
    expect(session.step, CloudStep.noOrg);
    // La respuesta que pidió Ana llega cuando ya entró Luis.
    lenta.complete();
    await reposo();
    expect(session.step, CloudStep.noOrg);

    account.user.value = null;
    await reposo();
    expect(session.step, CloudStep.signedOut);
    expect((await SharedPreferences.getInstance()).getString(cloudOrgKey), isNull);
  });
}
