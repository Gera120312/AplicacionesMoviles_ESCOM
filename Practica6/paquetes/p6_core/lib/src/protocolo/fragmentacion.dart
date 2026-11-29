import 'dart:typed_data';

import 'mensaje.dart';

/// Formato binario de una trama BLE:
///
/// ```
/// byte 0      : 0x50 ('P'), marca de trama de la práctica 6
/// bytes 1..2  : id del mensaje (uint16, big endian)
/// bytes 3..4  : índice de la trama (uint16)
/// bytes 5..6  : total de tramas del mensaje (uint16)
/// bytes 7..   : fragmento del mensaje codificado
/// ```
///
/// El tamaño de cada trama se calcula con la capacidad negociada del enlace
/// (`getMaximumWriteLength` / `getMaximumNotifyLength`); no se fija un tamaño
/// universal de paquete.
abstract final class Trama {
  static const int marca = 0x50;
  static const int cabecera = 7;

  /// Mínimo que permite ATT con MTU 23 (23 - 3 bytes de cabecera ATT).
  static const int minimo = 20;
}

class Fragmentador {
  int _siguienteId = 0;

  List<Uint8List> fragmentar(Uint8List mensaje, int maxTrama) {
    if (maxTrama < Trama.minimo) {
      throw ArgumentError.value(maxTrama, 'maxTrama', 'Menor a ${Trama.minimo}');
    }
    final util = maxTrama - Trama.cabecera;
    final total = mensaje.isEmpty ? 1 : (mensaje.length + util - 1) ~/ util;
    if (total > 0xFFFF) {
      throw const ProtocoloException('TAMANO', 'Demasiadas tramas');
    }
    final id = _siguienteId;
    _siguienteId = (_siguienteId + 1) & 0xFFFF;
    final tramas = <Uint8List>[];
    for (var i = 0; i < total; i++) {
      final inicio = i * util;
      final fin = (inicio + util) > mensaje.length
          ? mensaje.length
          : inicio + util;
      final trama = Uint8List(Trama.cabecera + fin - inicio);
      final datos = ByteData.sublistView(trama);
      datos.setUint8(0, Trama.marca);
      datos.setUint16(1, id);
      datos.setUint16(3, i);
      datos.setUint16(5, total);
      trama.setRange(Trama.cabecera, trama.length, mensaje, inicio);
      tramas.add(trama);
    }
    return tramas;
  }
}

class _Parcial {
  _Parcial(this.total, this.creado) : partes = List<Uint8List?>.filled(total, null);

  final int total;
  final DateTime creado;
  final List<Uint8List?> partes;
  int recibidas = 0;
  int bytes = 0;
}

/// Reensambla tramas. Descarta tramas inválidas, duplicadas o mensajes
/// incompletos que superan [caducidad].
class Reensamblador {
  Reensamblador({
    this.caducidad = const Duration(seconds: 20),
    DateTime Function()? reloj,
  }) : _reloj = reloj ?? DateTime.now;

  final Duration caducidad;
  final DateTime Function() _reloj;
  final Map<int, _Parcial> _parciales = <int, _Parcial>{};
  int descartadas = 0;

  /// Devuelve el mensaje completo cuando llega la última trama; `null` si aún
  /// faltan tramas o si la trama se descartó.
  Uint8List? agregar(List<int> bytes) {
    _purgar();
    if (bytes.length < Trama.cabecera || bytes[0] != Trama.marca) {
      descartadas++;
      return null;
    }
    final datos = ByteData.sublistView(Uint8List.fromList(bytes));
    final id = datos.getUint16(1);
    final indice = datos.getUint16(3);
    final total = datos.getUint16(5);
    if (total == 0 || indice >= total) {
      descartadas++;
      return null;
    }
    var parcial = _parciales[id];
    if (parcial == null || parcial.total != total) {
      parcial = _Parcial(total, _reloj());
      _parciales[id] = parcial;
    }
    if (parcial.partes[indice] != null) {
      descartadas++;
      return null;
    }
    final fragmento = Uint8List.fromList(bytes.sublist(Trama.cabecera));
    parcial.bytes += fragmento.length;
    if (parcial.bytes > Mensaje.tamanoMaximo) {
      _parciales.remove(id);
      descartadas++;
      return null;
    }
    parcial.partes[indice] = fragmento;
    parcial.recibidas++;
    if (parcial.recibidas < total) return null;
    _parciales.remove(id);
    final resultado = BytesBuilder(copy: false);
    for (final parte in parcial.partes) {
      resultado.add(parte!);
    }
    return resultado.takeBytes();
  }

  int get pendientes => _parciales.length;

  void reiniciar() => _parciales.clear();

  void _purgar() {
    final limite = _reloj().subtract(caducidad);
    _parciales.removeWhere((_, parcial) {
      final vencido = parcial.creado.isBefore(limite);
      if (vencido) descartadas++;
      return vencido;
    });
  }
}
