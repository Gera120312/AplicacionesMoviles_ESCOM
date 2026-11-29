import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../enlace/enlace.dart';
import '../enlace/ids.dart';
import '../protocolo/deduplicador.dart';
import '../protocolo/mensaje.dart';
import 'almacen_recepcion.dart';
import 'modelo_transferencia.dart';

/// Tipos de mensaje del canal `archivo`.
abstract final class TipoArchivo {
  static const oferta = 'OFFER';
  static const aceptar = 'ACCEPT';
  static const rechazar = 'REJECT';
  static const bloque = 'BLOCK';
  static const confirmarBloque = 'ACK';
  static const fin = 'DONE';
  static const completo = 'COMPLETE';
  static const fallido = 'FAILED';
  static const cancelar = 'CANCEL';
}

class TransferenciaFallida implements Exception {
  const TransferenciaFallida(this.codigo, this.mensaje);

  final String codigo;
  final String mensaje;

  @override
  String toString() => mensaje;
}

class ArchivoSaliente {
  ArchivoSaliente({
    required this.nombre,
    required this.datos,
    this.corromperParaPrueba = false,
  }) : id = nuevoId();

  final String id;
  final String nombre;
  final Uint8List datos;

  /// Sólo para la matriz de pruebas: altera un byte del bloque 0 después de
  /// calcular la suma, para demostrar que el receptor detecta la alteración.
  final bool corromperParaPrueba;
}

/// Decisión del usuario receptor ante una oferta.
typedef DecisionOferta =
    Future<bool> Function(MetadatosArchivo metadatos, String? dispositivo);

/// Transferencia por bloques con confirmación (stop-and-wait) sobre un
/// [Enlace]. Ambos extremos pueden enviar y recibir.
///
/// Política ante fallos: **no se reanuda**. Si el enlace se pierde, se cancela
/// o la integridad no coincide, el temporal se borra y el registro queda como
/// `cancelado` o `fallido`. Para reintentar se envía de nuevo desde el inicio.
class SesionTransferencia {
  SesionTransferencia({
    required this.enlace,
    required this.almacen,
    required this.historial,
    required this.decidir,
    this.alCambiar,
    this.esperaAceptacion = const Duration(seconds: 60),
    this.esperaConfirmacion = const Duration(seconds: 8),
    this.reintentos = 3,
    this.tamanoBloque = tamanoBloqueTransferencia,
  }) {
    _subs.add(enlace.mensajes.where((m) => m.canal == Canal.archivo).listen(_alMensaje));
    _subs.add(enlace.estados.listen(_alEstado));
  }

  final Enlace enlace;
  final AlmacenRecepcion almacen;
  final HistorialTransferencias historial;
  final DecisionOferta decidir;
  final void Function()? alCambiar;
  final Duration esperaAceptacion;
  final Duration esperaConfirmacion;
  final int reintentos;
  final int tamanoBloque;

  final ColaEnvios<ArchivoSaliente> cola = ColaEnvios<ArchivoSaliente>();
  final List<StreamSubscription<Object?>> _subs = <StreamSubscription<Object?>>[];
  final Deduplicador _dedup = Deduplicador();
  final Map<String, Completer<Mensaje>> _esperas = <String, Completer<Mensaje>>{};
  int _secuencia = 0;
  bool _procesandoCola = false;

  ArchivoSaliente? salienteActual;
  RegistroTransferencia? get registroSaliente => salienteActual == null
      ? null
      : historial.buscar(salienteActual!.id, DireccionTransferencia.enviado);

  _Recepcion? _entrante;
  RegistroTransferencia? get registroEntrante => _entrante?.registro;

  // ---------------------------------------------------------------- Envío

  /// Agrega un archivo a la cola acotada. Lanza [ValidacionException] si el
  /// formato o el tamaño no son válidos y devuelve `false` si la cola está
  /// llena.
  bool encolar(ArchivoSaliente archivo) {
    final tipo = FormatosTransferencia.tipoDesdeNombre(archivo.nombre);
    if (tipo == null) {
      throw const ValidacionException('TIPO', 'Sólo TXT, JSON, XML o JPG');
    }
    if (archivo.datos.isEmpty) {
      throw const ValidacionException('TAMANO', 'Archivo vacío');
    }
    if (archivo.datos.length > limiteTransferenciaBytes) {
      throw const ValidacionException('TAMANO', 'Supera el límite de 1 MiB');
    }
    if (!cola.agregar(archivo)) return false;
    historial.agregar(
      RegistroTransferencia(
        id: archivo.id,
        direccion: DireccionTransferencia.enviado,
        nombre: archivo.nombre,
        tipo: tipo,
        longitud: archivo.datos.length,
        sha256: sha256Hex(archivo.datos),
        estado: EstadoTransferencia.pendiente,
        creado: DateTime.now(),
        dispositivo: enlace.nombreRemoto,
      ),
    );
    _notificar();
    unawaited(_procesarCola());
    return true;
  }

