/// En qué organización está quien entró, y qué le falta para usar la nube (A-01).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:football_ai_capture/src/account/account_service.dart';
import 'package:football_ai_capture/src/account/firebase_account_service.dart' show readAccountConfig;
import 'package:football_ai_capture/src/cloud/broadcast_desk.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';

/// La última organización elegida y de quién es: la app abre con ella aunque no haya internet.
const String cloudOrgKey = 'cloud.org';

/// La nube de esta compilación, o `null` si no dice con cuál habla.
Future<ZeroCloud?> openZeroCloud(AccountService account) async {
  final String host = (await readAccountConfig())?['cloudHost']?.trim() ?? '';
  if (host.isEmpty) return null;
  return HttpZeroCloud(Uri.https(host), ({required bool fresh}) async {
    try {
      return await account.idToken(fresh: fresh);
    } on AccountFailure catch (e) {
      throw e.kind == AccountFailureKind.network ? const CloudFailure.offline() : const CloudFailure.signedOut();
    }
  });
}

enum CloudStep {
  /// Sin cuenta: la nube no se usa.
  signedOut,

  /// Preguntando, sin nada guardado de otra vez.
  loading,

  /// La nube no contestó y no hay nada guardado. [CloudSession.failure] dice por qué.
  failed,

  /// Con cuenta y sin organización: le falta una invitación.
  noOrg,
  ready,
}

class CloudSession extends ChangeNotifier {
  CloudSession(this.account, this.cloud) {
    account.user.addListener(_userChanged);
    _userChanged();
  }

  final AccountService account;
  final ZeroCloud cloud;

  String? _uid;
  Org? _org;
  BroadcastDesk? _desk;
  List<Org>? _orgs;
  CloudFailure? _failure;
  bool _disposed = false;

  /// La organización con la que se trabaja.
  Org? get org => _org;

  /// La transmisión en marcha de [org].
  BroadcastDesk? get desk => _desk;

  /// Todas las suyas. Vacía hasta que conteste la nube.
  List<Org> get orgs => _orgs ?? const <Org>[];
  CloudFailure? get failure => _failure;

  CloudStep get step {
    if (_uid == null) return CloudStep.signedOut;
    if (_org != null) return CloudStep.ready;
    if (_orgs != null) return CloudStep.noOrg;
    return _failure == null ? CloudStep.loading : CloudStep.failed;
  }

  Future<void> _userChanged() async {
    final String? uid = account.user.value?.id;
    if (uid == _uid) return;
    _uid = uid;
    _orgs = null;
    _set(null);
    if (uid == null) return _save(null, null);
    final Org? saved = await _saved(uid);
    if (uid != _uid) return;
    _set(saved);
    await refresh();
  }

  /// Pregunta otra vez. Si la nube no contesta, se queda con lo último que se supo.
  Future<void> refresh() async {
    final String? uid = _uid;
    if (uid == null) return;
    _failure = null;
    _changed();
    try {
      final List<Org> found = await cloud.orgs();
      // Mientras contestaba pudo entrar otra persona.
      if (uid != _uid) return;
      _orgs = found;
      _use(found.where((Org o) => o.id == _org?.id).firstOrNull ?? found.firstOrNull);
    } on CloudFailure catch (e) {
      if (uid != _uid) return;
      _failure = e;
      _changed();
    }
  }

  /// Entra en una organización con el enlace que le mandaron, y se queda en ella.
  Future<void> acceptInvitation(String link) async => _entered(await cloud.acceptInvitation(link));

  Future<void> createOrg(String name) async => _entered(await cloud.createOrg(name));

  void choose(Org org) => _use(org);

  /// Otro correo para confirmar la dirección: la nube no acepta invitaciones sin eso.
  Future<void> sendEmailAgain() async {
    try {
      await account.sendEmailVerification();
    } on AccountFailure catch (e) {
      throw CloudFailure('email_not_sent', e.kind.message);
    }
  }

  void _entered(Org org) {
    _orgs = <Org>[...orgs.where((Org o) => o.id != org.id), org];
    _use(org);
  }

  void _use(Org? org) {
    _set(org);
    unawaited(_save(_uid, org));
  }

  void _set(Org? org) {
    _org = org;
    if (org?.id != _desk?.org.id) {
      _desk?.dispose();
      _desk = org == null ? null : BroadcastDesk(cloud, org);
    }
    _changed();
  }

  Future<void> _save(String? uid, Org? org) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (uid == null || org == null) {
        await prefs.remove(cloudOrgKey);
      } else {
        await prefs.setString(
          cloudOrgKey,
          jsonEncode(<String, Object?>{'uid': uid, 'org': org.toJson()}),
        );
      }
    } on Exception catch (_) {
      // Sin guardar, la próxima vez que se abra habrá que esperar a la nube.
    }
  }

  static Future<Org?> _saved(String uid) async {
    try {
      final String? text = (await SharedPreferences.getInstance()).getString(cloudOrgKey);
      return switch (text == null ? null : jsonDecode(text)) {
        {'uid': final String owner, 'org': final Object org} when owner == uid => Org.fromJson(org),
        _ => null,
      };
    } on Exception catch (_) {
      return null;
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    account.user.removeListener(_userChanged);
    _desk?.dispose();
    super.dispose();
  }
}
