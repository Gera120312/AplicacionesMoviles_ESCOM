import 'dart:math';

final Random _aleatorio = Random.secure();

/// Identificador corto, aleatorio y sin significado (no contiene datos del
/// usuario). 16 caracteres hexadecimales = 64 bits.
String nuevoId([int bytes = 8]) {
  final buffer = StringBuffer();
  for (var i = 0; i < bytes; i++) {
    buffer.write(_aleatorio.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// UUIDs del servicio GATT de cada función. Se documentan en
/// `docs/PROTOCOLO.md`. Cada servicio tiene una característica de escritura
/// (central → periférico) y una de notificación (periférico → central).
abstract final class UuidsBle {
  static const servicioJuego = '6c1d4500-0001-4e50-9a36-0000000000a1';
  static const servicioArchivos = '6c1d4500-0002-4e50-9a36-0000000000a1';
  static const servicioWeb = '6c1d4500-0003-4e50-9a36-0000000000a1';

  /// Escritura con respuesta: central → periférico.
  static const caracteristicaRx = '6c1d4500-1001-4e50-9a36-0000000000a1';

  /// Notificación: periférico → central.
  static const caracteristicaTx = '6c1d4500-1002-4e50-9a36-0000000000a1';
}
