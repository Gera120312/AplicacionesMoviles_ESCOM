import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'politica_web.dart';

class RespuestaHttp {
  const RespuestaHttp({
    required this.estado,
    required this.bytes,
    this.contentType,
    this.location,
  });

  final int estado;
  final Uint8List bytes;
  final String? contentType;
  final String? location;

  bool get esRedireccion => estado >= 300 && estado < 400 && location != null;
}

/// Interfaz HTTP del intermediario. No sigue redirecciones por sí misma: el
/// intermediario valida cada salto con [PoliticaWeb].
abstract class ClienteHttp {
  Future<RespuestaHttp> obtener(Uri uri, {required Duration tiempo, required int maxBytes});
}

/// Implementación con `dart:io`. Antes de conectar resuelve el dominio y
/// rechaza direcciones privadas (defensa ante DNS que apunte a la red local).
class ClienteHttpIo implements ClienteHttp {
  ClienteHttpIo() : _cliente = HttpClient() {
    _cliente
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'P6-ConsultaBLE/1.0 (practica academica)'
      ..autoUncompress = true;
  }

  final HttpClient _cliente;

  @override
  Future<RespuestaHttp> obtener(Uri uri, {required Duration tiempo, required int maxBytes}) async {
    final reloj = Stopwatch()..start();
    final List<InternetAddress> direcciones;
    try {
      direcciones = await InternetAddress.lookup(uri.host).timeout(tiempo);
    } on SocketException {
      throw const RechazoWeb('SIN_INTERNET', 'El intermediario no tiene Internet (DNS)');
    }
    if (direcciones.isEmpty || direcciones.any(PoliticaWeb.esDireccionPrivada)) {
      throw const RechazoWeb('DESTINO', 'El dominio resuelve a una red privada');
    }
    Duration restante() {
      final r = tiempo - reloj.elapsed;
      if (r <= Duration.zero) {
        throw const RechazoWeb('TIMEOUT', 'Tiempo máximo agotado');
      }
      return r;
    }

    try {
      final peticion = await _cliente.getUrl(uri).timeout(restante());
      peticion
        ..followRedirects = false
        ..headers.set(HttpHeaders.acceptHeader, 'application/json, text/*;q=0.9, image/jpeg, image/png');
      final respuesta = await peticion.close().timeout(restante());
      final declarado = respuesta.contentLength;
      if (declarado > maxBytes) {
        await respuesta.detachSocket().then((s) => s.destroy()).catchError((_) {});
        throw const RechazoWeb('DEMASIADO_GRANDE', 'La respuesta supera el límite');
      }
      final buffer = BytesBuilder(copy: false);
      await for (final bloque in respuesta.timeout(restante())) {
        buffer.add(bloque);
        if (buffer.length > maxBytes) {
          throw const RechazoWeb('DEMASIADO_GRANDE', 'La respuesta supera el límite');
        }
      }
      return RespuestaHttp(
        estado: respuesta.statusCode,
        bytes: buffer.takeBytes(),
        contentType: respuesta.headers.contentType?.toString(),
        location: respuesta.headers.value(HttpHeaders.locationHeader),
      );
    } on TimeoutException {
      throw const RechazoWeb('TIMEOUT', 'Tiempo máximo agotado');
    } on HandshakeException {
      throw const RechazoWeb('TLS', 'Error de certificado TLS');
    } on SocketException {
      throw const RechazoWeb('SIN_INTERNET', 'El intermediario no tiene Internet');
    } on HttpException catch (error) {
      throw RechazoWeb('HTTP', error.message);
    }
  }

  void cerrar() => _cliente.close(force: true);
}
