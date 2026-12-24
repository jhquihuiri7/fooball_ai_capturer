import 'dart:async';

import 'package:football_ai_capture/src/cloud/zero_cloud.dart';

/// Zero Nube sin red: contesta lo que tiene, apunta lo que le piden y falla cuando se le dice.
class FakeZeroCloud implements ZeroCloud {
  FakeZeroCloud([this.mine = const <Org>[]]);

  static const Org liga = Org(id: 'a1', name: 'Liga Barrial', isOwner: true);
  static const Org club = Org(id: 'b2', name: 'Club Norte', isOwner: false);

  List<Org> mine;
  CloudFailure? fail;
  final List<String> calls = <String>[];

  /// Con uno puesto, la respuesta se decide al pedirla y no llega hasta que se complete.
  Completer<void>? gate;

  Future<T> _do<T>(String call, T Function() answer) async {
    calls.add(call);
    final CloudFailure? failure = fail;
    final T result = answer();
    await gate?.future;
    if (failure != null) throw failure;
    return result;
  }

  @override
  Future<List<Org>> orgs() => _do('organizaciones', () => mine);
  @override
  Future<Org> acceptInvitation(String link) => _do('entrar $link', () => club);
  @override
  Future<Org> createOrg(String name) => _do('crear $name', () => Org(id: 'c3', name: name, isOwner: true));
  @override
  Future<void> forgetMe() => _do('olvidar', () {});

  List<Channel> connected = <Channel>[];
  ProbeResult probe = const ProbeResult(ok: true, detail: 'La plataforma aceptó la clave.');

  @override
  Future<List<Channel>> channels(String org) => _do('canales $org', () => List<Channel>.of(connected));
  Channel _save(Channel channel) {
    connected = <Channel>[...connected.where((Channel c) => c.id != channel.id), channel];
    return channel;
  }

  @override
  Future<Channel> connectChannel(String org, ChannelPlatform platform, String name, ChannelTarget target) => _do(
    'conectar $org ${platform.name} «$name» ${target.toJson()}',
    () => _save(Channel(id: 'n1', platform: platform, name: name, host: 'nuevo.ejemplo', keySince: DateTime.now())),
  );
  @override
  Future<Channel> changeTarget(String org, String channel, ChannelTarget target) => _do(
    'cambiar $org/$channel ${target.toJson()}',
    () {
      final Channel old = connected.firstWhere((Channel c) => c.id == channel);
      return _save(
        Channel(id: old.id, platform: old.platform, name: old.name, host: old.host, keySince: DateTime.now()),
      );
    },
  );
  @override
  Future<ProbeResult> tryChannel(String org, String channel) => _do('probar $org/$channel', () => probe);
  @override
  Future<void> disconnectChannel(String org, String channel) =>
      _do('quitar $org/$channel', () => connected.removeWhere((Channel c) => c.id == channel));
}
