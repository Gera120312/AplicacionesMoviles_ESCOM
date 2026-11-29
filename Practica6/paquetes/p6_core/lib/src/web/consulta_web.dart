import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../enlace/enlace.dart';
import '../enlace/ids.dart';
import '../protocolo/deduplicador.dart';
import '../protocolo/mensaje.dart';
import 'http_cliente.dart';
import 'politica_web.dart';

abstract final class TipoWeb {
  static const peticion = 'REQ';
  static const respuesta = 'RESP';
}

enum OrigenRespuesta { red, cache }

/// Resultado presentado en el dispositivo B.
class ResultadoConsulta {
  const ResultadoConsulta({
    required this.id,
    required this.url,
    required this.origen,
    required this.ok,
    required this.fecha,
    this.http,
    this.tipo,
    this.texto,
    this.imagen,
    this.bytes = 0,
    this.milisegundos,
    this.urlFinal,
    this.codigoError,
    this.mensajeError,
    this.redirecciones = 0,
  });

  final String id;
  final String url;
  final OrigenRespuesta origen;
  final bool ok;

  /// Momento en que A obtuvo la respuesta de la red.
  final DateTime fecha;
  final int? http;
  final String? tipo;
  final String? texto;
  final Uint8List? imagen;
  final int bytes;

  /// Tiempo total visto por B (petición → respuesta por Bluetooth).
  final int? milisegundos;
  final String? urlFinal;
  final String? codigoError;
  final String? mensajeError;
  final int redirecciones;

  ResultadoConsulta comoCache() => ResultadoConsulta(
    id: id,
    url: url,
    origen: OrigenRespuesta.cache,
    ok: ok,
    fecha: fecha,
    http: http,
    tipo: tipo,
    texto: texto,
    imagen: imagen,
    bytes: bytes,
    milisegundos: 0,
    urlFinal: urlFinal,
    redirecciones: redirecciones,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'url': url,
    'ok': ok,
    'fecha': fecha.toUtc().toIso8601String(),
    'http': http,
    'tipo': tipo,
    'texto': texto,
    'imagen': imagen == null ? null : base64Encode(imagen!),
    'bytes': bytes,
    'urlFinal': urlFinal,
    'redirecciones': redirecciones,
  };

  static ResultadoConsulta fromJson(Map<String, Object?> j) => ResultadoConsulta(
    id: j['id']! as String,
    url: j['url']! as String,
    origen: OrigenRespuesta.cache,
    ok: j['ok']! as bool,
    fecha: DateTime.parse(j['fecha']! as String).toLocal(),
    http: j['http'] as int?,
    tipo: j['tipo'] as String?,
    texto: j['texto'] as String?,
    imagen: j['imagen'] == null ? null : base64Decode(j['imagen']! as String),
    bytes: (j['bytes'] as int?) ?? 0,
    urlFinal: j['urlFinal'] as String?,
    redirecciones: (j['redirecciones'] as int?) ?? 0,
  );
}

/// Registro de lo atendido por el intermediario (pantalla del rol servidor).
class RegistroIntermediario {
  RegistroIntermediario({
    required this.id,
    required this.url,
    required this.instante,
    this.resultado = 'en curso',
    this.milisegundos,
    this.duplicado = false,
  });

  final String id;
  final String url;
  final DateTime instante;
  String resultado;
  int? milisegundos;
  bool duplicado;
}

/// Dispositivo A: tiene Internet, recibe peticiones por Bluetooth, valida y
/// consulta HTTPS, y responde por el mismo enlace.
class IntermediarioWeb {
  IntermediarioWeb({
    required this.enlace,
    required this.http,
    this.politica = const PoliticaWeb(),
    this.alCambiar,
  }) : _limitador = LimitadorTasa(politica.maxPorMinuto) {
    _sub = enlace.mensajes
        .where((m) => m.canal == Canal.web && m.tipo == TipoWeb.peticion)
        .listen(_alPeticion);
  }

  final Enlace enlace;
  final ClienteHttp http;
  final PoliticaWeb politica;
  final void Function()? alCambiar;
  final LimitadorTasa _limitador;
  late final StreamSubscription<Mensaje> _sub;
  final Map<String, Map<String, Object?>> _respondidas = <String, Map<String, Object?>>{};
  final Set<String> _enCurso = <String>{};
  final List<RegistroIntermediario> registros = <RegistroIntermediario>[];
  int _secuencia = 0;
  int consultasDeRed = 0;

