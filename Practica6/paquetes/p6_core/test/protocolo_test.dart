import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:p6_core/p6_core.dart';
import 'package:test/test.dart';

void main() {
  group('Mensaje', () {
    test('codifica y decodifica el sobre completo', () {
      const original = Mensaje(
        canal: Canal.juego,
        tipo: 'MOVE',
        sesion: 'abc123',
        secuencia: 7,
        cuerpo: {'ruta': [1, 2, 3]},
      );
      final copia = Mensaje.decodificar(original.codificar());
      expect(copia.version, versionProtocolo);
      expect(copia.canal, Canal.juego);
      expect(copia.tipo, 'MOVE');
      expect(copia.sesion, 'abc123');
      expect(copia.secuencia, 7);
      expect(copia.cuerpo['ruta'], [1, 2, 3]);
    });

    test('rechaza otra versión de protocolo', () {
      final bytes = utf8.encode(jsonEncode({'v': 99, 'c': 'juego', 't': 'X', 's': 'a', 'n': 0, 'b': {}}));
      expect(
        () => Mensaje.decodificar(bytes),
        throwsA(isA<ProtocoloException>().having((e) => e.codigo, 'codigo', 'VERSION')),
      );
    });

    test('rechaza JSON inválido, canal desconocido y secuencia negativa', () {
      expect(() => Mensaje.decodificar(utf8.encode('{no json')), throwsA(isA<ProtocoloException>()));
      expect(
        () => Mensaje.decodificar(utf8.encode(jsonEncode({'v': 1, 'c': 'otro', 't': 'X', 's': 'a', 'n': 0}))),
        throwsA(isA<ProtocoloException>()),
      );
      expect(
        () => Mensaje.decodificar(utf8.encode(jsonEncode({'v': 1, 'c': 'juego', 't': 'X', 's': 'a', 'n': -1}))),
        throwsA(isA<ProtocoloException>()),
      );
    });
  });

  group('Fragmentación', () {
    test('respeta el tamaño negociado y reensambla en orden', () {
      final datos = Uint8List.fromList(List<int>.generate(1000, (i) => i % 256));
      final tramas = Fragmentador().fragmentar(datos, 20);
      expect(tramas.every((t) => t.length <= 20), isTrue);
      expect(tramas.length, (1000 / 13).ceil());
      final r = Reensamblador();
      Uint8List? resultado;
      for (final t in tramas) {
        resultado = r.agregar(t) ?? resultado;
      }
      expect(resultado, datos);
    });

    test('reensambla tramas desordenadas y descarta duplicadas', () {
      final datos = Uint8List.fromList(utf8.encode('Hola ESCOM ' * 20));
      final tramas = Fragmentador().fragmentar(datos, 30).reversed.toList();
      final r = Reensamblador();
      Uint8List? resultado;
      for (final t in tramas) {
        r.agregar(t); // duplicada
      }
      expect(r.pendientes, 0);
      // Segunda pasada: todas son nuevas para un mensaje nuevo con mismo id? no:
      // el mensaje ya se completó en la primera pasada.
      final r2 = Reensamblador();
      for (final t in tramas) {
        resultado = r2.agregar(t) ?? resultado;
        expect(r2.agregar(t), isNull); // duplicado inmediato
      }
      expect(utf8.decode(resultado!), 'Hola ESCOM ' * 20);
      expect(r2.descartadas, tramas.length - 1);
    });

    test('descarta mensajes incompletos caducados', () {
      var ahora = DateTime(2026);
      final r = Reensamblador(caducidad: const Duration(seconds: 5), reloj: () => ahora);
      final tramas = Fragmentador().fragmentar(Uint8List(100), 20);
      r.agregar(tramas.first);
      expect(r.pendientes, 1);
      ahora = ahora.add(const Duration(seconds: 6));
      r.agregar(Uint8List.fromList([0, 1, 2]));
      expect(r.pendientes, 0);
    });

    test('no acepta tramas menores al mínimo ATT', () {
      expect(() => Fragmentador().fragmentar(Uint8List(5), 10), throwsArgumentError);
    });
  });

  group('Enlace en memoria', () {
    test('entrega mensajes grandes con tramas pequeñas y duplicadas', () async {
      final (a, b) = EnlaceMemoria.par(maxTrama: 23);
      a.duplicarTramas = true;
      final recibido = b.mensajes.first;
      await a.enviar(Mensaje(canal: Canal.control, tipo: 'PING', sesion: 's', secuencia: 1, cuerpo: {'x': 'y' * 500}));
      final m = await recibido.timeout(const Duration(seconds: 2));
      expect(m.cuerpo['x'], 'y' * 500);
      expect(b.tramasDescartadas, greaterThan(0));
    });

    test('falla al enviar sin conexión', () async {
      final (a, _) = EnlaceMemoria.par();
      a.desconectar();
      await expectLater(
        a.enviar(const Mensaje(canal: Canal.control, tipo: 'PING', sesion: 's', secuencia: 1)),
        throwsStateError,
      );
    });

    test('reporta errores de protocolo sin cerrar el flujo', () async {
      final (a, b) = EnlaceMemoria.par();
      final error = b.erroresProtocolo.first;
      final datos = Uint8List.fromList(utf8.encode('{"v":2}'));
      for (final t in Fragmentador().fragmentar(datos, a.maxTrama)) {
        await a.enviarTrama(t);
      }
      expect((await error.timeout(const Duration(seconds: 1))).codigo, 'VERSION');
      unawaited(a.cerrar());
    });
  });

  test('Deduplicador acota su memoria', () {
    final d = Deduplicador(capacidad: 3);
    expect(d.primeraVez('a'), isTrue);
    expect(d.primeraVez('a'), isFalse);
    d
      ..primeraVez('b')
      ..primeraVez('c')
      ..primeraVez('d');
    expect(d.tamano, 3);
    expect(d.primeraVez('a'), isTrue);
  });
}
