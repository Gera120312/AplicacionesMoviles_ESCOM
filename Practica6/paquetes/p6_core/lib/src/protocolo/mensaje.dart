import 'dart:convert';
import 'dart:typed_data';

/// Versión del protocolo de aplicación. Un extremo con otra versión
/// recibe un error `VERSION` y la sesión no continúa.
const int versionProtocolo = 1;

/// Canales lógicos que viajan sobre el mismo enlace BLE.
abstract final class Canal {
  static const juego = 'juego';
  static const archivo = 'archivo';
  static const web = 'web';
  static const control = 'ctl';

  static const todos = <String>{juego, archivo, web, control};
}

class ProtocoloException implements Exception {
  const ProtocoloException(this.codigo, this.mensaje);

  final String codigo;
  final String mensaje;

  @override
  String toString() => 'ProtocoloException($codigo): $mensaje';
}

/// Sobre común de todos los mensajes.
///
/// * `v`: versión del protocolo.
/// * `c`: canal (`juego`, `archivo`, `web`, `ctl`).
/// * `t`: tipo de mensaje dentro del canal.
/// * `s`: identificador de sesión (partida, transferencia o petición).
/// * `n`: número de secuencia del emisor dentro de la sesión.
/// * `b`: cuerpo específico del tipo.
class Mensaje {
  const Mensaje({
    required this.canal,
    required this.tipo,
    required this.sesion,
    required this.secuencia,
    this.cuerpo = const <String, Object?>{},
    this.version = versionProtocolo,
  });

  final int version;
  final String canal;
  final String tipo;
  final String sesion;
  final int secuencia;
  final Map<String, Object?> cuerpo;

  /// Tamaño máximo de un mensaje ya reensamblado.
  static const int tamanoMaximo = 128 * 1024;

  Map<String, Object?> toJson() => <String, Object?>{
    'v': version,
    'c': canal,
    't': tipo,
    's': sesion,
    'n': secuencia,
    'b': cuerpo,
  };

  Uint8List codificar() {
    final bytes = utf8.encode(jsonEncode(toJson()));
    if (bytes.length > tamanoMaximo) {
      throw const ProtocoloException('TAMANO', 'El mensaje excede el máximo');
    }
    return Uint8List.fromList(bytes);
  }

  static Mensaje decodificar(List<int> bytes) {
    if (bytes.length > tamanoMaximo) {
      throw const ProtocoloException('TAMANO', 'El mensaje excede el máximo');
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const ProtocoloException('FORMATO', 'JSON inválido');
    }
    return fromJson(json);
  }

  static Mensaje fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const ProtocoloException('FORMATO', 'Se esperaba un objeto');
    }
    final version = json['v'];
    final canal = json['c'];
    final tipo = json['t'];
    final sesion = json['s'];
    final secuencia = json['n'];
    final cuerpo = json['b'] ?? const <String, Object?>{};
    if (version is! int) {
      throw const ProtocoloException('FORMATO', 'Falta la versión');
    }
    if (version != versionProtocolo) {
      throw ProtocoloException(
        'VERSION',
        'Versión $version no compatible con $versionProtocolo',
      );
    }
    if (canal is! String || !Canal.todos.contains(canal)) {
      throw const ProtocoloException('FORMATO', 'Canal desconocido');
    }
    if (tipo is! String || tipo.isEmpty || tipo.length > 32) {
      throw const ProtocoloException('FORMATO', 'Tipo inválido');
    }
    if (sesion is! String || sesion.length > 64) {
      throw const ProtocoloException('FORMATO', 'Sesión inválida');
    }
    if (secuencia is! int || secuencia < 0) {
      throw const ProtocoloException('FORMATO', 'Secuencia inválida');
    }
    if (cuerpo is! Map<String, Object?>) {
      throw const ProtocoloException('FORMATO', 'Cuerpo inválido');
    }
    return Mensaje(
      version: version,
      canal: canal,
      tipo: tipo,
      sesion: sesion,
      secuencia: secuencia,
      cuerpo: cuerpo,
    );
  }

  @override
  String toString() => 'Mensaje($canal/$tipo s=$sesion n=$secuencia)';
}
