/// La marca de la organización: sus colores y su logo, viendo cómo queda el partido (A-05).
library;

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;

import 'package:football_ai_capture/src/account/login_page.dart' show AccountField, AccountMessage;
import 'package:football_ai_capture/src/cloud/brand_preview.dart';
import 'package:football_ai_capture/src/cloud/cloud_action.dart';
import 'package:football_ai_capture/src/cloud/cloud_page.dart';
import 'package:football_ai_capture/src/cloud/cloud_session.dart';
import 'package:football_ai_capture/src/cloud/logo_file.dart';
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';
import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/graphics/brand_skin.dart';
import 'package:football_ai_capture/src/graphics/wear_brand.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

/// Los de casi cualquier camiseta. Los demás se ponen por su código.
const Map<int, String> shirtColours = <int, String>{
  0xFFE3141F: 'Rojo',
  0xFF7A0C24: 'Vino',
  0xFFF26B00: 'Naranja',
  0xFFFFC400: 'Amarillo',
  0xFF0B7A3B: 'Verde',
  0xFF35B44A: 'Verde claro',
  0xFF55B4E8: 'Celeste',
  0xFF0A4FD0: 'Azul',
  0xFF0A1F5C: 'Azul marino',
  0xFF5A1EA0: 'Morado',
  0xFFE8408F: 'Rosa',
  0xFF111111: 'Negro',
};
const Map<int, String> _white = <int, String>{0xFFFFFFFF: 'Blanco'};

class BrandPage extends StatefulWidget {
  const BrandPage({required this.session, required this.org, this.pickImage, super.key});

  final CloudSession session;
  final Org org;

  /// El selector de fotos. Inyectable para las pruebas.
  final Future<Uint8List> Function()? pickImage;

  @override
  State<BrandPage> createState() => _BrandPageState();
}

class _BrandPageState extends State<BrandPage> with CloudAction<BrandPage> {
  late int? _primary = widget.org.brand.primary;
  late int? _accent = widget.org.brand.accent;

  /// El logo elegido y sin guardar: vacío si se quitó, `null` si no se ha tocado.
  Uint8List? _picked;

  /// El de la vista previa.
  ui.Image? _logo;
  String? _notice;

  /// Como está guardada ahora.
  Org get _saved =>
      widget.session.orgs.where((Org o) => o.id == widget.org.id).firstOrNull ?? widget.org;
  bool get _newColours => (_primary, _accent) != (_saved.brand.primary, _saved.brand.accent);

  @override
  void initState() {
    super.initState();
    unawaited(_loadLogo());
  }

  Future<void> _loadLogo() async {
    if (widget.org.brand.logo == null) return;
    try {
      final List<int> png =
          await widget.session.shelf?.logoOf(widget.org)?.readAsBytes() ??
          await widget.session.cloud.logo(widget.org.id);
      final ui.Image logo = await openImage(Uint8List.fromList(png));
      if (mounted && _picked == null) setState(() => _logo = logo);
    } on Exception {
      // Sin internet y sin copia: la vista previa sale con el de Zero.
    }
  }

  void _paint(int? primary, int? accent) => setState(() {
    failure = null;
    _notice = null;
    if (primary != null && BrandSkin.tooWhite(Color(primary))) {
      failure = const CloudFailure('too_white', 'El blanco ya es del equipo visitante. Pon tu otro color primero.');
      return;
    }
    _primary = primary;
    _accent = primary == null ? null : accent;
  });

