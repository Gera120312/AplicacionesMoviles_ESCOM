import 'dart:io';

class RechazoWeb implements Exception {
  const RechazoWeb(this.codigo, this.mensaje);

  final String codigo;
  final String mensaje;

  @override
  String toString() => '$codigo: $mensaje';
}

class RecursoPrueba {
  const RecursoPrueba(this.titulo, this.url, this.formato, this.proposito);

  final String titulo;
  final String url;
  final String formato;
  final String proposito;
}

/// Conjunto documentado de recursos HTTPS de prueba (ver docs/CONSULTA_WEB.md).
const List<RecursoPrueba> catalogoPruebas = <RecursoPrueba>[
  RecursoPrueba(
    'Publicación de ejemplo',
    'https://jsonplaceholder.typicode.com/posts/1',
    'JSON',
    'Respuesta JSON pequeña',
  ),
  RecursoPrueba(
    'Lista de pendientes',
    'https://jsonplaceholder.typicode.com/todos?_limit=5',
    'JSON',
    'Arreglo JSON con parámetros',
  ),
  RecursoPrueba(
    'Resumen Wikipedia: IPN',
    'https://es.wikipedia.org/api/rest_v1/page/summary/Instituto_Polit%C3%A9cnico_Nacional',
    'JSON',
    'API pública con acentos',
  ),
  RecursoPrueba(
    'Frase de GitHub',
    'https://api.github.com/zen',
    'Texto',
    'Texto plano',
  ),
  RecursoPrueba(
    'httpbin JSON',
    'https://httpbin.org/json',
    'JSON',
    'JSON anidado',
  ),
  RecursoPrueba(
    'httpbin XML',
    'https://httpbin.org/xml',
    'XML',
    'Texto XML',
  ),
  RecursoPrueba(
    'Imagen JPEG pequeña',
    'https://httpbin.org/image/jpeg',
    'JPEG',
    'Ampliación: imagen pequeña',
  ),
  RecursoPrueba(
    'Redirección permitida',
    'https://httpbin.org/redirect-to?url=https%3A%2F%2Fhttpbin.org%2Fget',
    'JSON',
    'Redirección validada salto por salto',
  ),
  RecursoPrueba(
    'Redirección a destino no autorizado',
    'https://httpbin.org/redirect-to?url=https%3A%2F%2Fexample.com%2F',
    'Error',
    'Debe rechazarse (dominio fuera de la lista)',
  ),
  RecursoPrueba(
    'Respuesta lenta (timeout)',
    'https://httpbin.org/delay/10',
    'Error',
    'Debe agotar el tiempo máximo',
  ),
  RecursoPrueba(
    'Destino privado (rechazo)',
    'https://192.168.1.1/',
    'Error',
    'Debe rechazarse en el intermediario',
  ),
];

/// Reglas del intermediario. Se aplican en A (autoritativo) y también en B
/// para dar retroalimentación inmediata.
class PoliticaWeb {
  const PoliticaWeb({
    this.dominios = const <String>{
      'jsonplaceholder.typicode.com',
      'es.wikipedia.org',
      'api.github.com',
      'httpbin.org',
    },
    this.maxBytes = 64 * 1024,
    this.maxBytesImagen = 48 * 1024,
    this.tiempoMaximo = const Duration(seconds: 8),
    this.maxRedirecciones = 3,
    this.maxPorMinuto = 20,
    this.maxLongitudUrl = 512,
  });

  final Set<String> dominios;
  final int maxBytes;
  final int maxBytesImagen;
  final Duration tiempoMaximo;
  final int maxRedirecciones;
  final int maxPorMinuto;
  final int maxLongitudUrl;

  static const Set<String> tiposTexto = <String>{
    'text/plain',
    'text/html',
    'text/xml',
    'application/json',
    'application/xml',
    'application/problem+json',
  };
  static const Set<String> tiposImagen = <String>{'image/jpeg', 'image/png'};

  Uri validar(String texto) {
    final limpio = texto.trim();
    if (limpio.isEmpty) {
      throw const RechazoWeb('URL', 'Escribe una dirección');
    }
    if (limpio.length > maxLongitudUrl) {
      throw const RechazoWeb('URL', 'La dirección es demasiado larga');
    }
    final Uri uri;
    try {
      uri = Uri.parse(limpio);
    } on FormatException {
      throw const RechazoWeb('URL', 'Dirección mal formada');
    }
    return validarUri(uri);
  }

  Uri validarUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https') {
      throw const RechazoWeb('ESQUEMA', 'Sólo se permite HTTPS');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const RechazoWeb('URL', 'No se admiten credenciales en la URL');
    }
    final host = uri.host.toLowerCase();
    if (host.isEmpty) {
      throw const RechazoWeb('URL', 'Falta el dominio');
    }
    if (InternetAddress.tryParse(host.replaceAll(RegExp(r'^\[|\]$'), '')) != null) {
      throw const RechazoWeb('DESTINO', 'No se permiten direcciones IP');
    }
    if (host == 'localhost' || host.endsWith('.local') || host.endsWith('.localhost')) {
      throw const RechazoWeb('DESTINO', 'Destino local no permitido');
    }
    if (uri.hasPort && uri.port != 443) {
      throw const RechazoWeb('DESTINO', 'Sólo se permite el puerto 443');
    }
    if (!dominios.contains(host)) {
      throw RechazoWeb('DOMINIO', 'Dominio no autorizado: $host');
    }
    return uri.removeFragment();
  }

  /// Rechaza IP de loopback, privadas, enlace local, CGNAT y multicast.
  static bool esDireccionPrivada(InternetAddress direccion) {
    if (direccion.isLoopback || direccion.isLinkLocal || direccion.isMulticast) {
      return true;
    }
    final b = direccion.rawAddress;
    if (direccion.type == InternetAddressType.IPv4) {
      return b[0] == 0 ||
          b[0] == 10 ||
          (b[0] == 100 && b[1] >= 64 && b[1] <= 127) ||
          (b[0] == 169 && b[1] == 254) ||
          (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
          (b[0] == 192 && b[1] == 168) ||
          b[0] >= 224;
    }
    // IPv6: ULA fc00::/7 y IPv4 mapeada a privada.
    if ((b[0] & 0xFE) == 0xFC) return true;
    final mapeada = b.sublist(0, 10).every((x) => x == 0) && b[10] == 0xFF && b[11] == 0xFF;
    if (mapeada) {
      return esDireccionPrivada(InternetAddress.fromRawAddress(b.sublist(12)));
    }
    return false;
  }

  /// Normaliza `Content-Type` y decide si se admite.
  static String? tipoAdmitido(String? contentType) {
    if (contentType == null) return null;
    final tipo = contentType.split(';').first.trim().toLowerCase();
    if (tiposTexto.contains(tipo) || tiposImagen.contains(tipo)) return tipo;
    if (tipo.startsWith('text/')) return 'text/plain';
    return null;
  }
}

/// Limita el número de solicitudes por ventana deslizante de un minuto.
class LimitadorTasa {
  LimitadorTasa(this.maximo, {DateTime Function()? reloj})
    : _reloj = reloj ?? DateTime.now;

  final int maximo;
  final DateTime Function() _reloj;
  final List<DateTime> _marcas = <DateTime>[];

  bool permitir() {
    final ahora = _reloj();
    _marcas.removeWhere((m) => ahora.difference(m) > const Duration(minutes: 1));
    if (_marcas.length >= maximo) return false;
    _marcas.add(ahora);
    return true;
  }
}
