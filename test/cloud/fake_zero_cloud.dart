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

  /// Lo que falla solo al pedir algo, por su primera palabra en [calls].
  final Map<String, CloudFailure> failOn = <String, CloudFailure>{};

  /// Lo que falla se hace igual: se perdió la respuesta, no la pregunta.
  bool lost = false;

  /// Con uno puesto, la respuesta se decide al pedirla y no llega hasta que se complete.
  Completer<void>? gate;

  Future<T> _do<T>(String call, T Function() answer) async {
    calls.add(call);
    final CloudFailure? failure = fail ?? failOn[call.split(' ').first];
    final T? result = failure == null || lost ? answer() : null;
    await gate?.future;
    if (failure != null) throw failure;
    return result as T;
  }

  @override
  Future<List<Org>> orgs() => _do('organizaciones', () => mine);
  @override
  Future<Org> acceptInvitation(String link) => _do('entrar $link', () => club);
  @override
  Future<Org> createOrg(String name) => _do('crear $name', () => Org(id: 'c3', name: name, isOwner: true));
  @override
  Future<Org> renameOrg(String org, String name) =>
      _do('renombrar $org $name', () => Org(id: org, name: name, isOwner: true));
  @override
  Future<void> forgetMe() => _do('olvidar', () {});

  /// El logo de cada organización.
  List<int> png = <int>[1, 2, 3];
  @override
  Future<List<int>> logo(String org) => _do('logo $org', () => png);

  /// Lo que contesta al cambiar los colores o el logo.
  OrgBrand brand = const OrgBrand();
  @override
  Future<OrgBrand> setColours(String org, int? primary, int? accent) => _do(
    'colores ${OrgBrand.hex(primary)} ${OrgBrand.hex(accent)}',
    () => brand = OrgBrand(primary: primary, accent: accent, logo: brand.logo),
  );
  @override
  Future<OrgBrand> setLogo(String org, List<int>? png) => _do('poner-logo ${png?.length}', () {
    if (png != null) this.png = png;
    return brand = OrgBrand(primary: brand.primary, accent: brand.accent, logo: png == null ? null : 'aabbccdd');
  });

  /// Ana es la dueña; ver `FakeAccountService.ana`.
  List<Person> team = <Person>[
    const Person(uid: '1', label: 'Ana', isOwner: true),
    const Person(uid: 'u-luis', label: 'luis@ejemplo.com', isOwner: false),
  ];
  List<Invitation> pending = <Invitation>[];

  @override
  Future<List<Person>> people(String org) => _look(() => List<Person>.of(team));
  @override
  Future<void> changeRole(String org, String uid, {required bool owner}) => _do('papel $uid $owner', () {
    team = <Person>[
      for (final Person p in team) p.uid == uid ? Person(uid: uid, label: p.label, isOwner: owner) : p,
    ];
  });
  @override
  Future<void> removePerson(String org, String uid) =>
      _do('sacar $uid', () => team.removeWhere((Person p) => p.uid == uid));
  @override
  Future<List<Invitation>> invitations(String org) => _look(() => List<Invitation>.of(pending));
  @override
  Future<Invitation> invite(String org, String email, {required bool owner}) => _do('invitar $email $owner', () {
    final Invitation made = Invitation(
      id: 'i${pending.length + 1}',
      email: email,
      isOwner: owner,
      link: 'https://zero.ejemplo/invitacion#$email',
    );
    pending = <Invitation>[...pending, made];
    return made;
  });
  @override
  Future<void> cancelInvitation(String org, String invitation) =>
      _do('borrar $invitation', () => pending.removeWhere((Invitation i) => i.id == invitation));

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

  /// Las que se conectan con su cuenta. Preguntarlo no se apunta en [calls]: la app lo hace sola.
  Set<ChannelPlatform> accounts = <ChannelPlatform>{};

  /// Lo que queda conectado al terminar.
  List<Channel> linked = <Channel>[];

  @override
  Future<Set<ChannelPlatform>> accountPlatforms(String org) => _look(() => accounts);
  @override
  Future<String> startAccount(String org, ChannelPlatform platform) =>
      _do('pedir-permiso $org ${platform.name}', () => 'https://${platform.name}.ejemplo/permiso');
  @override
  Future<List<Channel>> finishAccount(String org, String state, String code) =>
      _do('vuelta $org $state $code', () => linked.map(_save).toList());

  /// Los enlaces que da al preparar.
  Map<String, String> links = <String, String>{};

  /// Las transmisiones de la nube. Mirarlas no se apunta en [calls]: la app lo hace sola.
  List<Broadcast> matches = <Broadcast>[];

  Future<T> _look<T>(T Function() answer) async {
    if (fail case final CloudFailure failure) throw failure;
    final T result = answer();
    await gate?.future;
    return result;
  }

  /// Pone la transmisión [id] en otro estado, como hace la nube.
  Broadcast move(String id, BroadcastState state, [BroadcastServer server = BroadcastServer.ok]) {
    final int i = matches.indexWhere((Broadcast b) => b.id == id);
    if (i < 0) throw const CloudFailure('not_found', 'No existe, o no tienes acceso.');
    return matches[i] = Broadcast(id: id, plan: matches[i].plan, state: state, server: server, links: links);
  }

  @override
  Future<List<Broadcast>> broadcasts(String org) => _look(() => List<Broadcast>.of(matches));
  @override
  Future<Broadcast> broadcast(String org, String broadcast) =>
      _look(() => matches.firstWhere((Broadcast b) => b.id == broadcast));
  @override
  Future<Broadcast> createBroadcast(String org, BroadcastPlan plan) => _do('transmisión ${plan.toJson()}', () {
    final Broadcast made = Broadcast(id: 't${matches.length + 1}', plan: plan, state: BroadcastState.draft);
    matches = <Broadcast>[made, ...matches];
    return made;
  });
  @override
  Future<Broadcast> prepare(String org, String broadcast) =>
      _do('preparar $broadcast', () => move(broadcast, BroadcastState.preparing));
  @override
  Future<String> access(String org, String broadcast) => _do('acceso $broadcast', () => accessText);
  String accessText = '{}';
  @override
  Future<Broadcast> replaceServer(String org, String broadcast) =>
      _do('repuesto $broadcast', () => move(broadcast, BroadcastState.live, BroadcastServer.replacing));
  @override
  Future<Broadcast> finish(String org, String broadcast) =>
      _do('terminar $broadcast', () => move(broadcast, BroadcastState.ending));
  @override
  Future<String> recordingLink(String org, String broadcast) =>
      _do('bajar $broadcast', () => 'https://bucket.ejemplo/$broadcast.mp4');
  @override
  Future<void> deleteBroadcast(String org, String broadcast) =>
      _do('borrar $broadcast', () => matches.removeWhere((Broadcast b) => b.id == broadcast));
  @override
  Future<CloudUsage> usage(String org) =>
      _look(() => const CloudUsage(matches: 1, matchesPerMonth: 4, hoursPerMatch: 3));

  @override
  Future<ProbeResult> tryChannel(String org, String channel) => _do('probar $org/$channel', () => probe);
  @override
  Future<void> disconnectChannel(String org, String channel) =>
      _do('quitar $org/$channel', () => connected.removeWhere((Channel c) => c.id == channel));
}
