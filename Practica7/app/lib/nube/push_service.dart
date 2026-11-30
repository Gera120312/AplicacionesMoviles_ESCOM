// Se usan los tokens de registro (getToken/onTokenRefresh/deleteToken), que firebase_messaging 17
// marca como obsoletos a favor del Installation ID: el backend envía con el Admin SDK de Python a
// `Message(token=...)` (API HTTP v1), que espera tokens de registro.
// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../config.dart';

/// Se ejecuta en un isolate aparte cuando llega un mensaje con la app en segundo plano o
/// detenida. El sistema ya muestra la notificación visible (genérica); aquí no se guarda nada
/// porque el contenido real vive en Firestore y se lee al abrir la app.
@pragma('vm:entry-point')
Future<void> manejadorSegundoPlano(RemoteMessage mensaje) async {}

enum EstadoPermiso { desconocido, concedido, denegado, provisional, noDisponible }

/// Notificaciones push con FCM (Android) y FCM/APNs (iOS).
///
/// - El permiso se pide cuando el usuario toca "Activar notificaciones", no al abrir la app.
/// - El token se registra en el backend asociado a la cuenta (`POST /devices`) y se vuelve a
///   registrar cuando FCM lo renueva (`onTokenRefresh`).
/// - Al cerrar sesión se elimina del backend y se borra en el dispositivo (`deleteToken`), así una
///   cuenta nueva en el mismo teléfono recibe un token distinto y nunca los avisos de la anterior.
class PushService extends ChangeNotifier {
  PushService({required this.api, FirebaseMessaging? messaging})
      : _fm = messaging ?? (usarEmuladores ? null : FirebaseMessaging.instance);

  final ApiClient api;
  final FirebaseMessaging? _fm;

  /// FCM no tiene emulador: en modo emuladores la función se muestra como no disponible.
  bool get disponible => _fm != null;

  EstadoPermiso permiso = EstadoPermiso.desconocido;
  String? tokenRegistrado;
  String? ultimoError;
  DateTime? ultimaRenovacion;

  final _entrantes = StreamController<RemoteMessage>.broadcast();
  final _aperturas = StreamController<RemoteMessage>.broadcast();

  /// Mensajes recibidos con la app en primer plano.
  Stream<RemoteMessage> get entrantes => _entrantes.stream;

  /// Notificaciones tocadas por el usuario (app en segundo plano o detenida).
  Stream<RemoteMessage> get aperturas => _aperturas.stream;

  StreamSubscription<String>? _subRenovacion;
  final List<StreamSubscription<RemoteMessage>> _subs = [];
  RemoteMessage? _inicial;

  Future<void> iniciar() async {
    final fm = _fm;
    if (fm == null) {
      permiso = EstadoPermiso.noDisponible;
      return;
    }
    // En iOS, sin esto el sistema no muestra la notificación con la app en primer plano;
    // aquí se desactiva porque la app muestra su propio aviso dentro de la interfaz.
    await fm.setForegroundNotificationPresentationOptions(alert: false, badge: true, sound: false);
    _subs.add(FirebaseMessaging.onMessage.listen(_entrantes.add));
    _subs.add(FirebaseMessaging.onMessageOpenedApp.listen((m) {
      // Se guarda como pendiente por si no hay sesión: se resolverá al iniciar sesión.
      _inicial = m;
      _aperturas.add(m);
      notifyListeners();
    }));
    _inicial = await fm.getInitialMessage();
    await actualizarPermiso();
  }

  bool get hayAperturaPendiente => _inicial != null;

  /// La notificación tocada que aún no se atendió (abrió la app o llegó sin sesión).
  /// Se entrega una sola vez.
  RemoteMessage? tomarMensajeInicial() {
    final m = _inicial;
    _inicial = null;
    return m;
  }

  static EstadoPermiso _traducir(AuthorizationStatus s) => switch (s) {
        AuthorizationStatus.authorized => EstadoPermiso.concedido,
        AuthorizationStatus.provisional => EstadoPermiso.provisional,
        AuthorizationStatus.denied || AuthorizationStatus.deniedPermanently => EstadoPermiso.denegado,
        AuthorizationStatus.notDetermined => EstadoPermiso.desconocido,
      };

  /// Lee el estado sin preguntar (detecta también una revocación desde Ajustes).
  Future<void> actualizarPermiso() async {
    final fm = _fm;
    if (fm == null) return;
    final s = await fm.getNotificationSettings();
    permiso = _traducir(s.authorizationStatus);
    notifyListeners();
  }

