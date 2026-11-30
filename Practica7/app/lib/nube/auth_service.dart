import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../api/api_client.dart';
import '../config.dart';

/// Traduce los códigos de Firebase Authentication a mensajes para el usuario.
/// Para credenciales incorrectas no se distingue "no existe" de "contraseña mala".
String mensajeErrorAuth(String code) {
  switch (code) {
    case 'invalid-credential':
    case 'wrong-password':
    case 'user-not-found':
    case 'INVALID_LOGIN_CREDENTIALS':
      return 'Correo o contraseña incorrectos.';
    case 'invalid-email':
      return 'El correo no tiene un formato válido.';
    case 'email-already-in-use':
      return 'Ya existe una cuenta con ese correo.';
    case 'weak-password':
      return 'La contraseña es muy débil (mínimo 6 caracteres).';
    case 'user-disabled':
      return 'Esta cuenta está deshabilitada.';
    case 'too-many-requests':
      return 'Demasiados intentos. Espera unos minutos e inténtalo de nuevo.';
    case 'network-request-failed':
      return 'Sin conexión con Firebase. Revisa tu red.';
    case 'operation-not-allowed':
      return 'Este método de acceso no está habilitado en el proyecto de Firebase.';
    case 'account-exists-with-different-credential':
      return 'Ese correo ya está registrado con otro método de acceso.';
    case 'requires-recent-login':
      return 'Por seguridad, vuelve a iniciar sesión.';
    case 'user-token-expired':
      return 'Tu sesión expiró o fue revocada. Inicia sesión de nuevo.';
    default:
      return 'No se pudo completar la operación ($code).';
  }
}

/// Envoltura de Firebase Authentication (registro, ingreso, Google, cierre y rol).
class AuthService {
  AuthService({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;
  Future<void>? _googleInit;

  User? get usuario => _auth.currentUser;

  Stream<User?> get cambios => _auth.authStateChanges();

  bool get googleConfigurado => googleServerClientId.isNotEmpty;

  Future<T> _envolver<T>(Future<T> Function() accion) async {
    try {
      return await accion();
    } on FirebaseAuthException catch (e) {
      throw ApiException(mensajeErrorAuth(e.code));
    }
  }

  Future<User> registrar(String correo, String contrasena, String nombre) => _envolver(() async {
        final cred = await _auth.createUserWithEmailAndPassword(email: correo, password: contrasena);
        await cred.user!.updateDisplayName(nombre);
        return cred.user!;
      });

  Future<User> ingresar(String correo, String contrasena) => _envolver(() async {
        final cred = await _auth.signInWithEmailAndPassword(email: correo, password: contrasena);
        return cred.user!;
      });

  Future<void> enviarRestablecimiento(String correo) =>
      _envolver(() => _auth.sendPasswordResetEmail(email: correo));

  /// Google Sign-In (se conserva de la Práctica 5), ahora como credencial de Firebase.
  /// Devuelve null si el usuario cancela.
  Future<User?> ingresarConGoogle() async {
    if (!googleConfigurado) {
      throw ApiException('Falta GOOGLE_SERVER_CLIENT_ID al compilar la app (ver README).');
    }
    try {
      _googleInit ??= GoogleSignIn.instance.initialize(serverClientId: googleServerClientId);
      await _googleInit;
      final cuenta = await GoogleSignIn.instance.authenticate();
      final idToken = cuenta.authentication.idToken;
      if (idToken == null) throw ApiException('Google no devolvió un id_token.');
      final cred = await _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
      return cred.user;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw ApiException('No se pudo iniciar sesión con Google (${e.code.name}).');
    } on FirebaseAuthException catch (e) {
      throw ApiException(mensajeErrorAuth(e.code));
    }
  }

  /// Rol desde el token verificado por Firebase (custom claim `admin`).
  /// [forzar] pide un token nuevo, p. ej. después de que el backend cambió el rol.
  Future<bool> esAdmin({bool forzar = false}) async {
    final u = _auth.currentUser;
    if (u == null) return false;
    try {
      final r = await u.getIdTokenResult(forzar);
      return r.claims?['admin'] == true;
    } on FirebaseAuthException catch (e) {
      throw ApiException(mensajeErrorAuth(e.code));
    }
  }

  /// ID token vigente para el backend (Firebase lo renueva cuando está por expirar).
  Future<String?> idToken() async {
    try {
      return await _auth.currentUser?.getIdToken();
    } on FirebaseAuthException {
      return null; // Sesión revocada o sin red al renovar: el backend responderá 401.
    }
  }

  Future<void> cerrarSesion() async {
    final eraGoogle = _auth.currentUser?.providerData.any((p) => p.providerId == 'google.com') ?? false;
    await _auth.signOut();
    if (eraGoogle && googleConfigurado) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // La sesión de Firebase ya se cerró; esto sólo limpia el selector de cuentas.
      }
    }
  }
}
