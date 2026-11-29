import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:juego_archivos/duelo/duelo_logica.dart';
import 'package:juego_archivos/duelo/sesion_duelo.dart';
import 'package:juego_archivos/models/game_models.dart';
import 'package:juego_archivos/services/game_generator.dart';
import 'package:p6_core/p6_core.dart';

/// Busca una ruta válida (correcta o incorrecta) en el tablero actual.
List<int> rutaCorrecta(EstadoDuelo e) => List<int>.of(e.tablero.solution);

List<int> rutaIncorrecta(EstadoDuelo e) {
  final t = e.tablero;
  for (var i = 0; i < t.tiles.length; i++) {
    if (t.tiles[i].blocked) continue;
    for (final j in GameGenerator.adjacent(i, t.size)) {
      if (t.tiles[j].blocked) continue;
      if (t.tiles[i].value + t.tiles[j].value != t.target) return <int>[i, j];
    }
  }
  throw StateError('sin ruta incorrecta');
}

Future<void> esperar(bool Function() condicion) async {
  for (var i = 0; i < 200; i++) {
    if (condicion()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw TimeoutException('condición no cumplida');
}

void main() {
  group('Lógica del duelo', () {
    EstadoDuelo nueva() => LogicaDuelo.nueva(
      idPartida: 'p1',
      semilla: 42,
      dificultad: Difficulty.basic,
      anfitrion: 'Ana',
      invitado: 'Beto',
      rondas: 3,
    );

    test('ambos extremos generan el mismo tablero con la semilla', () {
      final a = nueva().tablero;
      final b = EstadoDuelo.fromJson(nueva().toJson()).tablero;
      expect(a.tiles.map((t) => t.value), b.tiles.map((t) => t.value));
      expect(a.target, b.target);
    });

    test('el anfitrión empieza y se valida el turno', () {
      final e = nueva();
      expect(e.turno, jugadorAnfitrion);
      expect(() => LogicaDuelo.aplicar(e, jugadorInvitado, rutaCorrecta(e)),
          throwsA(isA<JugadaInvalida>().having((j) => j.codigo, 'codigo', 'TURNO')));
    });

    test('se validan forma, adyacencia y casillas repetidas', () {
      final e = nueva();
      expect(() => LogicaDuelo.validar(e, 0, [0]), throwsA(isA<JugadaInvalida>()));
      expect(() => LogicaDuelo.validar(e, 0, [0, 0]), throwsA(isA<JugadaInvalida>()));
      expect(() => LogicaDuelo.validar(e, 0, [0, 15]), throwsA(isA<JugadaInvalida>()));
      expect(() => LogicaDuelo.validar(e, 0, [0, 99]), throwsA(isA<JugadaInvalida>()));
    });

    test('acierto suma puntos, avanza ronda y alterna turno', () {
      final e = nueva();
      final r = LogicaDuelo.aplicar(e, jugadorAnfitrion, rutaCorrecta(e));
      expect(r.acierto, isTrue);
      expect(e.puntos, [100, 0]);
      expect(e.ronda, 2);
      expect(e.turno, jugadorInvitado);
      expect(e.version, 2);
      expect(e.ultimaRuta, isEmpty, reason: 'la ruta anterior no se resalta en el tablero nuevo');
    });

    test('fallo pasa el turno; 4 fallos saltan la ronda', () {
      final e = nueva();
      for (var k = 0; k < maxFallosRonda; k++) {
        LogicaDuelo.aplicar(e, e.turno, rutaIncorrecta(e));
      }
      expect(e.ronda, 2);
      expect(e.puntos, [0, 0]);
      expect(e.fallosRonda, 0);
    });

    test('termina tras las rondas y declara ganador', () {
      final e = nueva();
      while (!e.terminada) {
        LogicaDuelo.aplicar(e, e.turno, rutaCorrecta(e));
      }
      expect(e.fase, FaseDuelo.terminada);
      expect(e.ganador, jugadorAnfitrion); // 200 vs 100
      expect(() => LogicaDuelo.validar(e, e.turno, [0, 1]), throwsA(isA<JugadaInvalida>()));
    });
  });

  group('Sesión sobre enlace', () {
    late EnlaceMemoria a;
    late EnlaceMemoria b;
    late AlmacenDueloMemoria almacenA;
    late AlmacenDueloMemoria almacenB;
    late SesionDuelo anfitrion;
    late SesionDuelo invitado;
    var aceptar = true;

    setUp(() async {
      (a, b) = EnlaceMemoria.par(maxTrama: 40);
      almacenA = AlmacenDueloMemoria();
      almacenB = AlmacenDueloMemoria();
      aceptar = true;
      anfitrion = SesionDuelo(enlace: a, almacen: almacenA, nombreLocal: 'Ana', decidirInvitado: (_) async => aceptar, rondas: 3);
      invitado = SesionDuelo(enlace: b, almacen: almacenB, nombreLocal: 'Beto', esperaRetransmision: const Duration(milliseconds: 100));
    });

    tearDown(() {
      anfitrion.dispose();
      invitado.dispose();
    });

    Future<void> unir() async {
      await invitado.solicitarUnion();
      await esperar(() => invitado.estado != null);
    }

    test('solicitud, aceptación explícita y estado en ambos extremos', () async {
      await unir();
      expect(anfitrion.estado!.idPartida, invitado.estado!.idPartida);
      expect(invitado.estado!.nombres, ['Ana', 'Beto']);
      expect(anfitrion.esMiTurno, isTrue);
      expect(invitado.esMiTurno, isFalse);
      expect(almacenA.valor, isNotNull);
      expect(almacenB.valor, isNotNull);
    });

    test('rechazo del anfitrión', () async {
      aceptar = false;
      await invitado.solicitarUnion();
      await esperar(() => invitado.rechazado);
      expect(invitado.estado, isNull);
    });

    test('jugadas alternadas se sincronizan', () async {
      await unir();
      await anfitrion.jugar(rutaIncorrecta(anfitrion.estado!));
      await esperar(() => invitado.estado!.turno == jugadorInvitado);
      await invitado.jugar(rutaCorrecta(invitado.estado!));
      await esperar(() => anfitrion.estado!.puntos[1] == 100 && invitado.estado!.puntos[1] == 100);
      expect(invitado.esperandoConfirmacion, isFalse);
      expect(anfitrion.estado!.ronda, 2);
      expect(invitado.estado!.version, anfitrion.estado!.version);
    });

    test('un mensaje duplicado no repite la jugada', () async {
      await unir();
      await anfitrion.jugar(rutaIncorrecta(anfitrion.estado!));
      await esperar(() => invitado.esMiTurno);
      await invitado.jugar(rutaCorrecta(invitado.estado!));
      await esperar(() => anfitrion.estado!.puntos[1] == 100);
      final version = anfitrion.estado!.version;
      await invitado.reenviarUltimaJugada();
      await invitado.reenviarUltimaJugada();
      await esperar(() => anfitrion.duplicadosIgnorados == 2);
      expect(anfitrion.estado!.puntos[1], 100);
      expect(anfitrion.estado!.version, version);
    });

    test('jugada fuera de turno del invitado es rechazada por el anfitrión', () async {
      await unir();
      final e = invitado.estado!;
      await b.enviar(Mensaje(canal: Canal.juego, tipo: TipoJuego.movimiento, sesion: e.idPartida, secuencia: 50, cuerpo: {'ruta': rutaCorrecta(e)}));
      await esperar(() => (invitado.aviso ?? '').contains('No es tu turno'));
      expect(anfitrion.estado!.puntos, [0, 0]);
    });

    test('desconexión y reconexión recuperan la partida sin corromperla', () async {
      await unir();
      await anfitrion.jugar(rutaCorrecta(anfitrion.estado!));
      await esperar(() => invitado.estado!.ronda == 2);
      a.desconectar();
      await esperar(() => invitado.conexionPerdida && anfitrion.conexionPerdida);
      // Jugada local durante la desconexión: no se aplica ni se envía.
      await invitado.jugar(rutaCorrecta(invitado.estado!));
      expect(invitado.aviso, contains('Sin conexión'));
      a.reconectar();
      await esperar(() => !invitado.conexionPerdida);
      await esperar(() => invitado.estado!.version == anfitrion.estado!.version);
      expect(invitado.estado!.puntos, [100, 0]);
      await invitado.jugar(rutaCorrecta(invitado.estado!));
      await esperar(() => anfitrion.estado!.puntos[1] == 100);
    });

    test('reinicio de la app del invitado: reanuda desde lo persistido', () async {
      await unir();
      await anfitrion.jugar(rutaCorrecta(anfitrion.estado!));
      await esperar(() => invitado.estado!.ronda == 2);
      invitado.dispose();
      final guardada = await PartidaGuardada.cargar(almacenB);
      expect(guardada, isNotNull);
      invitado = SesionDuelo(enlace: b, almacen: almacenB, nombreLocal: 'Beto', reanudar: guardada);
      expect(invitado.estado!.ronda, 2);
      await invitado.solicitarUnion();
      await esperar(() => (anfitrion.aviso ?? '').contains('reconectó'));
    });

    test('si el anfitrión ya no tiene la partida, el invitado es informado', () async {
      await unir();
      final guardada = await PartidaGuardada.cargar(almacenB);
      anfitrion.dispose();
      anfitrion = SesionDuelo(enlace: a, almacen: AlmacenDueloMemoria(), nombreLocal: 'Ana');
      invitado.dispose();
      invitado = SesionDuelo(enlace: b, almacen: almacenB, nombreLocal: 'Beto', reanudar: guardada);
      await invitado.solicitarUnion();
      await esperar(() => invitado.estado!.fase == FaseDuelo.abandonada);
      expect(invitado.aviso, contains('terminó'));
      expect(almacenB.valor, isNull);
    });

    test('salida de un participante: ambos ven la partida abandonada', () async {
      await unir();
      await invitado.salir();
      await esperar(() => anfitrion.estado!.fase == FaseDuelo.abandonada);
      expect(invitado.estado!.fase, FaseDuelo.abandonada);
      expect(almacenA.valor, isNull);
      expect(almacenB.valor, isNull);
    });
  });
}