  /// Muestra el diálogo del sistema (Android 13+ / iOS). Si ya se negó, el sistema no vuelve
  /// a preguntar y la UI ofrece abrir Ajustes; la bandeja dentro de la app sigue disponible.
  Future<EstadoPermiso> solicitarPermiso() async {
    final fm = _fm;
    if (fm == null) return EstadoPermiso.noDisponible;
    try {
      final s = await fm.requestPermission(alert: true, badge: true, sound: true);
      permiso = _traducir(s.authorizationStatus);
    } catch (e) {
      ultimoError = 'No se pudo solicitar el permiso: $e';
    }
    notifyListeners();
    return permiso;
  }

  String get _plataforma => Platform.isIOS ? 'ios' : 'android';

  /// Registra el token del dispositivo para la cuenta que acaba de iniciar sesión.
  Future<void> alIniciarSesion() async {
    final fm = _fm;
    if (fm == null) return;
    try {
      if (Platform.isIOS) {
        // En iOS el token FCM requiere el token APNs; puede tardar o faltar en el simulador.
        final apns = await fm.getAPNSToken();
        if (apns == null) {
          ultimoError = 'APNs aún no entrega token (en el simulador puede no estar disponible).';
          notifyListeners();
          return;
        }
      }
      await _subRenovacion?.cancel();
      final prefs = await SharedPreferences.getInstance();
      String? token;
      if (prefs.getBool(_claveBorrado) ?? false) {
        // Tras un cierre de sesión, getToken() devuelve el token borrado que sigue en caché:
        // FCM lo acepta pero ya no lo entrega al teléfono. Se fuerza un registro nuevo.
        token = await _cicloNuevoToken(fm);
        await prefs.remove(_claveBorrado);
      } else {
        token = await fm.getToken();
      }
      if (token != null) await _registrar(token);
      _subRenovacion = fm.onTokenRefresh.listen((nuevo) async {
        ultimaRenovacion = DateTime.now();
        await _registrar(nuevo);
      });
    } catch (e) {
      ultimoError = e is ApiException ? e.message : 'No se pudo obtener el token FCM: $e';
      notifyListeners();
    }
  }

  Future<void> _registrar(String token) async {
    try {
      await api.request('POST', '/devices', body: {'token': token, 'platform': _plataforma});
      tokenRegistrado = token;
      ultimoError = null;
    } on ApiException catch (e) {
      // Sin red: se intentará de nuevo en el próximo inicio o renovación.
      ultimoError = 'Token sin registrar: ${e.message}';
    }
    notifyListeners();
  }

  /// Fuerza un token nuevo (prueba de renovación): borra el actual y registra el siguiente.
  Future<void> renovarToken() async {
    final fm = _fm;
    if (fm == null) return;
    final anterior = tokenRegistrado ?? await fm.getToken();
    if (anterior != null) {
      try {
        await api.request('DELETE', '/devices', body: {'token': anterior});
      } on ApiException {
        // Si no se pudo borrar, el backend lo eliminará cuando FCM lo reporte como inválido.
      }
    }
    tokenRegistrado = null;
    notifyListeners();
    final nuevo = await _cicloNuevoToken(fm);
    ultimaRenovacion = DateTime.now();
    if (nuevo != null) await _registrar(nuevo);
  }

  static const _claveBorrado = 'fcm_token_borrado';

  /// Borra el token y espera el que entrega onTokenRefresh. getToken() justo después de
  /// deleteToken() puede devolver el valor anterior en caché, sin registro vigente en FCM.
  Future<String?> _cicloNuevoToken(FirebaseMessaging fm) async {
    final siguiente = fm.onTokenRefresh.first.timeout(const Duration(seconds: 30));
    await fm.deleteToken();
    try {
      return await siguiente;
    } on TimeoutException {
      return fm.getToken();
    }
  }

  /// Desvincula el dispositivo antes de cerrar la sesión de Firebase (aún hay ID token).
  Future<void> alCerrarSesion() async {
    final fm = _fm;
    if (fm == null) return;
    await _subRenovacion?.cancel();
    _subRenovacion = null;
    final token = tokenRegistrado ?? await fm.getToken().catchError((_) => null);
    if (token != null) {
      try {
        await api.request('DELETE', '/devices', body: {'token': token});
      } on ApiException {
        // Sin red: igual se borra el token local; el backend lo descartará como inválido.
      }
    }
    try {
      await fm.deleteToken();
    } catch (_) {}
    // El próximo inicio de sesión debe obtener un registro nuevo (ver _cicloNuevoToken).
    await (await SharedPreferences.getInstance()).setBool(_claveBorrado, true);
    tokenRegistrado = null;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _subRenovacion?.cancel();
    _entrantes.close();
    _aperturas.close();
    super.dispose();
  }
}
