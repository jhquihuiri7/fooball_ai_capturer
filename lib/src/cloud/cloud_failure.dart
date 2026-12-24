/// Por qué la nube no hizo algo.
class CloudFailure implements Exception {
  const CloudFailure(this.code, this.message);

  const CloudFailure.offline()
    : this('offline', 'No hay conexión con Zero. Revisa internet y vuelve a intentarlo.');

  const CloudFailure.signedOut() : this('session_required', 'Inicia sesión para continuar.');

  const CloudFailure.unexpected()
    : this('unexpected', 'Zero no contestó bien. Prueba otra vez en unos minutos.');

  /// Para que decida la app.
  final String code;

  /// Para quien la usa.
  final String message;

  @override
  String toString() => 'CloudFailure($code)';
}
