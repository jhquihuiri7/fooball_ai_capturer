/// Preparar una transmisión y esperar a su servidor, con el reloj en la mano.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/src/cloud/broadcast_desk.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/constants.dart';
import 'package:football_ai_capture/src/event_kind.dart';

import 'fake_zero_cloud.dart';

const BroadcastPlan plan = BroadcastPlan(
  title: 'Final',
  kind: EventKind.football,
  cameras: 2,
  channels: <String>['y1'],
);

void main() {
  /// Corre [body] con una mesa recién abierta y sin nada pendiente.
  void con(void Function(FakeAsync async, BroadcastDesk desk, FakeZeroCloud cloud) body, {FakeZeroCloud? cloud}) =>
      fakeAsync((FakeAsync async) {
        final FakeZeroCloud nube = cloud ?? FakeZeroCloud();
        final BroadcastDesk desk = BroadcastDesk(nube, FakeZeroCloud.liga);
        async.flushMicrotasks();
        body(async, desk, nube);
        desk.dispose();
        expect(async.pendingTimers, isEmpty, reason: 'nadie sigue preguntando');
      });

  test('prepara, espera al servidor y deja de preguntar cuando está listo', () {
    con((FakeAsync async, BroadcastDesk desk, FakeZeroCloud cloud) {
      expect(desk.current, isNull);
      desk.prepare(plan);
      async.flushMicrotasks();
      expect(desk.current?.state, BroadcastState.preparing);
      async.elapse(cloudPollInterval * 3);
      expect(desk.current?.isReady, isFalse);

      cloud.move('t1', BroadcastState.ready);
      async.elapse(cloudPollInterval);
      expect(desk.current?.isReady, isTrue);
      expect(async.pendingTimers, isEmpty);
      expect(cloud.calls, <String>[
        'transmisión {title: Final, kind: football, cameras: 2, channels: [y1]}',
        'preparar t1',
      ]);
    });
  });

  test('encuentra la que preparó otra persona, y las terminadas no cuentan', () {
    final FakeZeroCloud cloud = FakeZeroCloud()
      ..matches = <Broadcast>[
        const Broadcast(id: 'vieja', plan: plan, state: BroadcastState.ended),
        const Broadcast(id: 'viva', plan: plan, state: BroadcastState.live),
      ];
    con((FakeAsync async, BroadcastDesk desk, _) => expect(desk.current?.id, 'viva'), cloud: cloud);
  });

  test('un servidor de repuesto se espera igual, y el partido sigue siendo el mismo', () {
    final FakeZeroCloud cloud = FakeZeroCloud()
      ..matches = <Broadcast>[
        const Broadcast(id: 'viva', plan: plan, state: BroadcastState.live, server: BroadcastServer.silent),
      ];
    con((FakeAsync async, BroadcastDesk desk, _) {
      expect(async.pendingTimers, isEmpty, reason: 'callado, pero nadie pidió otro');
      desk.replaceServer('viva');
      async.elapse(cloudPollInterval * 2);
      expect(desk.current?.isWaiting, isTrue);
      cloud.move('viva', BroadcastState.live);
      async.elapse(cloudPollInterval);
      expect((desk.current?.id, desk.current?.isWaiting), ('viva', false));
    }, cloud: cloud);
  });

  test('si la nube no quiere, lo dice y no deja el borrador', () {
    con((FakeAsync async, BroadcastDesk desk, FakeZeroCloud cloud) {
      cloud.failOn['preparar'] = const CloudFailure('month_used', 'Este mes ya se usaron los 4 partidos.');
      expect(desk.prepare(plan), throwsA(isA<CloudFailure>()));
      async.flushMicrotasks();
      expect(desk.current, isNull);
      expect(cloud.calls.last, 'borrar t1');
    });
  });

  test('si se pierde la respuesta pero llegó, sigue como si nada', () {
    con((FakeAsync async, BroadcastDesk desk, FakeZeroCloud cloud) {
      cloud
        ..failOn['preparar'] = const CloudFailure.offline()
        ..lost = true;
      desk.prepare(plan);
      async.flushMicrotasks();
      expect(desk.current?.state, BroadcastState.preparing);
      expect(cloud.calls, isNot(contains('borrar t1')));
    });
  });

  test('sin internet mientras espera, lo dice y sigue preguntando', () {
    con((FakeAsync async, BroadcastDesk desk, FakeZeroCloud cloud) {
      desk.prepare(plan);
      async.flushMicrotasks();
      cloud.fail = const CloudFailure.offline();
      async.elapse(cloudPollInterval * 2);
      expect(desk.failure?.code, 'offline');
      expect(desk.current?.state, BroadcastState.preparing);
      cloud
        ..fail = null
        ..move('t1', BroadcastState.ready);
      async.elapse(cloudPollInterval);
      expect(desk.failure, isNull);
      expect(desk.current?.isReady, isTrue);
    });
  });

  test('si el servidor no enciende se queda a la vista, y descartarla no llama a nadie', () {
    con((FakeAsync async, BroadcastDesk desk, FakeZeroCloud cloud) {
      desk.prepare(plan);
      async.flushMicrotasks();
      cloud.move('t1', BroadcastState.failed);
      async.elapse(cloudPollInterval);
      expect(desk.current?.state, BroadcastState.failed);
      cloud.calls.clear();
      desk.finish();
      async.flushMicrotasks();
      expect(desk.current, isNull);
      expect(cloud.calls, isEmpty);
    });
  });

  test('una respuesta que llega tarde no resucita la que se canceló', () {
    con((FakeAsync async, BroadcastDesk desk, FakeZeroCloud cloud) {
      desk.prepare(plan);
      async.flushMicrotasks();
      final Completer<void> lenta = cloud.gate = Completer<void>();
      async.elapse(cloudPollInterval);
      cloud.gate = null;
      desk.finish();
      async.flushMicrotasks();
      expect(cloud.calls.last, 'terminar t1');
      lenta.complete();
      async.elapse(cloudPollInterval * 2);
      expect(desk.current, isNull);
    });
  });
}