  /// Quita de la cola un envío pendiente.
  void quitarDeCola(ArchivoSaliente archivo) {
    if (cola.quitar(archivo)) {
      _actualizar(
        historial.buscar(archivo.id, DireccionTransferencia.enviado),
        EstadoTransferencia.cancelado,
        'Quitado de la cola',
      );
    }
  }

  Future<void> _procesarCola() async {
    if (_procesandoCola) return;
    _procesandoCola = true;
    try {
      while (!cola.vacia && enlace.estado.conectado) {
        final archivo = cola.tomar()!;
        await _enviar(archivo);
      }
    } finally {
      _procesandoCola = false;
    }
  }

  Future<void> _enviar(ArchivoSaliente archivo) async {
    salienteActual = archivo;
    final registro = historial.buscar(archivo.id, DireccionTransferencia.enviado)!;
    final datos = archivo.datos;
    final bloques = (datos.length + tamanoBloque - 1) ~/ tamanoBloque;
    final meta = MetadatosArchivo(
      id: archivo.id,
      nombre: archivo.nombre,
      tipo: registro.tipo,
      longitud: datos.length,
      sha256: registro.sha256,
      tamanoBloque: tamanoBloque,
      bloques: bloques,
    );
    try {
      _actualizar(registro, EstadoTransferencia.pendiente, 'Esperando aceptación');
      final respuesta = await _solicitar(
        TipoArchivo.oferta,
        archivo.id,
        meta.toJson(),
        'ACEPTA:${archivo.id}',
        esperaAceptacion,
        reintentos: 1,
      );
      if (respuesta.tipo == TipoArchivo.rechazar) {
        throw TransferenciaFallida(
          'RECHAZADO',
          'El receptor rechazó: ${respuesta.cuerpo['motivo'] ?? 'sin motivo'}',
        );
      }
      _actualizar(registro, EstadoTransferencia.enCurso, null);
      for (var i = 0; i < bloques; i++) {
        final inicio = i * tamanoBloque;
        final fin = inicio + tamanoBloque > datos.length
            ? datos.length
            : inicio + tamanoBloque;
        var bloque = Uint8List.sublistView(datos, inicio, fin);
        if (archivo.corromperParaPrueba && i == 0) {
          bloque = Uint8List.fromList(bloque)..[0] ^= 0xFF;
        }
        await _solicitar(
          TipoArchivo.bloque,
          archivo.id,
          <String, Object?>{'i': i, 'd': base64Encode(bloque)},
          'ACK:${archivo.id}:$i',
          esperaConfirmacion,
          reintentos: reintentos,
        );
        registro.bytesTransferidos = fin;
        _actualizar(registro, EstadoTransferencia.enCurso, null);
      }
      final resultado = await _solicitar(
        TipoArchivo.fin,
        archivo.id,
        const <String, Object?>{},
        'FIN:${archivo.id}',
        esperaConfirmacion * 2,
        reintentos: reintentos,
      );
      if (resultado.tipo == TipoArchivo.completo) {
        _actualizar(registro, EstadoTransferencia.completado, 'SHA-256 verificada por el receptor');
      } else {
        throw TransferenciaFallida(
          '${resultado.cuerpo['codigo'] ?? 'FALLO'}',
          'El receptor descartó el archivo: ${resultado.cuerpo['motivo'] ?? ''}',
        );
      }
    } on _Cancelada catch (c) {
      _actualizar(registro, EstadoTransferencia.cancelado, c.motivo);
    } on TransferenciaFallida catch (error) {
      if (registro.estado != EstadoTransferencia.completado) {
        registro.bytesTransferidos = registro.bytesTransferidos.clamp(0, registro.longitud - 1);
      }
      _actualizar(registro, EstadoTransferencia.fallido, error.mensaje);
    } on StateError {
      _actualizar(registro, EstadoTransferencia.fallido, 'Conexión perdida');
    } on Object {
      // Errores del transporte (p. ej. PlatformException del plugin BLE al
      // caer el enlace): nunca se deja el registro "en curso".
      _actualizar(
        registro,
        EstadoTransferencia.fallido,
        enlace.estado.conectado ? 'Error del enlace' : 'Conexión perdida',
      );
    } finally {
      salienteActual = null;
      _notificar();
    }
  }

