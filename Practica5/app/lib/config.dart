/// Configuración inyectada al compilar con --dart-define (no se guardan valores en el código).
///
/// URL base de la API:
/// - Emulador Android en desarrollo: 10.0.2.2 apunta al localhost de la PC (HTTP solo en debug).
/// - Demostración y builds release: HTTPS obligatorio (por ejemplo, el túnel de Docker Compose).
///
/// Ejemplo:
///   flutter run --dart-define=API_BASE_URL=https://xxxx.trycloudflare.com \
///               --dart-define=GOOGLE_SERVER_CLIENT_ID=1234-abc.apps.googleusercontent.com
const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:5000',
);

/// ID del cliente OAuth tipo "Aplicación web" en Google Cloud. En Android, Google lo usa como
/// audiencia del id_token que valida el backend. Es un identificador público, no un secreto.
/// Vacío = el botón de Google explica que falta configurarlo.
const String googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
