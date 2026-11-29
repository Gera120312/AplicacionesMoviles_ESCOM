import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:p6_core/p6_core.dart';
import 'package:test/test.dart';

class _Par {
  _Par({bool aceptar = true, int maxTrama = 185, Duration? espera}) {
    final (a, b) = EnlaceMemoria.par(maxTrama: maxTrama);
    enlaceA = a;
    enlaceB = b;
    emisor = SesionTransferencia(
      enlace: a,
      almacen: AlmacenMemoria(),
      historial: HistorialTransferencias(),
      decidir: (_, _) async => true,
      esperaConfirmacion: espera ?? const Duration(seconds: 2),
    );
    receptor = SesionTransferencia(
      enlace: b,
      almacen: almacenB,
      historial: historialB,
      decidir: (meta, _) async {
        ofertas.add(meta);
        return aceptar;
      },
      esperaConfirmacion: espera ?? const Duration(seconds: 2),
    );
  }

  late final EnlaceMemoria enlaceA;
  late final EnlaceMemoria enlaceB;
  late final SesionTransferencia emisor;
  late final SesionTransferencia receptor;
  final AlmacenMemoria almacenB = AlmacenMemoria();
  final HistorialTransferencias historialB = HistorialTransferencias();
  final List<MetadatosArchivo> ofertas = <MetadatosArchivo>[];

  Future<RegistroTransferencia> esperarFin(String id) async {
    for (var i = 0; i < 400; i++) {
      final r = emisor.historial.buscar(id, DireccionTransferencia.enviado);
      if (r != null && r.estado.terminal) return r;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    throw TimeoutException('sin fin');
  }
}

Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  group('Transferencia de archivos', () {
    for (final caso in <String, Uint8List>{
      'nota.txt': _bytes('Hola desde ESCOM'),
      'datos.json': _bytes('{"materia":"Moviles","grupo":"7CV4"}'),
      'config.xml': _bytes('<practica numero="6"><tema>BLE</tema></practica>'),
      'foto.jpg': Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(300, 7), 0xFF, 0xD9]),
    }.entries) {
      test('envía y verifica ${caso.key}', () async {
        final par = _Par();
        final archivo = ArchivoSaliente(nombre: caso.key, datos: caso.value);
        expect(par.emisor.encolar(archivo), isTrue);
        final registro = await par.esperarFin(archivo.id);
        expect(registro.estado, EstadoTransferencia.completado);
        final recibido = par.historialB.buscar(archivo.id, DireccionTransferencia.recibido)!;
        expect(recibido.estado, EstadoTransferencia.completado);
        expect(par.almacenB.finales[caso.key], caso.value);
        expect(par.ofertas.single.sha256, sha256Hex(caso.value));
      });
    }

    test('archivo grande de varios bloques con MTU mínima', () async {
      final par = _Par(maxTrama: 20);
      final datos = Uint8List.fromList(List<int>.generate(20000, (i) => (i * 31) % 256));
      final archivo = ArchivoSaliente(nombre: 'grande.txt', datos: datos);
      par.emisor.encolar(archivo);
      final registro = await par.esperarFin(archivo.id);
      expect(registro.estado, EstadoTransferencia.completado);
      expect(par.ofertas.single.bloques, 5);
      expect(par.almacenB.finales['grande.txt'], datos);
    });

    test('integridad fallida: el receptor descarta y nada queda completo', () async {
      final par = _Par();
      final archivo = ArchivoSaliente(nombre: 'alterado.txt', datos: _bytes('contenido original'), corromperParaPrueba: true);
      par.emisor.encolar(archivo);
      final registro = await par.esperarFin(archivo.id);
      expect(registro.estado, EstadoTransferencia.fallido);
      final recibido = par.historialB.buscar(archivo.id, DireccionTransferencia.recibido)!;
      expect(recibido.estado, EstadoTransferencia.fallido);
      expect(recibido.detalle, contains('SHA-256'));
      expect(par.almacenB.finales, isEmpty);
      expect(par.almacenB.temporales, isEmpty);
    });

    test('rechazo explícito del receptor', () async {
      final par = _Par(aceptar: false);
      final archivo = ArchivoSaliente(nombre: 'nota.txt', datos: _bytes('x'));
      par.emisor.encolar(archivo);
      final registro = await par.esperarFin(archivo.id);
      expect(registro.estado, EstadoTransferencia.fallido);
      expect(registro.detalle, contains('rechaz'));
      expect(par.historialB.buscar(archivo.id, DireccionTransferencia.recibido)!.estado, EstadoTransferencia.cancelado);
    });