  /// Envía un mensaje y espera la respuesta asociada a [clave], reintentando
  /// ante timeout.
  Future<Mensaje> _solicitar(
    String tipo,
    String id,
    Map<String, Object?> cuerpo,
    String clave,
    Duration espera, {
    required int reintentos,
  }) async {
    for (var intento = 0; intento < reintentos; intento++) {
      if (!enlace.estado.conectado) {
        throw const TransferenciaFallida('ENLACE', 'Conexión perdida');
      }
      final completer = Completer<Mensaje>();
      _esperas[clave] = completer;
      // Una cancelación o desconexión puede completar el futuro con error
      // mientras el envío sigue en la cola; se marca como atendido para que
      // no se reporte como error no capturado. El `await` posterior lo recibe.
      completer.future.ignore();
      try {
        // Si el enlace se pierde mientras la escritura sigue pendiente, el
        // completer recibe el error y la espera termina sin depender de ella.
        await Future.any<void>(<Future<void>>[
          _enviarMensaje(tipo, id, cuerpo),
          completer.future.then((_) {}),
        ]);
      } on Object {
        _esperas.remove(clave);
        rethrow;
      }
      try {
        return await completer.future.timeout(espera);
      } on TimeoutException {
        _esperas.remove(clave);
      }
    }
    throw const TransferenciaFallida('TIMEOUT', 'Sin confirmación del receptor');
  }

  /// Cancela la transferencia indicada (saliente o entrante).
  Future<void> cancelar(String id) async {
    if (enlace.estado.conectado) {
      try {
        await _enviarMensaje(TipoArchivo.cancelar, id, const <String, Object?>{'motivo': 'usuario'});
      } on Object {
        // Si no se pudo avisar, el otro extremo detectará la desconexión.
      }
    }
    _abortar(id, 'Cancelada por el usuario');
  }

  void _abortar(String id, String motivo) {
    final error = _Cancelada(motivo);
    for (final entrada in _esperas.entries.toList()) {
      if (entrada.key.contains(id)) {
        _esperas.remove(entrada.key);
        if (!entrada.value.isCompleted) entrada.value.completeError(error);
      }
    }
    final entrante = _entrante;
    if (entrante != null && entrante.meta.id == id) {
      _entrante = null;
      unawaited(entrante.temporal?.descartar());
      _actualizar(entrante.registro, EstadoTransferencia.cancelado, motivo);
    }
  }

  // ------------------------------------------------------------ Recepción

  Future<void> _alMensaje(Mensaje m) async {
    switch (m.tipo) {
      case TipoArchivo.aceptar:
      case TipoArchivo.rechazar:
        _completar('ACEPTA:${m.sesion}', m);
      case TipoArchivo.confirmarBloque:
        _completar('ACK:${m.sesion}:${m.cuerpo['i']}', m);
      case TipoArchivo.completo:
      case TipoArchivo.fallido:
        _completar('FIN:${m.sesion}', m);
      case TipoArchivo.cancelar:
        _abortar(m.sesion, 'Cancelada por el otro dispositivo');
      case TipoArchivo.oferta:
        await _alOferta(m);
      case TipoArchivo.bloque:
        await _alBloque(m);
      case TipoArchivo.fin:
        await _alFin(m);
    }
  }

  void _completar(String clave, Mensaje m) {
    final completer = _esperas.remove(clave);
    if (completer != null && !completer.isCompleted) completer.complete(m);
  }

