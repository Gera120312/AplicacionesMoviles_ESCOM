/// URL base de la API.
/// - Emulador Android: 10.0.2.2 apunta al localhost de la PC.
/// - Teléfono físico: usa la IP de la PC en la red local.
/// - Demostración con HTTPS (requisito de la práctica): usa un túnel HTTPS.
///
/// Ejemplo: flutter run --dart-define=API_BASE_URL=https://mi-tunel.example.com
const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:5000',
);
