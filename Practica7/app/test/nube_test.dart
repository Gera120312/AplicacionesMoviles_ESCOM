import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventario/nube/apertura.dart';
import 'package:inventario/nube/auth_service.dart';
import 'package:inventario/nube/envio.dart';
import 'package:inventario/nube/perfil.dart';
import 'package:inventario/nube/temas.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Apertura de notificaciones', () {
    const datos = {'tipo': 'aviso', 'nid': 'av-1234567890', 'uid': 'ana'};

    test('abre cuando el destinatario es la sesión actual', () {
      final a = decidirApertura(datos, 'ana');
      expect(a.tipo, TipoApertura.abrir);
      expect(a.nid, 'av-1234567890');
    });

    test('no navega si el aviso es de otra cuenta en el mismo teléfono', () {
      expect(decidirApertura(datos, 'beto').tipo, TipoApertura.otraCuenta);
    });

    test('sin sesión pide iniciar sesión', () {
      expect(decidirApertura(datos, null).tipo, TipoApertura.sinSesion);
    });

    test('rechaza IDs manipulados o cargas incompletas', () {
      for (final d in [
        {'tipo': 'aviso', 'nid': '../users/x', 'uid': 'ana'},
        {'tipo': 'aviso', 'nid': 'corto', 'uid': 'ana'},
        {'tipo': 'otro', 'nid': 'av-1234567890', 'uid': 'ana'},
        {'tipo': 'aviso', 'uid': 'ana'},
        {'tipo': 'aviso', 'nid': 'av-1234567890'},
        <String, dynamic>{},
      ]) {
        expect(decidirApertura(d, 'ana').tipo, TipoApertura.invalida, reason: '$d');
      }
    });
  });

  group('Borrador de envío', () {
    test('valida modo y destinatarios', () {
      final b = BorradorEnvio()
        ..titulo = 'Junta'
        ..cuerpo = 'Mañana';
      expect(b.validar(), contains('exactamente un'));
      b.seleccion.add('ana');
      expect(b.validar(), isNull);
      b.modo = ModoEnvio.varios;
      expect(b.validar(), contains('al menos dos'));
      b.seleccion.add('beto');
      expect(b.validar(), isNull);
      b.modo = ModoEnvio.todos;
      expect(b.aJson()['recipients'], isEmpty);
      expect(b.validar(), isNull);
    });

    test('valida longitudes de título y mensaje', () {
      final b = BorradorEnvio()
        ..modo = ModoEnvio.todos
        ..titulo = ''
        ..cuerpo = 'x';
      expect(b.validar(), contains('título'));
      b.titulo = 'x' * 81;
      expect(b.validar(), contains('título'));
      b.titulo = 'ok';
      b.cuerpo = 'x' * 501;
      expect(b.validar(), contains('mensaje'));
    });

    test('el ID se conserva para reintentar y cambia con el contenido', () {
      final b = BorradorEnvio(random: Random(1));
      final id = b.id;
      expect(b.aJson()['id'], id); // reintento: mismo ID
      expect(b.aJson()['id'], id);
      b.cambiar((x) => x.titulo = 'Otro');
      expect(b.id, isNot(id));
      expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(b.id), isTrue);
    });

    test('ordena los destinatarios y distingue aceptación de lectura', () {
      final b = BorradorEnvio()
        ..modo = ModoEnvio.varios
        ..seleccion.addAll(['zeta', 'ana']);
      expect(b.aJson()['recipients'], ['ana', 'zeta']);
      expect(describirEntrega('aceptada'), contains('no implica'));
    });

    test('Destinatario desde JSON', () {
      final d = Destinatario.desdeJson({'uid': 'u1', 'displayName': ' ', 'devices': 2});
      expect(d.nombre, '(sin nombre)');
      expect(d.dispositivos, 2);
    });
  });

  group('Perfil', () {
    test('valida como las reglas de Firestore', () {
      expect(const Perfil(displayName: '  ').validar(), isNotNull);
      expect(Perfil(displayName: 'x' * 41).validar(), isNotNull);
      expect(Perfil(displayName: 'Ana', career: 'x' * 61).validar(), isNotNull);
      expect(Perfil(displayName: 'Ana', bio: 'x' * 201).validar(), isNotNull);
      expect(const Perfil(displayName: 'Ana', career: 'ISC', bio: 'Hola').validar(), isNull);
    });

    test('sólo envía campos editables (nunca rol)', () {
      final campos = const Perfil(displayName: ' Ana ', career: 'ISC').camposEditables();
      expect(campos.keys, unorderedEquals(['displayName', 'career', 'bio']));
      expect(campos['displayName'], 'Ana');
    });
  });

  group('Errores de autenticación', () {
    test('no revela si la cuenta existe', () {
      expect(mensajeErrorAuth('user-not-found'), mensajeErrorAuth('wrong-password'));
      expect(mensajeErrorAuth('invalid-credential'), 'Correo o contraseña incorrectos.');
    });

    test('mensajes específicos y genérico', () {
      expect(mensajeErrorAuth('email-already-in-use'), contains('Ya existe'));
      expect(mensajeErrorAuth('network-request-failed'), contains('Sin conexión'));
      expect(mensajeErrorAuth('raro'), contains('raro'));
    });
  });

  group('Temas', () {
    test('Guinda IPN y Azul ESCOM en claro y oscuro', () {
      for (final p in Paleta.values) {
        final claro = construirTema(p, Brightness.light);
        final oscuro = construirTema(p, Brightness.dark);
        expect(claro.colorScheme.brightness, Brightness.light);
        expect(oscuro.colorScheme.brightness, Brightness.dark);
        expect(claro.appBarTheme.backgroundColor, p.color);
      }
    });

    test('la preferencia se guarda', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final t = TemaController(prefs);
      expect(t.paleta, Paleta.guindaIpn);
      await t.cambiarPaleta(Paleta.azulEscom);
      await t.cambiarModo(ThemeMode.dark);
      final otra = TemaController(prefs);
      expect(otra.paleta, Paleta.azulEscom);
      expect(otra.modo, ThemeMode.dark);
    });
  });
}