  Future<void> _alOferta(Mensaje m) async {
    // Oferta duplicada (retransmisión): no se pregunta dos veces.
    if (!_dedup.primeraVez('OFFER:${m.sesion}')) {
      final previa = historial.buscar(m.sesion, DireccionTransferencia.recibido);
      if (previa != null && previa.estado == EstadoTransferencia.enCurso) {
        await _enviarMensaje(TipoArchivo.aceptar, m.sesion, const <String, Object?>{});
      }
      return;
    }
    final MetadatosArchivo meta;
    try {
      meta = MetadatosArchivo.fromJson(m.cuerpo);
      if (meta.id != m.sesion) {
        throw const ValidacionException('FORMATO', 'Identificador incoherente');
      }
      ValidadorArchivo.validarMetadatos(meta);
    } on ValidacionException catch (error) {
      await _enviarMensaje(TipoArchivo.rechazar, m.sesion, <String, Object?>{
        'codigo': error.codigo,
        'motivo': error.mensaje,
      });
      return;
    }
    if (_entrante != null) {
      await _enviarMensaje(TipoArchivo.rechazar, m.sesion, const <String, Object?>{
        'codigo': 'OCUPADO',
        'motivo': 'Ya hay una recepción en curso',
      });
      return;
    }
    final registro = RegistroTransferencia(
      id: meta.id,
      direccion: DireccionTransferencia.recibido,
      nombre: ValidadorArchivo.nombreSeguro(meta.nombre, meta.tipo),
      tipo: meta.tipo,
      longitud: meta.longitud,
      sha256: meta.sha256,
      estado: EstadoTransferencia.pendiente,
      creado: DateTime.now(),
      dispositivo: enlace.nombreRemoto,
      detalle: 'Esperando decisión',
    );
    historial.agregar(registro);
    final recepcion = _Recepcion(meta, registro);
    _entrante = recepcion;
    _notificar();
    bool aceptada;
    try {
      aceptada = await decidir(meta, enlace.nombreRemoto);
    } on Object {
      aceptada = false;
    }
    if (_entrante != recepcion) return; // cancelada mientras se decidía
    if (!aceptada) {
      _entrante = null;
      _actualizar(registro, EstadoTransferencia.cancelado, 'Rechazada por el usuario');
      await _enviarSeguro(TipoArchivo.rechazar, m.sesion, const <String, Object?>{
        'codigo': 'RECHAZADO',
        'motivo': 'El usuario rechazó el archivo',
      });
      return;
    }
    if (!enlace.estado.conectado) {
      _entrante = null;
      _actualizar(registro, EstadoTransferencia.fallido, 'Conexión perdida');
      return;
    }
    recepcion.temporal = await almacen.crearTemporal(meta.id);
    _actualizar(registro, EstadoTransferencia.enCurso, null);
    await _enviarSeguro(TipoArchivo.aceptar, m.sesion, const <String, Object?>{});
  }

  Future<void> _alBloque(Mensaje m) async {
    final recepcion = _entrante;
    final indice = m.cuerpo['i'];
    final datos = m.cuerpo['d'];
    if (recepcion == null || recepcion.meta.id != m.sesion || indice is! int || datos is! String) {
      return;
    }
    if (indice < recepcion.esperado) {
      // Bloque duplicado: se confirma de nuevo sin escribirlo.
      await _enviarSeguro(TipoArchivo.confirmarBloque, m.sesion, <String, Object?>{'i': indice});
      return;
    }
    if (indice > recepcion.esperado) return;
    final Uint8List bytes;
    try {
      bytes = base64Decode(datos);
    } on FormatException {
      return;
    }
    final ultimo = indice == recepcion.meta.bloques - 1;
    final esperadoLen = ultimo
        ? recepcion.meta.longitud - indice * recepcion.meta.tamanoBloque
        : recepcion.meta.tamanoBloque;
    if (bytes.length != esperadoLen) {
      await _fallarRecepcion(recepcion, 'TAMANO', 'Bloque $indice con longitud inesperada');
      return;
    }
    await recepcion.temporal!.escribir(bytes);
    recepcion.esperado++;
    recepcion.registro.bytesTransferidos += bytes.length;
    _actualizar(recepcion.registro, EstadoTransferencia.enCurso, null);
    await _enviarSeguro(TipoArchivo.confirmarBloque, m.sesion, <String, Object?>{'i': indice});
  }

