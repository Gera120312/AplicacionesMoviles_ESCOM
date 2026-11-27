import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'api/api_client.dart';
import 'repository.dart';
import 'services/session_store.dart';

/// Estado global: sesión, conectividad y sincronización.
class AppController extends ChangeNotifier {
  AppController({
    required this.api,
    required this.repo,
    required this.session,
    required this.connectivity,
  });

  final ApiClient api;
  final AppRepository repo;
  final SessionStore session;
  final Connectivity connectivity;

  String? username;
  bool isAdmin = false;
  bool online = true;
  bool syncing = false;
  int pending = 0;
  String? lastSync;
  String? lastMessage;

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _retryTimer;

  bool get loggedIn => username != null;

  Future<void> init() async {
    if (await session.readToken() != null) {
      username = await session.readUsername();
      isAdmin = await session.readIsAdmin();
    }
    online = _isOnline(await connectivity.checkConnectivity());
    _connSub = connectivity.onConnectivityChanged.listen((results) {
      final wasOnline = online;
      online = _isOnline(results);
      notifyListeners();
      // Al recuperar la conexión se sincroniza automáticamente.
      if (!wasOnline && online && loggedIn) unawaited(sync());
    });
    await refreshStatus();
    if (online && loggedIn) unawaited(sync());
  }

  bool _isOnline(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  Future<void> refreshStatus() async {
    pending = await repo.pendingCount();
    lastSync = await repo.lastSync();
    notifyListeners();
  }

  Future<void> login(String user, String password) async {
    final owner = await repo.owner();
    final pendingNow = await repo.pendingCount();
    if (owner != null && owner != user && pendingNow > 0) {
      throw ApiException(
        'Hay $pendingNow cambio(s) sin sincronizar de la cuenta "$owner". '
        'Inicia sesión con esa cuenta para subirlos.',
      );
    }

    final data = await api.request(
      'POST',
      '/login',
      body: {'username': user, 'password': password},
      auth: false,
    );
    if (data is! Map || data['token'] is! String) {
      throw ApiException('Respuesta de login malformada');
    }

    final admin = data['is_admin'] == true;
    await session.save(token: data['token'] as String, username: user, isAdmin: admin);
    if (owner != user) await repo.switchOwner(user);
    username = user;
    isAdmin = admin;
    await refreshStatus();
    unawaited(sync());
  }

  Future<void> register(String user, String password) async {
    await api.request(
      'POST',
      '/register',
      body: {'username': user, 'password': password},
      auth: false,
    );
    await login(user, password);
  }

  Future<void> sync() async {
    if (syncing || !loggedIn) return;
    syncing = true;
    notifyListeners();

    final report = await repo.syncNow().whenComplete(() {
      syncing = false;
    });
    lastMessage = report.message;

    if (report.status == SyncStatus.unauthenticated) {
      await _endSession();
      return;
    }

    await refreshStatus();
    _retryTimer?.cancel();
    if (report.status == SyncStatus.offline && pending > 0) {
      // Reintento razonable: cada 30 segundos mientras haya cambios pendientes.
      _retryTimer = Timer(const Duration(seconds: 30), () {
        if (online) unawaited(sync());
      });
    }
  }

  /// Se llama después de cada escritura local: actualiza contadores y sincroniza.
  Future<void> afterLocalChange() async {
    await refreshStatus();
    if (online) unawaited(sync());
  }

  /// Cierra la sesión pero conserva los cambios pendientes. Se subirán al volver a
  /// iniciar sesión con la misma cuenta.
  Future<void> logout() async {
    _retryTimer?.cancel();
    await _endSession();
  }

  Future<void> _endSession() async {
    await session.clear();
    username = null;
    isAdmin = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }
}
