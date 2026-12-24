/// Los logos de las organizaciones, guardados en el iPhone (A-05): se bajan con internet, y en la
/// cancha ya están.
library;

import 'dart:io';

import 'package:football_ai_capture/src/cloud/zero_cloud.dart';

class BrandShelf {
  BrandShelf(this.directory);

  final Directory directory;

  /// Los nombres salen de la nube: solo letras y cifras.
  static final RegExp _safe = RegExp(r'^[0-9a-z]+$');

  List<File> _of(Org org) => !_safe.hasMatch(org.id) || !directory.existsSync()
      ? const <File>[]
      : directory.listSync().whereType<File>().where((File f) => f.uri.pathSegments.last.startsWith('${org.id}-')).toList();

  /// El logo de [org] que hay guardado. Si el nuevo no se pudo bajar, el de antes.
  File? logoOf(Org org) {
    if (org.brand.logo == null) return null;
    final List<File> found = _of(org);
    return found.where((File f) => f.path.endsWith('-${org.brand.logo}.png')).firstOrNull ?? found.firstOrNull;
  }

  /// Baja el logo de [org] si cambió, y tira los de antes. Sin internet se queda como está: se vuelve
  /// a intentar cada vez que la nube contesta.
  Future<void> keep(ZeroCloud cloud, Org org) async {
    final String? version = org.brand.logo;
    final String name = '${org.id}-$version.png';
    try {
      final List<File> before = _of(org);
      if (version != null && _safe.hasMatch(org.id)) {
        if (before.any((File f) => f.path.endsWith('/$name'))) return;
        final List<int> png = await cloud.logo(org.id);
        await directory.create(recursive: true);
        // Entero o nada: con el nombre definitivo solo cuando ya está escrito.
        await (await File('${directory.path}/.$name').writeAsBytes(png, flush: true)).rename('${directory.path}/$name');
      }
      for (final File old in before) {
        await old.delete();
      }
    } on CloudFailure {
      // Otra vez será.
    } on FileSystemException {
      // Sin sitio o sin permiso: se pinta con el que haya.
    }
  }
}