  Future<void> _alFin(Mensaje m) async {
    final recepcion = _entrante;
    if (recepcion == null || recepcion.meta.id != m.sesion) {
      // DONE repetido después de terminar: se reenvía el resultado final.
      final previo = historial.buscar(m.sesion, DireccionTransferencia.recibido);
      if (previo?.estado == EstadoTransferencia.completado) {
        await _enviarSeguro(TipoArchivo.completo, m.sesion, const <String, Object?>{});
      } else if (previo != null && previo.estado.terminal) {
        await _enviarSeguro(TipoArchivo.fallido, m.sesion, <String, Object?>{
          'codigo': 'FALLO',
          'motivo': previo.detalle,
        });
      }
      return;
    }
    final temporal = recepcion.temporal!;
    final longitud = await temporal.longitud();
    if (longitud != recepcion.meta.longitud || recepcion.esperado != recepcion.meta.bloques) {
      await _fallarRecepcion(recepcion, 'INCOMPLETO', 'Transferencia incompleta');
      return;
    }
    final suma = await temporal.sha256();
    if (suma != recepcion.meta.sha256) {
      await _fallarRecepcion(recepcion, 'INTEGRIDAD', 'La suma SHA-256 no coincide');
      return;
    }
    final ruta = await temporal.confirmar(recepcion.registro.nombre);
    _entrante = null;
    recepcion.registro.rutaLocal = ruta;
    _actualizar(recepcion.registro, EstadoTransferencia.completado, 'SHA-256 verificada');
    await _enviarSeguro(TipoArchivo.completo, m.sesion, const <String, Object?>{});
  }

  Future<void> _fallarRecepcion(_Recepcion recepcion, String codigo, String motivo) async {
    _entrante = null;
    await recepcion.temporal?.descartar();
    recepcion.registro.bytesTransferidos = 0;
    _actualizar(recepcion.registro, EstadoTransferencia.fallido, motivo);
    await _enviarSeguro(TipoArchivo.fallido, recepcion.meta.id, <String, Object?>{
      'codigo': codigo,
      'motivo': motivo,
    });
  }

  // --------------------------------------------------------------- Comunes

  void _alEstado(EstadoEnlace estado) {
    if (estado.conectado) {
      unawaited(_procesarCola());
      return;
    }
    // Pérdida de conexión: nada parcial se registra como completo.
    final entrante = _entrante;
    if (entrante != null) {
      _entrante = null;
      unawaited(entrante.temporal?.descartar());
      entrante.registro.bytesTransferidos = 0;
      _actualizar(entrante.registro, EstadoTransferencia.fallido, 'Conexión perdida');
    }
    for (final completer in _esperas.values) {
      if (!completer.isCompleted) {
        completer.completeError(const TransferenciaFallida('ENLACE', 'Conexión perdida'));
      }
    }
    _esperas.clear();
    while (!cola.vacia) {
      final pendiente = cola.tomar()!;
      _actualizar(
        historial.buscar(pendiente.id, DireccionTransferencia.enviado),
        EstadoTransferencia.fallido,
        'Conexión perdida antes de enviar',
      );
    }
  }

  Future<void> _enviarMensaje(String tipo, String id, Map<String, Object?> cuerpo) =>
      enlace.enviar(
        Mensaje(
          canal: Canal.archivo,
          tipo: tipo,
          sesion: id,
          secuencia: _secuencia++,
          cuerpo: cuerpo,
        ),
      );

  Future<void> _enviarSeguro(String tipo, String id, Map<String, Object?> cuerpo) async {
    try {
      await _enviarMensaje(tipo, id, cuerpo);
    } on Object {
      // La desconexión se gestiona en _alEstado.
    }
  }

  void _actualizar(RegistroTransferencia? registro, EstadoTransferencia estado, String? detalle) {
    if (registro == null) return;
    registro
      ..estado = estado
      ..detalle = detalle ?? registro.detalle
      ..actualizado = DateTime.now();
    if (estado == EstadoTransferencia.enCurso && detalle == null) {
      registro.detalle = null;
    }
    _notificar();
  }

  void _notificar() => alCambiar?.call();

  Future<void> dispose() async {
    for (final sub in _subs) {
      await sub.cancel();
    }
    _alEstado(EstadoEnlace.desconectado);
  }
}

class _Recepcion {
  _Recepcion(this.meta, this.registro);

  final MetadatosArchivo meta;
  final RegistroTransferencia registro;
  ArchivoTemporal? temporal;
  int esperado = 0;
}

class _Cancelada implements Exception {
  const _Cancelada(this.motivo);

  final String motivo;
}
