/// La transmisión en marcha de una organización: prepararla, esperar a su servidor y terminarla.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/constants.dart';

class BroadcastDesk extends ChangeNotifier {
  BroadcastDesk(this._cloud, this.org) {
    unawaited(load());
  }

  final ZeroCloud _cloud;
  final Org org;

  Broadcast? _current;
  CloudFailure? _failure;
  Timer? _next;
  bool _disposed = false;

  /// Cuenta lo que se pide y lo que cambia: una respuesta que llega tarde no pisa lo de después.
  int _turn = 0;

  /// La que está en marcha, o la que se acaba de torcer. `null` si no hay ninguna.
  Broadcast? get current => _current;

  /// Por qué no se pudo mirar cómo va. Mientras se prepara, se sigue intentando.
  CloudFailure? get failure => _failure;

  /// Pregunta si hay una en marcha: la pudo preparar otra persona, o esta app antes de cerrarse.
  Future<void> load() => _look(
    () async => (await _cloud.broadcasts(org.id)).where((Broadcast b) => b.isRunning).firstOrNull,
  );

  /// Pide el servidor de [plan]. Lanza [CloudFailure] si la nube no quiere: hay otra en marcha, se
  /// acabaron los partidos del mes…
  Future<void> prepare(BroadcastPlan plan) async {
    final Broadcast draft = await _cloud.createBroadcast(org.id, plan);
    try {
      _show(await _cloud.prepare(org.id, draft.id));
    } on CloudFailure catch (e) {
      if (e.code == 'offline') {
        // Pudo llegar y perderse la respuesta: se mira antes de decir que no.
        await load();
        if (_current?.id == draft.id) return;
      }
      // El borrador ya no sirve: el siguiente intento hace otro.
      unawaited(_cloud.deleteBroadcast(org.id, draft.id).catchError((Object _) {}));
      rethrow;
    }
  }

  /// Otro servidor en lugar del que dejó de contestar. Lanza [CloudFailure] si la nube no quiere.
  Future<void> replaceServer(String broadcast) async => _show(await _cloud.replaceServer(org.id, broadcast));

  /// Termina el partido, o cancela lo que se estaba preparando.
  Future<void> finish() async {
    final Broadcast? running = _current;
    if (running == null) return;
    if (running.isRunning) await _cloud.finish(org.id, running.id);
    _show(null);
  }

  Future<void> _look(Future<Broadcast?> Function() ask) async {
    final int turn = ++_turn;
    try {
      final Broadcast? found = await ask();
      if (turn == _turn) _show(found);
    } on CloudFailure catch (e) {
      if (turn != _turn) return;
      _failure = e;
      _changed();
      _schedule();
    }
  }

  void _show(Broadcast? broadcast) {
    _turn++;
    final bool matters = broadcast != null && (broadcast.isRunning || broadcast.state == BroadcastState.failed);
    _current = matters ? broadcast : null;
    _failure = null;
    _changed();
    _schedule();
  }

  /// Solo mientras se enciende el servidor hay algo que esperar.
  void _schedule() {
    _next?.cancel();
    final Broadcast? waiting = _current;
    if (_disposed || waiting == null || !waiting.isWaiting) return;
    _next = Timer(cloudPollInterval, () => _look(() => _cloud.broadcast(org.id, waiting.id)));
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _next?.cancel();
    super.dispose();
  }
}
