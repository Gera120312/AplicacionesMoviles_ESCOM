import 'package:google_sign_in/google_sign_in.dart';

import '../api/api_client.dart';
import '../config.dart';

/// Inicio de sesión con Google (Credential Manager en Android).
///
/// Solo obtiene el id_token; quien decide si la identidad es válida es el backend
/// (POST /auth/google), que verifica firma, audiencia, emisor y expiración.
/// El id_token no se guarda: se cambia de inmediato por el token de sesión propio.
class GoogleAuthService {
  GoogleAuthService({this.serverClientId = googleServerClientId});

  final String serverClientId;
  Future<void>? _init;

  bool get isConfigured => serverClientId.isNotEmpty;

  Future<void> _ensureInitialized() =>
      _init ??= GoogleSignIn.instance.initialize(serverClientId: serverClientId);

  /// Muestra el selector de cuentas de Google y devuelve el id_token.
  /// Devuelve null si el usuario cancela.
  Future<String?> signIn() async {
    if (!isConfigured) {
      throw ApiException(
        'Falta configurar GOOGLE_SERVER_CLIENT_ID al compilar la app (ver README).',
      );
    }
    try {
      await _ensureInitialized();
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw ApiException('Google no devolvió un id_token. Revisa la configuración OAuth.');
      }
      return idToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw ApiException('No se pudo iniciar sesión con Google (${e.code.name}).');
    }
  }

  /// Cierra la sesión de Google en el dispositivo para que el próximo ingreso
  /// vuelva a mostrar el selector de cuentas.
  Future<void> signOut() async {
    if (!isConfigured) return;
    try {
      await _ensureInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // La sesión propia ya se borró; un fallo aquí no debe bloquear el cierre de sesión.
    }
  }
}