  Future<void> _alPeticion(Mensaje m) async {
    final id = m.sesion;
    final previa = _respondidas[id];
    if (previa != null) {
      // Duplicado: se repite la respuesta guardada, no la consulta de red.
      _registrar(id, '${m.cuerpo['url']}', duplicado: true, resultado: 'duplicado (respuesta repetida)');
      await _responder(id, previa);
      return;
    }
    if (_enCurso.contains(id)) {
      _registrar(id, '${m.cuerpo['url']}', duplicado: true, resultado: 'duplicado ignorado');
      return;
    }
    _enCurso.add(id);
    final registro = _registrar(id, '${m.cuerpo['url']}');
    final reloj = Stopwatch()..start();
    Map<String, Object?> cuerpo;
    try {
      if (!_limitador.permitir()) {
        throw const RechazoWeb('LIMITE', 'Demasiadas solicitudes por minuto');
      }
      final url = m.cuerpo['url'];
      if (url is! String) throw const RechazoWeb('URL', 'Falta la dirección');
      cuerpo = await _consultar(politica.validar(url));
      registro.resultado = 'HTTP ${cuerpo['http']}';
    } on RechazoWeb catch (rechazo) {
      cuerpo = <String, Object?>{
        'estado': 'error',
        'codigo': rechazo.codigo,
        'mensaje': rechazo.mensaje,
      };
      registro.resultado = rechazo.codigo;
    } on Object catch (error) {
      cuerpo = <String, Object?>{'estado': 'error', 'codigo': 'HTTP', 'mensaje': '$error'};
      registro.resultado = 'HTTP';
    }
    cuerpo['ms'] = reloj.elapsedMilliseconds;
    cuerpo['fecha'] = DateTime.now().toUtc().toIso8601String();
    registro.milisegundos = reloj.elapsedMilliseconds;
    _enCurso.remove(id);
    _respondidas[id] = cuerpo;
    if (_respondidas.length > 50) _respondidas.remove(_respondidas.keys.first);
    alCambiar?.call();
    await _responder(id, cuerpo);
  }

  Future<Map<String, Object?>> _consultar(Uri inicial) async {
    var uri = inicial;
    for (var salto = 0; salto <= politica.maxRedirecciones; salto++) {
      consultasDeRed++;
      final r = await http.obtener(uri, tiempo: politica.tiempoMaximo, maxBytes: politica.maxBytes);
      if (r.esRedireccion) {
        final siguiente = uri.resolve(r.location!);
        try {
          uri = politica.validarUri(siguiente);
        } on RechazoWeb catch (rechazo) {
          throw RechazoWeb('REDIRECCION', 'Redirección rechazada: ${rechazo.mensaje}');
        }
        continue;
      }
      final tipo = PoliticaWeb.tipoAdmitido(r.contentType);
      if (tipo == null) {
        throw RechazoWeb('TIPO', 'Formato no admitido: ${r.contentType ?? 'desconocido'}');
      }
      final esImagen = PoliticaWeb.tiposImagen.contains(tipo);
      if (esImagen && r.bytes.length > politica.maxBytesImagen) {
        throw const RechazoWeb('DEMASIADO_GRANDE', 'Imagen mayor al límite');
      }
      return <String, Object?>{
        'estado': 'ok',
        'http': r.estado,
        'tipo': tipo,
        'urlFinal': uri.toString(),
        'redirecciones': salto,
        'bytes': r.bytes.length,
        if (esImagen) 'imagen': base64Encode(r.bytes) else 'texto': utf8.decode(r.bytes, allowMalformed: true),
      };
    }
    throw const RechazoWeb('REDIRECCION', 'Demasiadas redirecciones');
  }

  RegistroIntermediario _registrar(String id, String url, {bool duplicado = false, String? resultado}) {
    final registro = RegistroIntermediario(id: id, url: url, instante: DateTime.now(), duplicado: duplicado);
    if (resultado != null) registro.resultado = resultado;
    registros.insert(0, registro);
    if (registros.length > 40) registros.removeLast();
    alCambiar?.call();
    return registro;
  }

