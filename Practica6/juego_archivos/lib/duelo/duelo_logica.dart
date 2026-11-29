import 'dart:math';

import '../models/game_models.dart';
import '../services/game_generator.dart';

enum FaseDuelo { jugando, terminada, abandonada }

/// Jugador 0 = anfitrión (inicia y anuncia), jugador 1 = invitado (busca y
/// solicita unirse). El anfitrión siempre tiene el primer turno.
const int jugadorAnfitrion = 0;
const int jugadorInvitado = 1;

/// Intentos fallidos permitidos por ronda antes de pasar a la siguiente sin
/// puntos.
const int maxFallosRonda = 4;

class JugadaInvalida implements Exception {
  const JugadaInvalida(this.codigo, this.mensaje);

  final String codigo;
  final String mensaje;

  @override
  String toString() => mensaje;
}

/// Estado completo y serializable de una partida por Bluetooth. El anfitrión
/// es la autoridad: valida cada jugada y difunde el estado con [version]
/// creciente; el invitado ignora estados con versión menor o igual.
class EstadoDuelo {
  EstadoDuelo({
    required this.idPartida,
    required this.semilla,
    required this.dificultad,
    required this.rondasTotales,
    required this.nombres,
    this.ronda = 1,
    this.turno = jugadorAnfitrion,
    List<int>? puntos,
    this.fallosRonda = 0,
    this.fase = FaseDuelo.jugando,
    this.version = 1,
    this.ultimaSecuenciaInvitado = -1,
    this.ultimoEvento,
    List<int>? ultimaRuta,
    this.motivoFin,
  }) : puntos = puntos ?? <int>[0, 0],
       ultimaRuta = ultimaRuta ?? <int>[];

  final String idPartida;
  final int semilla;
  final Difficulty dificultad;
  final int rondasTotales;
  final List<String> nombres;
  int ronda;
  int turno;
  final List<int> puntos;
  int fallosRonda;
  FaseDuelo fase;
  int version;
  int ultimaSecuenciaInvitado;
  String? ultimoEvento;
  List<int> ultimaRuta;
  String? motivoFin;

  GameLevel get nivel => dificultad == Difficulty.basic ? GameLevel.basic : GameLevel.advanced;

  /// El tablero se deriva de la semilla y la ronda: ambos extremos generan el
  /// mismo tablero sin enviarlo.
  GameBoard get tablero => LogicaDuelo.tablero(semilla, ronda, nivel);

  bool get terminada => fase != FaseDuelo.jugando;

  int? get ganador {
    if (fase != FaseDuelo.terminada || puntos[0] == puntos[1]) return null;
    return puntos[0] > puntos[1] ? jugadorAnfitrion : jugadorInvitado;
  }

  EstadoDuelo copia() => EstadoDuelo.fromJson(toJson());

  Map<String, Object?> toJson() => <String, Object?>{
    'id': idPartida,
    'semilla': semilla,
    'dificultad': dificultad.name,
    'rondas': rondasTotales,
    'nombres': nombres,
    'ronda': ronda,
    'turno': turno,
    'puntos': puntos,
    'fallos': fallosRonda,
    'fase': fase.name,
    'version': version,
    'secInvitado': ultimaSecuenciaInvitado,
    'evento': ultimoEvento,
    'ruta': ultimaRuta,
    'motivo': motivoFin,
  };

  static EstadoDuelo fromJson(Map<String, Object?> j) {
    List<int> enteros(Object? v) => (v as List).map((e) => e as int).toList();
    return EstadoDuelo(
      idPartida: j['id']! as String,
      semilla: j['semilla']! as int,
      dificultad: Difficulty.values.byName(j['dificultad']! as String),
      rondasTotales: j['rondas']! as int,
      nombres: (j['nombres']! as List).cast<String>().toList(),
      ronda: j['ronda']! as int,
      turno: j['turno']! as int,
      puntos: enteros(j['puntos']),
      fallosRonda: j['fallos']! as int,
      fase: FaseDuelo.values.byName(j['fase']! as String),
      version: j['version']! as int,
      ultimaSecuenciaInvitado: j['secInvitado']! as int,
      ultimoEvento: j['evento'] as String?,
      ultimaRuta: enteros(j['ruta'] ?? const <int>[]),
      motivoFin: j['motivo'] as String?,
    );
  }
}

