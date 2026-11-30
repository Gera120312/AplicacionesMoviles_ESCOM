/// Configuración inyectada al compilar con --dart-define (no se guardan valores en el código).
///
/// URL base del backend:
/// - Emulador Android en desarrollo: 10.0.2.2 apunta al localhost de la PC (HTTP sólo en debug).
/// - Builds release: HTTPS obligatorio (por ejemplo, el túnel de Docker Compose).
///
/// Ejemplos:
///   flutter run --dart-define=API_BASE_URL=https://xxxx.trycloudflare.com
///   flutter run --dart-define=USE_EMULATORS=true      (Firebase Emulator Suite, sin proyecto real)
const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:5000',
);

/// ID del cliente OAuth "Web" que Firebase crea al habilitar Google como proveedor
/// (`default_web_client_id`). Es público, no secreto. Vacío = el botón de Google lo explica.
const String googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

/// true: Auth y Firestore apuntan al Firebase Emulator Suite (`Practica7/firebase`).
/// FCM no tiene emulador, así que en este modo las notificaciones push quedan desactivadas.
const bool usarEmuladores = bool.fromEnvironment('USE_EMULATORS');

/// Host de los emuladores visto desde el dispositivo (10.0.2.2 = PC desde el emulador Android).
const String hostEmuladores = String.fromEnvironment('EMULATOR_HOST', defaultValue: '10.0.2.2');