  /// Un color por su código, como viene en un manual de marca.
  Future<void> _other(ValueChanged<int> use) async {
    final TextEditingController code = TextEditingController(text: '#');
    final String? text = await showDialog<String>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        title: const Text('El código del color'),
        content: AccountField(controller: code, label: 'Como #E3141F'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(dialog).pop(), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.of(dialog).pop(code.text.trim()), child: const Text('Usar')),
        ],
      ),
    );
    if (text == null || !mounted) return;
    final int? colour = OrgBrand.fromJson(<String, Object?>{'primary': text}).primary;
    if (colour != null) return use(colour);
    setState(() => failure = const CloudFailure('bad_colour', 'Ese código no es un color. Escríbelo como #E3141F.'));
  }

  Future<void> _pick() => ask(() async {
    _notice = null;
    final Uint8List found;
    try {
      found = await (widget.pickImage ?? CaptureHostApi().pickImage)();
    } on PlatformException {
      throw const CloudFailure('photos', 'No se pudieron abrir tus fotos. Prueba otra vez.');
    }
    if (found.isEmpty) return; // no eligió ninguna
    final Uint8List png = await prepareLogo(found);
    _logo = await openImage(png);
    _picked = png;
  });

  Future<void> _save() => ask(() async {
    _notice = null;
    if (_newColours) await widget.session.setColours(_saved, _primary, _accent);
    if (_picked case final Uint8List png) {
      await widget.session.setLogo(_saved, png.isEmpty ? null : png);
      _picked = null;
    }
    _notice = 'Guardado. Así saldrán tus próximos partidos.';
  });

  @override
  Widget build(BuildContext context) => CloudPage(
    title: 'Marca',
    children: <Widget>[
      BrandPreview(
        skin: skinOf(OrgBrand(primary: _primary, accent: _accent)),
        logo: _logo,
        name: widget.org.name,
      ),
      const SizedBox(height: ZeroMetrics.cardGap),
      if (failure?.message ?? _notice case final String text) ...<Widget>[
        AccountMessage(text, bad: failure != null),
        const SizedBox(height: ZeroMetrics.cardGap),
      ],
      _card('Tu color', 'El de tu camiseta. El blanco es del equipo visitante.', <Widget>[
        ..._swatches(shirtColours, _primary, (int c) => _paint(c, _accent)),
        _pill('Otro', () => _other((int c) => _paint(c, _accent))),
        _pill('El de Zero', () => _paint(null, null), selected: _primary == null),
      ]),
      const SizedBox(height: ZeroMetrics.cardGap),
      if (_primary != null) ...<Widget>[
        _card('Segundo color', 'Si tienes. Va en los bordes y en el portero.', <Widget>[
          ..._swatches(<int, String>{...shirtColours, ..._white}, _accent, (int c) => _paint(_primary, c)),
          _pill('Otro', () => _other((int c) => _paint(_primary, c))),
          _pill('Ninguno', () => _paint(_primary, null), selected: _accent == null),
        ]),
        const SizedBox(height: ZeroMetrics.cardGap),
      ],
      _card('Logo', 'Va arriba a la derecha y en las tarjetas. Queda mejor una imagen sin fondo.', <Widget>[
        _pill('Elegir una imagen', _pick),
        if (_logo != null)
          _pill('Quitar', () => setState(() {
            _logo = null;
            _picked = Uint8List(0);
          })),
      ]),
      const SizedBox(height: 18),
      ZeroButton.primary(
        label: busy ? 'Un momento…' : 'Guardar',
        onPressed: busy || !(_newColours || _picked != null) ? null : _save,
      ),
    ],
  );

  Widget _card(String title, String note, List<Widget> options) => ZeroCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ZeroSectionHeader(title, bottomGap: 6),
        CloudText(note),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: options),
      ],
    ),
  );

  Widget _pill(String label, VoidCallback onTap, {bool selected = false}) =>
      ZeroPill(label: label, selected: selected, expand: false, onTap: busy ? null : onTap);

  /// Los de siempre y, si el elegido es otro, también ese.
  Iterable<Widget> _swatches(Map<int, String> offered, int? chosen, ValueChanged<int> pick) => <int, String>{
    ...offered,
    if (chosen != null && !offered.containsKey(chosen)) chosen: OrgBrand.hex(chosen)!,
  }.entries.map(
    (MapEntry<int, String> c) => Semantics(
      label: c.value,
      button: true,
      selected: c.key == chosen,
      child: ZeroTappable(
        onTap: busy ? null : () => pick(c.key),
        borderRadius: BorderRadius.circular(ZeroMetrics.pillHeight),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: c.key == chosen ? ZeroColors.accent : Colors.transparent, width: 3),
        ),
        child: Container(
          margin: const EdgeInsets.all(3),
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: Color(c.key),
            shape: BoxShape.circle,
            border: Border.all(color: ZeroColors.outline),
          ),
        ),
      ),
    ),
  );
}
