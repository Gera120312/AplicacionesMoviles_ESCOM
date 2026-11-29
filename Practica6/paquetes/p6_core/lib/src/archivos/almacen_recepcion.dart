import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// Destino de una recepción en curso.
abstract class ArchivoTemporal {
  Future<void> escribir(Uint8List datos);
  Future<int> longitud();
  Future<String> sha256();

  /// Mueve el temporal al destino final y devuelve la ruta creada.
  Future<String> confirmar(String nombreSeguro);
  Future<void> descartar();
}

abstract class AlmacenRecepcion {
  Future<ArchivoTemporal> crearTemporal(String id);

  /// Elimina temporales huérfanos (por ejemplo, tras un cierre inesperado).
  Future<int> limpiarTemporales();
}

/// Implementación en disco:
///
/// * temporales en `<base>/.recepcion_tmp/<id>.part` (privado de la app);
/// * finales en `<base>/Recibidos/<nombre seguro>` sin sobrescribir.
class AlmacenDisco implements AlmacenRecepcion {
  AlmacenDisco(this.base);

  final Directory base;

  Directory get _temporales => Directory('${base.path}/.recepcion_tmp');
  Directory get recibidos => Directory('${base.path}/Recibidos');

  @override
  Future<ArchivoTemporal> crearTemporal(String id) async {
    if (!RegExp(r'^[0-9a-f]{8,32}$').hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Identificador inválido');
    }
    await _temporales.create(recursive: true);
    final archivo = File('${_temporales.path}/$id.part');
    if (await archivo.exists()) await archivo.delete();
    await archivo.create();
    return _ArchivoTemporalDisco(archivo, recibidos);
  }

  @override
  Future<int> limpiarTemporales() async {
    if (!await _temporales.exists()) return 0;
    var cuenta = 0;
    await for (final entidad in _temporales.list()) {
      if (entidad is File && entidad.path.endsWith('.part')) {
        await entidad.delete();
        cuenta++;
      }
    }
    return cuenta;
  }
}

class _ArchivoTemporalDisco implements ArchivoTemporal {
  _ArchivoTemporalDisco(this.archivo, this.destino);

  final File archivo;
  final Directory destino;
  RandomAccessFile? _abierto;

  Future<RandomAccessFile> _abrir() async =>
      _abierto ??= await archivo.open(mode: FileMode.append);

  @override
  Future<void> escribir(Uint8List datos) async {
    final raf = await _abrir();
    await raf.writeFrom(datos);
  }

  Future<void> _cerrar() async {
    final raf = _abierto;
    _abierto = null;
    await raf?.flush();
    await raf?.close();
  }

  @override
  Future<int> longitud() async {
    await _cerrar();
    return archivo.length();
  }

  @override
  Future<String> sha256() async {
    await _cerrar();
    final digest = await sha256Stream(archivo.openRead());
    return digest;
  }

  @override
  Future<String> confirmar(String nombreSeguro) async {
    await _cerrar();
    await destino.create(recursive: true);
    final punto = nombreSeguro.lastIndexOf('.');
    final raiz = nombreSeguro.substring(0, punto);
    final ext = nombreSeguro.substring(punto);
    var candidato = File('${destino.path}/$nombreSeguro');
    var n = 1;
    while (await candidato.exists()) {
      candidato = File('${destino.path}/$raiz ($n)$ext');
      n++;
    }
    final final_ = await archivo.rename(candidato.path);
    return final_.path;
  }

  @override
  Future<void> descartar() async {
    await _cerrar();
    if (await archivo.exists()) await archivo.delete();
  }
}

Future<String> sha256Stream(Stream<List<int>> datos) async {
  final salida = _Acumulador();
  final entrada = sha256.startChunkedConversion(salida);
  await for (final bloque in datos) {
    entrada.add(bloque);
  }
  entrada.close();
  return salida.valor.toString();
}

class _Acumulador implements Sink<Digest> {
  late Digest valor;

  @override
  void add(Digest data) => valor = data;

  @override
  void close() {}
}

/// Almacén en memoria para pruebas.
class AlmacenMemoria implements AlmacenRecepcion {
  final Map<String, Uint8List> finales = <String, Uint8List>{};
  final Map<String, BytesBuilder> temporales = <String, BytesBuilder>{};

  @override
  Future<ArchivoTemporal> crearTemporal(String id) async {
    final builder = BytesBuilder();
    temporales[id] = builder;
    return _TemporalMemoria(this, id, builder);
  }

  @override
  Future<int> limpiarTemporales() async {
    final n = temporales.length;
    temporales.clear();
    return n;
  }
}

class _TemporalMemoria implements ArchivoTemporal {
  _TemporalMemoria(this.almacen, this.id, this.builder);

  final AlmacenMemoria almacen;
  final String id;
  final BytesBuilder builder;

  @override
  Future<void> escribir(Uint8List datos) async => builder.add(datos);

  @override
  Future<int> longitud() async => builder.length;

  @override
  Future<String> sha256() async => sha256Hex(builder.toBytes());

  @override
  Future<String> confirmar(String nombreSeguro) async {
    almacen.finales[nombreSeguro] = builder.toBytes();
    almacen.temporales.remove(id);
    return 'memoria://$nombreSeguro';
  }

  @override
  Future<void> descartar() async => almacen.temporales.remove(id);
}
