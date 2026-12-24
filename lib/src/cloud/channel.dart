/// Un canal: a dónde se manda el partido. Su clave entra en la nube y no vuelve a salir.
library;

import 'package:football_ai_capture/src/cloud/cloud_failure.dart';

enum ChannelPlatform {
  youtube('YouTube'),
  facebook('Facebook'),
  tiktok('TikTok'),
  other('Otra plataforma');

  const ChannelPlatform(this.label);
  final String label;

  /// YouTube y Facebook usan siempre la misma dirección: la pone la nube.
  bool get asksUrl => this == tiktok || this == other;
}

class Channel {
  const Channel({
    required this.id,
    required this.platform,
    required this.name,
    required this.host,
    required this.keySince,
    this.byAccount = false,
    this.lost = false,
  });

  factory Channel.fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'platform': final String platform,
      'name': final String name,
      'host': final String host,
      'changed_at': final String changed,
    }) {
      final DateTime? since = DateTime.tryParse(changed);
      if (since != null) {
        return Channel(
          id: id,
          platform: ChannelPlatform.values.asNameMap()[platform] ?? ChannelPlatform.other,
          name: name,
          host: host,
          keySince: since.toLocal(),
          byAccount: json['by_account'] == true,
          lost: json['lost'] == true,
        );
      }
    }
    throw const CloudFailure.unexpected();
  }

  final String id;
  final ChannelPlatform platform;
  final String name;

  /// El servidor de su clave. Vacío si [byAccount].
  final String host;

  /// De cuándo es la clave guardada.
  final DateTime keySince;

  /// Se conectó con su cuenta: no tiene clave, y Zero crea el directo de cada partido.
  final bool byAccount;

  /// El permiso de su cuenta ya no vale: un dueño tiene que volver a conectarlo.
  final bool lost;

  /// Cuántos días tiene la clave, por el calendario de este iPhone.
  int keyDays(DateTime now) => DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(keySince.year, keySince.month, keySince.day)).inDays;

  /// TikTok da otra clave en cada directo: la de otro día ya no sirve.
  bool isStale(DateTime now) => platform == ChannelPlatform.tiktok && keyDays(now) > 0;

  /// Si hoy se puede emitir por él, hasta donde sabe la app.
  bool isUsable(DateTime now) => !lost && !isStale(now);
}

/// A dónde y con qué clave. Solo va de la app a la nube.
class ChannelTarget {
  const ChannelTarget({required this.key, this.url = ''});

  final String key;

  /// Vacía donde no hace falta ([ChannelPlatform.asksUrl]).
  final String url;

  Map<String, Object?> toJson() => <String, Object?>{'key': key.trim(), if (url.trim().isNotEmpty) 'url': url.trim()};

  /// Por si acaba en un registro.
  @override
  String toString() => 'ChannelTarget(***)';
}

/// Lo que contestó la plataforma al probar un canal.
class ProbeResult {
  const ProbeResult({required this.ok, required this.detail});

  factory ProbeResult.fromJson(Object? json) => switch (json) {
    {'result': final String result, 'detail': final String detail} => ProbeResult(
      ok: result == 'accepted',
      detail: detail,
    ),
    _ => throw const CloudFailure.unexpected(),
  };

  final bool ok;
  final String detail;
}
