// Arranca la app de verdad, con su código nativo, y recorre las primeras pantallas.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_ai_capture/main.dart' as app;
import 'package:integration_test/integration_test.dart';

Future<void> espera(WidgetTester t, Finder f, {int segundos = 60}) async {
  for (int i = 0; i < segundos * 4; i++) {
    await t.pump(const Duration(milliseconds: 250));
    if (f.evaluate().isNotEmpty) return;
  }
  final List<String> hay = <String>[
    for (final Element e in find.byType(Text).evaluate()) (e.widget as Text).data ?? '',
  ];
  fail('no sale $f; en la pantalla: $hay');
}

Future<void> quieto(WidgetTester t, int segundos) async {
  for (int i = 0; i < segundos * 4; i++) {
    await t.pump(const Duration(milliseconds: 250));
  }
}

Future<void> toca(WidgetTester t, String texto) async {
  final Finder f = find.text(texto);
  await espera(t, f);
  await t.ensureVisible(f.first);
  await quieto(t, 1);
  await t.tap(f.first);
  await quieto(t, 2);
}

List<String> textos() => <String>[
  for (final Element e in find.byType(Text).evaluate())
    if (((e.widget as Text).data ?? '').isNotEmpty) (e.widget as Text).data!,
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('llega al inicio y abre la cámara sin cerrarse', (WidgetTester t) async {
    app.main();
    await espera(t, find.text('Saltar'), segundos: 90);
    debugPrint('@@ bienvenida: ${textos()}');
    await quieto(t, 3);
    await toca(t, 'Saltar');
    await espera(t, find.text('Continuar sin cuenta'));
    debugPrint('@@ entrada: ${textos()}');
    await toca(t, 'Continuar sin cuenta');
    await espera(t, find.text('¿Qué vas a transmitir?'));
    debugPrint('@@ inicio: ${textos()}');
    await quieto(t, 3);

    await toca(t, 'FÚTBOL');
    await espera(t, find.text('IZQUIERDA'));
    debugPrint('@@ lado: ${textos()}');
    await toca(t, 'Una cámara (sin pareja)');
    debugPrint('@@ una cámara: ${textos()}');
    final Finder abrir = find.textContaining('Abrir cámara');
    await t.ensureVisible(abrir.first);
    await quieto(t, 1);
    await t.tap(abrir.first);
    await quieto(t, 20);
    debugPrint('@@ captura: ${textos()}');
    // Una pantalla y media más abajo, para que se vea el resto en las fotos.
    final Finder lista = find.byType(Scrollable);
    if (lista.evaluate().isNotEmpty) {
      await t.drag(lista.first, const Offset(0, -500));
      await quieto(t, 3);
      await t.drag(lista.first, const Offset(0, -700));
      await quieto(t, 3);
    }
    debugPrint('@@ más abajo: ${textos()}');
  });
}
