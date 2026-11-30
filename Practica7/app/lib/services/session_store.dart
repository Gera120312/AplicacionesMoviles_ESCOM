/// Fuente del token de sesión para el backend.
///
/// Práctica 5: guardaba un token propio en el Keystore.
/// Práctica 7: la sesión la conserva Firebase Authentication; aquí sólo se pide el ID token
/// vigente del usuario actual (Firebase lo renueva solo). Se mantiene la clase para no cambiar
/// el repositorio ni el cliente HTTP heredados.
class SessionStore {
  SessionStore(this._tokenProvider);

  final Future<String?> Function() _tokenProvider;

  Future<String?> readToken() => _tokenProvider();
}
