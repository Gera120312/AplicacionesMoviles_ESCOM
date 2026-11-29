import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:p6_core/p6_core.dart';
import 'package:test/test.dart';

/// HTTP falso: responde según la URL, sin red real.
class HttpFalso implements ClienteHttp {
  final List<Uri> consultadas = <Uri>[];
  bool sinInternet = false;

  @override
  Future<RespuestaHttp> obtener(Uri uri, {required Duration tiempo, required int maxBytes}) async {
    consultadas.add(uri);
    if (sinInternet) throw const RechazoWeb('SIN_INTERNET', 'sin red');
    switch (uri.path) {
      case '/posts/1':
        return RespuestaHttp(estado: 200, bytes: _b('{"id":1}'), contentType: 'application/json; charset=utf-8');
      case '/redir-ok':
        return RespuestaHttp(estado: 302, bytes: Uint8List(0), location: '/posts/1');
      case '/redir-mal':
        return RespuestaHttp(estado: 302, bytes: Uint8List(0), location: 'https://example.com/');
      case '/bucle':
        return RespuestaHttp(estado: 302, bytes: Uint8List(0), location: '/bucle');
      case '/lento':
        await Future<void>.delayed(const Duration(milliseconds: 300));
        throw const RechazoWeb('TIMEOUT', 'Tiempo máximo agotado');
      case '/binario':
        return RespuestaHttp(estado: 200, bytes: Uint8List(10), contentType: 'application/octet-stream');
      case '/imagen':
        return RespuestaHttp(estado: 200, bytes: Uint8List.fromList([0xFF, 0xD8, 1, 2]), contentType: 'image/jpeg');
    }
    return RespuestaHttp(estado: 404, bytes: _b('no'), contentType: 'text/plain');
  }
}

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));

const _politica = PoliticaWeb(dominios: {'api.test.mx'});