class ResultadoJugada {
  const ResultadoJugada(this.acierto, this.mensaje);

  final bool acierto;
  final String mensaje;
}

abstract final class LogicaDuelo {
  static GameBoard tablero(int semilla, int ronda, GameLevel nivel) =>
      GameGenerator(random: Random(semilla * 1009 + ronda)).generate(nivel);

  static EstadoDuelo nueva({
    required String idPartida,
    required int semilla,
    required Difficulty dificultad,
    required String anfitrion,
    required String invitado,
    int rondas = 6,
  }) => EstadoDuelo(
    idPartida: idPartida,
    semilla: semilla,
    dificultad: dificultad,
    rondasTotales: rondas,
    nombres: <String>[anfitrion, invitado],
    ultimoEvento: 'Partida creada. Turno de $anfitrion',
  );

  /// Valida forma y turno sin modificar el estado.
  static void validar(EstadoDuelo e, int jugador, List<int> ruta) {
    if (e.fase != FaseDuelo.jugando) {
      throw const JugadaInvalida('TERMINADA', 'La partida ya terminó');
    }
    if (jugador != e.turno) {
      throw const JugadaInvalida('TURNO', 'No es tu turno');
    }
    final t = e.tablero;
    if (ruta.length < 2 || ruta.length > 4) {
      throw const JugadaInvalida('FORMA', 'La ruta debe tener de 2 a 4 casillas');
    }
    if (ruta.toSet().length != ruta.length) {
      throw const JugadaInvalida('FORMA', 'Casilla repetida');
    }
    for (final i in ruta) {
      if (i < 0 || i >= t.tiles.length) {
        throw const JugadaInvalida('FORMA', 'Casilla fuera del tablero');
      }
      if (t.tiles[i].blocked) {
        throw const JugadaInvalida('FORMA', 'Casilla bloqueada');
      }
    }
    for (var k = 1; k < ruta.length; k++) {
      if (!GameGenerator.adjacent(ruta[k - 1], t.size).contains(ruta[k])) {
        throw const JugadaInvalida('FORMA', 'Las casillas deben ser adyacentes');
      }
    }
  }

  /// Aplica una jugada válida en forma. Una suma incorrecta cuenta como
  /// intento fallido y pasa el turno; una correcta suma 100 puntos y avanza
  /// de ronda.
  static ResultadoJugada aplicar(EstadoDuelo e, int jugador, List<int> ruta) {
    validar(e, jugador, ruta);
    final t = e.tablero;
    final suma = ruta.fold<int>(0, (s, i) => s + t.tiles[i].value);
    final nombre = e.nombres[jugador];
    final otro = 1 - jugador;
    e.ultimaRuta = List<int>.of(ruta);
    final ResultadoJugada resultado;
    if (suma == t.target) {
      e.puntos[jugador] += 100;
      resultado = ResultadoJugada(true, '$nombre acertó la ronda ${e.ronda} (+100)');
      _siguienteRonda(e, otro);
    } else {
      e.fallosRonda++;
      if (e.fallosRonda >= maxFallosRonda) {
        resultado = ResultadoJugada(false, '$nombre falló (suma $suma). Ronda ${e.ronda} sin ganador');
        _siguienteRonda(e, otro);
      } else {
        resultado = ResultadoJugada(false, '$nombre falló (suma $suma ≠ ${t.target})');
        e.turno = otro;
      }
    }
    e.ultimoEvento = e.terminada
        ? '${resultado.mensaje}. Fin de la partida'
        : '${resultado.mensaje}. Turno de ${e.nombres[e.turno]}';
    e.version++;
    return resultado;
  }

  static void _siguienteRonda(EstadoDuelo e, int siguienteTurno) {
    e.fallosRonda = 0;
    if (e.ronda >= e.rondasTotales) {
      e.fase = FaseDuelo.terminada;
      e.motivoFin = 'Rondas completadas';
      return;
    }
    e.ronda++;
    e.turno = siguienteTurno;
    // La última ruta pertenece al tablero anterior: no se resalta en el nuevo.
    e.ultimaRuta = <int>[];
  }

  static void abandonar(EstadoDuelo e, int jugador) {
    if (e.terminada) return;
    e.fase = FaseDuelo.abandonada;
    e.motivoFin = '${e.nombres[jugador]} abandonó la partida';
    e.ultimoEvento = e.motivoFin;
    e.version++;
  }
}
