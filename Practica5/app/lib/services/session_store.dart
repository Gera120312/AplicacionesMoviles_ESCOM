import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Guarda la sesión en el almacenamiento seguro del dispositivo (Android Keystore).
/// El token nunca se escribe en logs, en el código ni en el repositorio.
class SessionStore {
  SessionStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _tokenKey = 'session_token';
  static const _userKey = 'session_user';
  static const _adminKey = 'session_is_admin';
  static const _providerKey = 'session_provider';

  Future<String?> readToken() => _storage.read(key: _tokenKey);

  Future<String?> readUsername() => _storage.read(key: _userKey);

  Future<bool> readIsAdmin() async => (await _storage.read(key: _adminKey)) == 'true';

  /// "password" o "google".
  Future<String> readProvider() async => (await _storage.read(key: _providerKey)) ?? 'password';

  Future<void> save({
    required String token,
    required String username,
    required bool isAdmin,
    String provider = 'password',
  }) async {
    await _storage.write(key: _tokenKey, value: token);
    await _storage.write(key: _userKey, value: username);
    await _storage.write(key: _adminKey, value: isAdmin ? 'true' : 'false');
    await _storage.write(key: _providerKey, value: provider);
  }

  Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userKey);
    await _storage.delete(key: _adminKey);
    await _storage.delete(key: _providerKey);
  }
}