    test('cancelación durante el envío', () async {
      final par = _Par(maxTrama: 20);
      final archivo = ArchivoSaliente(nombre: 'largo.txt', datos: Uint8List(60000));
      par.emisor.encolar(archivo);
      while ((par.emisor.registroSaliente?.bytesTransferidos ?? 0) == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await par.emisor.cancelar(archivo.id);
      final registro = await par.esperarFin(archivo.id);
      expect(registro.estado, EstadoTransferencia.cancelado);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final recibido = par.historialB.buscar(archivo.id, DireccionTransferencia.recibido)!;
      expect(recibido.estado, EstadoTransferencia.cancelado);
      expect(par.almacenB.finales, isEmpty);
    });

    test('desconexión a mitad: ambos lados fallan y no hay archivo final', () async {
      final par = _Par(maxTrama: 20);
      final archivo = ArchivoSaliente(nombre: 'corte.txt', datos: Uint8List(60000));
      par.emisor.encolar(archivo);
      while ((par.emisor.registroSaliente?.bytesTransferidos ?? 0) == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      par.enlaceA.desconectar();
      final registro = await par.esperarFin(archivo.id);
      expect(registro.estado, EstadoTransferencia.fallido);
      final recibido = par.historialB.buscar(archivo.id, DireccionTransferencia.recibido)!;
      expect(recibido.estado, EstadoTransferencia.fallido);
      expect(par.almacenB.finales, isEmpty);
      expect(par.almacenB.temporales, isEmpty);
    });

    test('escritura pendiente al caer el enlace: el emisor no queda "en curso"', () async {
      final par = _Par(maxTrama: 20);
      par.enlaceA.tiempoMaximoTrama = const Duration(milliseconds: 300);
      final archivo = ArchivoSaliente(nombre: 'colgado.txt', datos: Uint8List(60000));
      par.emisor.encolar(archivo);
      while ((par.emisor.registroSaliente?.bytesTransferidos ?? 0) == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      par.enlaceA.colgarEscrituras = true;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      par.enlaceA.desconectar();
      final registro = await par.esperarFin(archivo.id);
      expect(registro.estado, EstadoTransferencia.fallido);
      expect(registro.detalle, 'Conexión perdida');
    });

    test('error desconocido del transporte deja la transferencia fallida', () async {
      final par = _Par(maxTrama: 20);
      final archivo = ArchivoSaliente(nombre: 'error.txt', datos: Uint8List(60000));
      par.emisor.encolar(archivo);
      while ((par.emisor.registroSaliente?.bytesTransferidos ?? 0) == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      par.enlaceA.errorEnEscritura = const FormatException('PlatformException simulada');
      final registro = await par.esperarFin(archivo.id);
      expect(registro.estado, EstadoTransferencia.fallido);
    });

    test('valida formato y límite antes de encolar; la cola es acotada', () {
      final par = _Par();
      par.enlaceA.desconectar(); // evita que la cola se procese
      expect(() => par.emisor.encolar(ArchivoSaliente(nombre: 'virus.exe', datos: _bytes('x'))), throwsA(isA<ValidacionException>()));
      expect(
        () => par.emisor.encolar(ArchivoSaliente(nombre: 'g.txt', datos: Uint8List(limiteTransferenciaBytes + 1))),
        throwsA(isA<ValidacionException>()),
      );
      for (var i = 0; i < 5; i++) {
        expect(par.emisor.encolar(ArchivoSaliente(nombre: 'n$i.txt', datos: _bytes('x'))), isTrue);
      }
      expect(par.emisor.encolar(ArchivoSaliente(nombre: 'n6.txt', datos: _bytes('x'))), isFalse);
    });
  });

  group('Validación de metadatos', () {
    test('nombre seguro elimina rutas y caracteres peligrosos', () {
      expect(ValidadorArchivo.nombreSeguro('../../etc/passwd.txt', 'txt'), 'passwd.txt');
      expect(ValidadorArchivo.nombreSeguro(r'C:\Windows\x.json', 'json'), 'x.json');
      expect(ValidadorArchivo.nombreSeguro('...oculto.txt', 'txt'), 'oculto.txt');
      expect(ValidadorArchivo.nombreSeguro('a<b>|c.xml', 'xml'), 'a_b__c.xml');
      expect(ValidadorArchivo.nombreSeguro('/', 'txt'), 'recibido.txt');
    });

    test('rechaza tipo inconsistente, tamaño y bloques incoherentes', () {
      MetadatosArchivo m({String nombre = 'a.txt', String tipo = 'txt', int longitud = 10, int bloques = 1}) =>
          MetadatosArchivo(id: 'aa', nombre: nombre, tipo: tipo, longitud: longitud, sha256: 'a' * 64, tamanoBloque: 4096, bloques: bloques);
      expect(() => ValidadorArchivo.validarMetadatos(m()), returnsNormally);
      expect(() => ValidadorArchivo.validarMetadatos(m(nombre: 'a.jpg')), throwsA(isA<ValidacionException>()));
      expect(() => ValidadorArchivo.validarMetadatos(m(tipo: 'exe', nombre: 'a.exe')), throwsA(isA<ValidacionException>()));
      expect(() => ValidadorArchivo.validarMetadatos(m(longitud: limiteTransferenciaBytes + 1, bloques: 257)), throwsA(isA<ValidacionException>()));
      expect(() => ValidadorArchivo.validarMetadatos(m(bloques: 3)), throwsA(isA<ValidacionException>()));
    });
  });

  group('Historial', () {
    test('al reiniciar, una transferencia en curso queda fallida, nunca completada', () {
      final h = HistorialTransferencias();
      final ahora = DateTime(2026, 11, 28);
      h
        ..agregar(RegistroTransferencia(id: '1', direccion: DireccionTransferencia.recibido, nombre: 'a.txt', tipo: 'txt', longitud: 100, sha256: 'x', estado: EstadoTransferencia.enCurso, creado: ahora, bytesTransferidos: 50))
        ..agregar(RegistroTransferencia(id: '2', direccion: DireccionTransferencia.enviado, nombre: 'b.txt', tipo: 'txt', longitud: 10, sha256: 'y', estado: EstadoTransferencia.completado, creado: ahora, bytesTransferidos: 10))
        ..agregar(RegistroTransferencia(id: '3', direccion: DireccionTransferencia.enviado, nombre: 'c.txt', tipo: 'txt', longitud: 10, sha256: 'z', estado: EstadoTransferencia.pendiente, creado: ahora))
        ..agregar(RegistroTransferencia(id: '4', direccion: DireccionTransferencia.recibido, nombre: 'd.txt', tipo: 'txt', longitud: 10, sha256: 'w', estado: EstadoTransferencia.completado, creado: ahora, bytesTransferidos: 4));
      final restaurado = HistorialTransferencias()..restaurar(h.serializar());
      EstadoTransferencia estado(String id, DireccionTransferencia d) => restaurado.buscar(id, d)!.estado;
      expect(estado('1', DireccionTransferencia.recibido), EstadoTransferencia.fallido);
      expect(estado('2', DireccionTransferencia.enviado), EstadoTransferencia.completado);
      expect(estado('3', DireccionTransferencia.enviado), EstadoTransferencia.fallido);
      expect(estado('4', DireccionTransferencia.recibido), EstadoTransferencia.fallido);
    });

    test('JSON corrupto no rompe la restauración', () {
      final h = HistorialTransferencias()..restaurar('{corrupto');
      expect(h.registros, isEmpty);
    });
  });

  group('Almacén en disco', () {
    test('escribe en temporal privado y confirma sin sobrescribir', () async {
      final base = await Directory.systemTemp.createTemp('p6_');
      addTearDown(() => base.delete(recursive: true));
      final almacen = AlmacenDisco(base);
      for (var i = 0; i < 2; i++) {
        final t = await almacen.crearTemporal('abcd1234');
        await t.escribir(_bytes('hola'));
        expect(await t.longitud(), 4);
        expect(await t.sha256(), sha256Hex(_bytes('hola')));
        await t.confirmar('nota.txt');
      }
      final nombres = almacen.recibidos.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(nombres, {'nota.txt', 'nota (1).txt'});
      final huerfano = await almacen.crearTemporal('ffff0000');
      await huerfano.escribir(_bytes('x'));
      await huerfano.longitud();
      expect(await almacen.limpiarTemporales(), 1);
    });

    test('rechaza identificadores con rutas', () async {
      final almacen = AlmacenDisco(Directory.systemTemp);
      expect(() => almacen.crearTemporal('../x'), throwsArgumentError);
    });
  });
}
