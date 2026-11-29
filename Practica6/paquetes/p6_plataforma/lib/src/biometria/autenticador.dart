import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

enum ResultadoAutenticacion {
  /// El sistema confirmó la identidad (biometría o PIN/patrón del equipo).
  autorizado,

  /// El usuario canceló el diálogo.
  cancelado,

  /// El equipo no tiene bloqueo de pantalla ni biometría configurada: la app
  /// ofrece su alternativa (confirmación explícita escribiendo el nombre).
  sinCredenciales,

  /// Bloqueo temporal o permanente por intentos fallidos.
  bloqueado,

  /// No se pudo mostrar el diálogo o error del sistema.
  error,
}

/// Envuelve `local_auth`. La app **nunca** recibe la huella ni el rostro:
/// el sistema operativo sólo responde sí/no. Tampoco cifra archivos.
class AutenticadorSistema {
  AutenticadorSistema([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;
  String? ultimoDetalle;

  Future<bool> disponible() async {
    try {
      return await _auth.isDeviceSupported();
    } on Object {
      return false;
    }
  }

  Future<List<BiometricType>> biometriasRegistradas() async {
    try {
      return await _auth.getAvailableBiometrics();
    } on Object {
      return const [];
    }
  }

  /// `biometricOnly: false` permite la alternativa del sistema (PIN,
  /// patrón o contraseña del dispositivo) cuando la biometría falla o no
  /// existe.
  Future<ResultadoAutenticacion> autenticar(String motivo) async {
    ultimoDetalle = null;
    try {
      if (!await _auth.isDeviceSupported()) {
        return ResultadoAutenticacion.sinCredenciales;
      }
      final ok = await _auth.authenticate(
        localizedReason: motivo,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      return ok ? ResultadoAutenticacion.autorizado : ResultadoAutenticacion.cancelado;
    } on LocalAuthException catch (e) {
      ultimoDetalle = e.code.name;
      return switch (e.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.timeout ||
        LocalAuthExceptionCode.userRequestedFallback => ResultadoAutenticacion.cancelado,
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noBiometricHardware => ResultadoAutenticacion.sinCredenciales,
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => ResultadoAutenticacion.bloqueado,
        _ => ResultadoAutenticacion.error,
      };
    } on PlatformException catch (e) {
      ultimoDetalle = e.code;
      return ResultadoAutenticacion.error;
    } on MissingPluginException {
      return ResultadoAutenticacion.sinCredenciales;
    }
  }
}
