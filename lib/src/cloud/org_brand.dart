/// La marca de una organización tal como la guarda Zero Nube (A-05): uno o dos colores y qué logo.
library;

class OrgBrand {
  const OrgBrand({this.primary, this.accent, this.logo});

  /// Lo que no se entiende es como si no lo hubiera puesto: se pinta con lo de Zero.
  factory OrgBrand.fromJson(Object? json) => switch (json) {
    final Map<String, Object?> brand => OrgBrand(
      primary: _colour(brand['primary']),
      accent: _colour(brand['accent']),
      logo: switch (brand['logo']) {
        final String version when _version.hasMatch(version) => version,
        _ => null,
      },
    ),
    _ => const OrgBrand(),
  };

  /// En ARGB. Sin él, los colores de Zero.
  final int? primary;
  final int? accent;

  /// La versión del logo, que cambia con él. Sin ella, el de Zero.
  final String? logo;

  static final RegExp _hex = RegExp(r'^#[0-9a-fA-F]{6}$');

  /// Va en el nombre de un fichero: solo lo que manda la nube.
  static final RegExp _version = RegExp(r'^[0-9a-f]{8,64}$');

  static int? _colour(Object? text) =>
      text is String && _hex.hasMatch(text) ? 0xFF000000 | int.parse(text.substring(1), radix: 16) : null;

  static String? hex(int? argb) => argb == null ? null : '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  Map<String, Object?> toJson() => <String, Object?>{'primary': hex(primary), 'accent': hex(accent), 'logo': logo};

  @override
  bool operator ==(Object other) =>
      other is OrgBrand && other.primary == primary && other.accent == accent && other.logo == logo;

  @override
  int get hashCode => Object.hash(primary, accent, logo);
}