void main() {
  group('Política', () {
    const p = PoliticaWeb();
    test('acepta HTTPS en dominios autorizados', () {
      expect(p.validar('https://jsonplaceholder.typicode.com/posts/1').host, 'jsonplaceholder.typicode.com');
    });

    for (final caso in <String, String>{
      'http://jsonplaceholder.typicode.com/posts/1': 'ESQUEMA',
      'ftp://httpbin.org/': 'ESQUEMA',
      'https://example.com/': 'DOMINIO',
      'https://localhost/': 'DESTINO',
      'https://127.0.0.1/': 'DESTINO',
      'https://192.168.1.1/': 'DESTINO',
      'https://[::1]/': 'DESTINO',
      'https://httpbin.org:8443/': 'DESTINO',
      'https://usuario:clave@httpbin.org/': 'URL',
      'https://impresora.local/': 'DESTINO',
    }.entries) {
      test('rechaza ${caso.key}', () {
        expect(() => p.validar(caso.key), throwsA(isA<RechazoWeb>().having((r) => r.codigo, 'codigo', caso.value)));
      });
    }

    test('detecta direcciones privadas', () {
      bool privada(String ip) => PoliticaWeb.esDireccionPrivada(InternetAddress(ip));
      expect(privada('10.0.0.1'), isTrue);
      expect(privada('172.20.1.1'), isTrue);
      expect(privada('192.168.0.10'), isTrue);
      expect(privada('169.254.1.1'), isTrue);
      expect(privada('100.64.0.1'), isTrue);
      expect(privada('127.0.0.1'), isTrue);
      expect(privada('fd00::1'), isTrue);
      expect(privada('8.8.8.8'), isFalse);
      expect(privada('2606:4700::1111'), isFalse);
    });

    test('limitador por minuto', () {
      var ahora = DateTime(2026);
      final l = LimitadorTasa(2, reloj: () => ahora);
      expect(l.permitir(), isTrue);
      expect(l.permitir(), isTrue);
      expect(l.permitir(), isFalse);
      ahora = ahora.add(const Duration(seconds: 61));
      expect(l.permitir(), isTrue);
    });
  });

  group('Consulta a través del enlace', () {
    late EnlaceMemoria a;
    late EnlaceMemoria b;
    late HttpFalso http;
    late IntermediarioWeb servidor;
    late ClienteWebRemoto cliente;

    setUp(() {
      (a, b) = EnlaceMemoria.par(maxTrama: 60);
      http = HttpFalso();
      servidor = IntermediarioWeb(enlace: a, http: http, politica: _politica);
      cliente = ClienteWebRemoto(enlace: b, politica: _politica, espera: const Duration(seconds: 2));
    });

    test('respuesta de red con estado, tipo y tiempo', () async {
      final (r, copia) = await cliente.consultar('https://api.test.mx/posts/1');
      expect(r.ok, isTrue);
      expect(r.origen, OrigenRespuesta.red);
      expect(r.http, 200);
      expect(r.tipo, 'application/json');
      expect(r.texto, '{"id":1}');
      expect(r.milisegundos, isNotNull);
      expect(copia, isNull);
      expect(cliente.cache.containsKey('https://api.test.mx/posts/1'), isTrue);
    });

    test('sin Bluetooth devuelve error y la copia de caché identificada', () async {
      await cliente.consultar('https://api.test.mx/posts/1');
      a.desconectar();
      final (r, copia) = await cliente.consultar('https://api.test.mx/posts/1');
      expect(r.ok, isFalse);
      expect(r.codigoError, 'SIN_ENLACE');
      expect(copia, isNotNull);
      expect(copia!.origen, OrigenRespuesta.cache);
      expect(copia.texto, '{"id":1}');
    });

    test('sin Bluetooth y sin caché: sólo error', () async {
      a.desconectar();
      final (r, copia) = await cliente.consultar('https://api.test.mx/posts/1');
      expect(r.codigoError, 'SIN_ENLACE');
      expect(copia, isNull);
      expect(http.consultadas, isEmpty);
    });

    test('servidor sin Internet', () async {
      http.sinInternet = true;
      final (r, _) = await cliente.consultar('https://api.test.mx/posts/1');
      expect(r.codigoError, 'SIN_INTERNET');
    });

    test('redirección válida se sigue; la no autorizada se rechaza; bucles se cortan', () async {
      final (ok, _) = await cliente.consultar('https://api.test.mx/redir-ok');
      expect(ok.ok, isTrue);
      expect(ok.redirecciones, 1);
      final (mal, _) = await cliente.consultar('https://api.test.mx/redir-mal');
      expect(mal.codigoError, 'REDIRECCION');
      final (bucle, _) = await cliente.consultar('https://api.test.mx/bucle');
      expect(bucle.codigoError, 'REDIRECCION');
      expect(http.consultadas.where((u) => u.path == '/bucle').length, _politica.maxRedirecciones + 1);
    });

    test('destino no autorizado se rechaza en el intermediario aunque B lo envíe', () async {
      final respuesta = b.mensajes.firstWhere((m) => m.tipo == TipoWeb.respuesta);
      await b.enviar(const Mensaje(canal: Canal.web, tipo: TipoWeb.peticion, sesion: 'x1', secuencia: 0, cuerpo: {'url': 'https://10.0.0.5/admin'}));
      final m = await respuesta.timeout(const Duration(seconds: 1));
      expect(m.cuerpo['codigo'], 'DESTINO');
      expect(http.consultadas, isEmpty);
    });

    test('timeout del recurso y formato no admitido', () async {
      final (lento, _) = await cliente.consultar('https://api.test.mx/lento');
      expect(lento.codigoError, 'TIMEOUT');
      final (bin, _) = await cliente.consultar('https://api.test.mx/binario');
      expect(bin.codigoError, 'TIPO');
    });

    test('imagen pequeña se transmite como bytes', () async {
      final (img, _) = await cliente.consultar('https://api.test.mx/imagen');
      expect(img.imagen, [0xFF, 0xD8, 1, 2]);
    });

    test('petición duplicada no repite la consulta de red', () async {
      const peticion = Mensaje(canal: Canal.web, tipo: TipoWeb.peticion, sesion: 'dup1', secuencia: 0, cuerpo: {'url': 'https://api.test.mx/posts/1'});
      final respuestas = <Mensaje>[];
      final sub = b.mensajes.listen(respuestas.add);
      await b.enviar(peticion);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await b.enviar(peticion);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await sub.cancel();
      expect(http.consultadas.length, 1);
      expect(respuestas.length, 2);
      expect(servidor.registros.first.duplicado, isTrue);
    });

    test('respuesta duplicada se ignora en B', () async {
      await cliente.consultar('https://api.test.mx/posts/1');
      final id = cliente.cache.values.first.id;
      await a.enviar(Mensaje(canal: Canal.web, tipo: TipoWeb.respuesta, sesion: id, secuencia: 99, cuerpo: const {'estado': 'ok'}));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(cliente.respuestasDuplicadas, 1);
    });

    test('atrás/adelante usa la caché; favoritos y estado persisten', () async {
      await cliente.consultar('https://api.test.mx/posts/1');
      await cliente.consultar('https://api.test.mx/imagen');
      expect(cliente.puedeAtras, isTrue);
      final atras = await cliente.atras();
      expect(atras!.$1.origen, OrigenRespuesta.cache);
      expect(atras.$1.url, 'https://api.test.mx/posts/1');
      expect(cliente.puedeAdelante, isTrue);
      cliente.alternarFavorito('https://api.test.mx/posts/1');
      final copia = ClienteWebRemoto(enlace: b, politica: _politica)..restaurar(cliente.serializar());
      expect(copia.favoritos, {'https://api.test.mx/posts/1'});
      expect(copia.historial.length, 2);
      expect(copia.cache['https://api.test.mx/imagen']!.imagen, [0xFF, 0xD8, 1, 2]);
    });

    test('limita solicitudes por minuto', () async {
      final limitado = IntermediarioWeb(enlace: a, http: http, politica: const PoliticaWeb(dominios: {'api.test.mx'}, maxPorMinuto: 1));
      addTearDown(limitado.dispose);
      await servidor.dispose();
      final (r1, _) = await cliente.consultar('https://api.test.mx/posts/1');
      final (r2, _) = await cliente.consultar('https://api.test.mx/posts/1');
      expect(r1.ok, isTrue);
      expect(r2.codigoError, 'LIMITE');
    });
  });
}