  Future<void> _responder(String id, Map<String, Object?> cuerpo) async {
    try {
      await enlace.enviar(
        Mensaje(canal: Canal.web, tipo: TipoWeb.respuesta, sesion: id, secuencia: _secuencia++, cuerpo: cuerpo),
      );
    } on Object {
      // Sin enlace: B mostrará timeout o caché.
    }
  }

  Future<void> dispose() => _sub.cancel();
}

/// Dispositivo B: sin Internet. Pide recursos a A, mantiene historial
/// atrás/adelante, favoritos y caché identificada con fecha.
class ClienteWebRemoto {
  ClienteWebRemoto({
    required this.enlace,
    this.politica = const PoliticaWeb(),
    this.espera = const Duration(seconds: 20),
    this.capacidadCache = 30,
    this.alCambiar,
  }) {
    _sub = enlace.mensajes
        .where((m) => m.canal == Canal.web && m.tipo == TipoWeb.respuesta)
        .listen(_alRespuesta);
  }

  Enlace enlace;
  final PoliticaWeb politica;
  final Duration espera;
  final int capacidadCache;
  final void Function()? alCambiar;
  late StreamSubscription<Mensaje> _sub;
  final Map<String, (String, Completer<Mensaje>, Stopwatch)> _pendientes = {};
  final Deduplicador _respondidas = Deduplicador(capacidad: 200);
  final Map<String, ResultadoConsulta> cache = <String, ResultadoConsulta>{};
  final Set<String> favoritos = <String>{};
  final List<String> historial = <String>[];
  int indiceHistorial = -1;
  int _secuencia = 0;
  int respuestasDuplicadas = 0;

  bool get puedeAtras => indiceHistorial > 0;
  bool get puedeAdelante => indiceHistorial >= 0 && indiceHistorial < historial.length - 1;
  bool get ocupado => _pendientes.isNotEmpty;

  /// Cambia el enlace (reconexión) conservando historial y caché.
  void usarEnlace(Enlace nuevo) {
    _sub.cancel();
    enlace = nuevo;
    _sub = enlace.mensajes
        .where((m) => m.canal == Canal.web && m.tipo == TipoWeb.respuesta)
        .listen(_alRespuesta);
  }

  /// Consulta nueva: siempre intenta la red a través de A. Si no hay enlace o
  /// falla, devuelve el error y, si existe, la copia de caché identificada.
  Future<(ResultadoConsulta, ResultadoConsulta?)> consultar(String texto, {bool agregarAlHistorial = true}) async {
    final id = nuevoId();
    final Uri uri;
    try {
      uri = politica.validar(texto);
    } on RechazoWeb catch (r) {
      return (_error(id, texto, r.codigo, r.mensaje), null);
    }
    final url = uri.toString();
    if (agregarAlHistorial) _empujarHistorial(url);
    final copia = cache[url]?.comoCache();
    if (!enlace.estado.conectado) {
      return (_error(id, url, 'SIN_ENLACE', 'Sin conexión Bluetooth con el intermediario'), copia);
    }
    final completer = Completer<Mensaje>();
    final reloj = Stopwatch()..start();
    _pendientes[id] = (url, completer, reloj);
    alCambiar?.call();
    try {
      await enlace.enviar(
        Mensaje(canal: Canal.web, tipo: TipoWeb.peticion, sesion: id, secuencia: _secuencia++, cuerpo: {'url': url}),
      );
      final m = await completer.future.timeout(espera);
      final resultado = _desdeRespuesta(id, url, m.cuerpo, reloj.elapsedMilliseconds);
      if (resultado.ok) _guardarCache(resultado);
      return (resultado, resultado.ok ? null : copia);
    } on TimeoutException {
      return (_error(id, url, 'TIMEOUT', 'El intermediario no respondió a tiempo'), copia);
    } on StateError {
      return (_error(id, url, 'SIN_ENLACE', 'Se perdió la conexión Bluetooth'), copia);
    } on Object {
      return (_error(id, url, 'SIN_ENLACE', 'Error del enlace Bluetooth'), copia);
    } finally {
      _pendientes.remove(id);
      alCambiar?.call();
    }
  }

