import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'api/api_client.dart';
import 'nube/auth_service.dart';
import 'nube/perfil.dart';
import 'nube/push_service.dart';
import 'repository.dart';

/// Estado global: sesión (Firebase Authentication), rol, conectividad, sincronización y push.
///
/// Práctica 5: sesión con token propio del backend.
/// Práctica 7: la identidad es el UID validado por Firebase; el rol es el claim `admin`.
class AppController extends ChangeNotifier {
  AppController({
    required this.api,
    required this.repo,
    required this.connectivity,
    required this.auth,
    required this.perfiles,
    required this.push,
  });

  final ApiClient api;
  final AppRepository repo;
  final Connectivity connectivity;
  final AuthService auth;
  final PerfilRepositorio perfiles;
  final PushService push;

  String? uid;
  String? username;
  String? email;
  bool isAdmin = false;
  String provider = 'password';
  bool online = true;
  bool syncing = false;
  int pending = 0;
  String? lastSync;
  String? lastMessage;

  /// Motivo por el que la app cerró la sesión sola (p. ej. sesión revocada). Se muestra al
  /// volver a la pantalla de ingreso.
  String? avisoSesion;

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _retryTimer;

  bool get loggedIn => uid != null;

  Future<void> init() async {
    final actual = auth.usuario;
    if (actual != null) {
      // Restauración: Firebase conserva la sesión entre aperturas. Sin red se entra con los
      // datos locales; con red, el backend valida el ID token y un 401 cierra la sesión.
      _tomarUsuario(actual);
      username = await perfiles.nombre(actual.uid) ?? username;
      try {
        isAdmin = await auth.esAdmin();
      } on ApiException {
        isAdmin = false;
      }
    }
    online = _isOnline(await connectivity.checkConnectivity());
    _connSub = connectivity.onConnectivityChanged.listen((results) {
      final wasOnline = online;
      online = _isOnline(results);
      notifyListeners();
      if (!wasOnline && online && loggedIn) {
        unawaited(sync());
        unawaited(push.alIniciarSesion()); // reintenta el registro del token si quedó pendiente
      }
    });
    await refreshStatus();
    if (loggedIn) {
      unawaited(push.alIniciarSesion());
      if (online) unawaited(sync());
    }
  }

  void _tomarUsuario(User u) {
    uid = u.uid;
    email = u.email;
    username = (u.displayName?.trim().isNotEmpty ?? false) ? u.displayName : (u.email ?? u.uid);
    provider = u.providerData.any((p) => p.providerId == 'google.com') ? 'google' : 'password';
  }

  bool _isOnline(List<ConnectivityResult> results) => results.any((r) => r != ConnectivityResult.none);

  Future<void> refreshStatus() async {
    pending = await repo.pendingCount();
    lastSync = await repo.lastSync();
    notifyListeners();
  }

  Future<void> login(String correo, String contrasena) async {
    final u = await auth.ingresar(correo, contrasena);
    await _startSession(u);
  }

  Future<void> register(String correo, String contrasena, String nombre) async {
    final u = await auth.registrar(correo, contrasena, nombre);
    await _startSession(u, nombre: nombre);
  }

  Future<void> loginWithGoogle() async {
    final u = await auth.ingresarConGoogle();
    if (u == null) return; // Canceló.
    await _startSession(u);
  }

  Future<void> _startSession(User u, {String? nombre}) async {
    // Evita mezclar datos: si otra cuenta dejó cambios sin subir, no se cambia de cuenta.
    final owner = await repo.owner();
    final pendingNow = await repo.pendingCount();
    if (owner != null && owner != u.uid && pendingNow > 0) {
      await auth.cerrarSesion();
      throw ApiException(
        'Hay $pendingNow cambio(s) sin sincronizar de otra cuenta en este teléfono. '
        'Inicia sesión con esa cuenta para subirlos.',
      );
    }
    try {
      await perfiles.asegurar(u.uid, nombre ?? u.displayName ?? (u.email ?? '').split('@').first);
    } catch (_) {
      // Sin red el perfil se crea desde la caché de Firestore y se sube al reconectar.
    }
    if (owner != u.uid) await repo.switchOwner(u.uid);
    avisoSesion = null;
    lastMessage = null;
    _tomarUsuario(u);
    username = nombre ?? await perfiles.nombre(u.uid) ?? username;
    try {
      isAdmin = await auth.esAdmin(forzar: true);
    } on ApiException {
      isAdmin = false;
    }
    await refreshStatus();
    unawaited(push.alIniciarSesion());
    unawaited(sync());
  }

  /// Vuelve a leer el rol (p. ej. después de `manage.py set-admin`).
  Future<bool> refrescarRol() async {
    isAdmin = await auth.esAdmin(forzar: true);
    notifyListeners();
    return isAdmin;
  }

  void actualizarNombre(String nombre) {
    username = nombre;
    notifyListeners();
  }

  Future<void> sync() async {
    if (syncing || !loggedIn) return;
    syncing = true;
    notifyListeners();
    final report = await repo.syncNow().whenComplete(() => syncing = false);
    lastMessage = report.message;
    if (report.status == SyncStatus.unauthenticated) {
      await push.alCerrarSesion();
      avisoSesion = 'Tu sesión expiró o fue revocada (por ejemplo, cambió tu rol). Inicia sesión de nuevo.';
      await _endSession();
      return;
    }
    await refreshStatus();
    _retryTimer?.cancel();
    if (report.status == SyncStatus.offline && pending > 0) {
      _retryTimer = Timer(const Duration(seconds: 30), () {
        if (online) unawaited(sync());
      });
    }
  }

  Future<void> afterLocalChange() async {
    await refreshStatus();
    if (online) unawaited(sync());
  }

  /// Cierra la sesión: primero desvincula el token FCM (aún con ID token válido) y después
  /// cierra Firebase. Los cambios pendientes del inventario se conservan para esta cuenta.
  Future<void> logout() async {
    _retryTimer?.cancel();
    await push.alCerrarSesion();
    await _endSession();
  }

  Future<void> _endSession() async {
    await auth.cerrarSesion();
    uid = null;
    username = null;
    email = null;
    isAdmin = false;
    provider = 'password';
    notifyListeners();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }
}