  /// Navegación local: atrás/adelante muestran la copia de caché si existe; si
  /// no, piden el recurso de nuevo.
  Future<(ResultadoConsulta, ResultadoConsulta?)?> atras() => _mover(-1);
  Future<(ResultadoConsulta, ResultadoConsulta?)?> adelante() => _mover(1);

  Future<(ResultadoConsulta, ResultadoConsulta?)?> _mover(int delta) async {
    final destino = indiceHistorial + delta;
    if (destino < 0 || destino >= historial.length) return null;
    indiceHistorial = destino;
    final url = historial[destino];
    final copia = cache[url];
    alCambiar?.call();
    if (copia != null) return (copia.comoCache(), null);
    return consultar(url, agregarAlHistorial: false);
  }

  void alternarFavorito(String url) {
    if (!favoritos.remove(url)) favoritos.add(url);
    alCambiar?.call();
  }

  void _alRespuesta(Mensaje m) {
    if (!_respondidas.primeraVez(m.sesion)) {
      respuestasDuplicadas++;
      return;
    }
    final pendiente = _pendientes[m.sesion];
    if (pendiente == null) {
      respuestasDuplicadas++;
      return;
    }
    if (!pendiente.$2.isCompleted) pendiente.$2.complete(m);
  }

  ResultadoConsulta _desdeRespuesta(String id, String url, Map<String, Object?> b, int ms) {
    final fecha = DateTime.tryParse('${b['fecha']}')?.toLocal() ?? DateTime.now();
    if (b['estado'] != 'ok') {
      return ResultadoConsulta(
        id: id,
        url: url,
        origen: OrigenRespuesta.red,
        ok: false,
        fecha: fecha,
        milisegundos: ms,
        codigoError: '${b['codigo']}',
        mensajeError: '${b['mensaje']}',
      );
    }
    final imagen = b['imagen'];
    return ResultadoConsulta(
      id: id,
      url: url,
      origen: OrigenRespuesta.red,
      ok: true,
      fecha: fecha,
      http: b['http'] as int?,
      tipo: b['tipo'] as String?,
      texto: b['texto'] as String?,
      imagen: imagen is String ? base64Decode(imagen) : null,
      bytes: (b['bytes'] as int?) ?? 0,
      milisegundos: ms,
      urlFinal: b['urlFinal'] as String?,
      redirecciones: (b['redirecciones'] as int?) ?? 0,
    );
  }

  ResultadoConsulta _error(String id, String url, String codigo, String mensaje) => ResultadoConsulta(
    id: id,
    url: url,
    origen: OrigenRespuesta.red,
    ok: false,
    fecha: DateTime.now(),
    codigoError: codigo,
    mensajeError: mensaje,
  );

  void _empujarHistorial(String url) {
    if (indiceHistorial >= 0 && indiceHistorial < historial.length && historial[indiceHistorial] == url) return;
    if (indiceHistorial < historial.length - 1) {
      historial.removeRange(indiceHistorial + 1, historial.length);
    }
    historial.add(url);
    if (historial.length > 50) historial.removeAt(0);
    indiceHistorial = historial.length - 1;
  }

  void _guardarCache(ResultadoConsulta r) {
    cache.remove(r.url);
    cache[r.url] = r;
    while (cache.length > capacidadCache) {
      cache.remove(cache.keys.first);
    }
  }

  String serializar() => jsonEncode(<String, Object?>{
    'favoritos': favoritos.toList(),
    'historial': historial,
    'indice': indiceHistorial,
    'cache': cache.values.map((r) => r.toJson()).toList(),
  });

  void restaurar(String? json) {
    if (json == null) return;
    try {
      final j = jsonDecode(json) as Map<String, Object?>;
      favoritos
        ..clear()
        ..addAll((j['favoritos'] as List? ?? const []).cast<String>());
      historial
        ..clear()
        ..addAll((j['historial'] as List? ?? const []).cast<String>());
      indiceHistorial = ((j['indice'] as int?) ?? -1).clamp(-1, historial.length - 1);
      cache.clear();
      for (final item in (j['cache'] as List? ?? const [])) {
        final r = ResultadoConsulta.fromJson(item as Map<String, Object?>);
        cache[r.url] = r;
      }
    } on Object {
      // Estado corrupto: se empieza vacío.
    }
  }

  Future<void> dispose() => _sub.cancel();
}
