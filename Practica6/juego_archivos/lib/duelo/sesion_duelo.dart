import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:p6_core/p6_core.dart';

import '../models/game_models.dart';
import 'duelo_logica.dart';

/// Tipos del canal `juego` (ver docs/PROTOCOLO.md).
abstract final class TipoJuego {
  static const unirse = 'JOIN';
  static const aceptar = 'ACCEPT';
  static const rechazar = 'REJECT';
  static const movimiento = 'MOVE';
  static const estado = 'STATE';
  static const error = 'ERROR';
  static const salir = 'LEAVE';
  static const terminada = 'ENDED';
}

/// Persistencia mínima para recuperar la sesión tras cerrar la app.
abstract class AlmacenDuelo {
  Future<String?> leer();
  Future<void> guardar(String? json);
}

class AlmacenDueloMemoria implements AlmacenDuelo {
  String? valor;

  @override
  Future<String?> leer() async => valor;

  @override
  Future<void> guardar(String? json) async => valor = json;
}

class PartidaGuardada {
  const PartidaGuardada(this.rol, this.estado, this.secuencia);

  final RolEnlace rol;
  final EstadoDuelo estado;
  final int secuencia;

  static Future<PartidaGuardada?> cargar(AlmacenDuelo almacen) async {
    final texto = await almacen.leer();
    if (texto == null) return null;
    try {
      final j = jsonDecode(texto) as Map<String, Object?>;
      return PartidaGuardada(
        RolEnlace.values.byName(j['rol']! as String),
        EstadoDuelo.fromJson(j['estado']! as Map<String, Object?>),
        j['sec']! as int,
      );
    } on Object {
      await almacen.guardar(null);
      return null;
    }
  }
}

/// Sesión de juego sobre un [Enlace]. No conoce BLE; en pruebas se usa
/// `EnlaceMemoria`.
class SesionDuelo extends ChangeNotifier {
  SesionDuelo({
    required this.enlace,
    required this.almacen,
    required this.nombreLocal,
    this.decidirInvitado,
    this.dificultad = Difficulty.basic,
    this.rondas = 6,
    PartidaGuardada? reanudar,
    this.esperaRetransmision = const Duration(seconds: 4),
    this.maxRetransmisiones = 2,
  }) {
    if (reanudar != null && reanudar.rol == enlace.rol) {
      estado = reanudar.estado;
      _secuencia = reanudar.secuencia;
    }
    _subs
      ..add(enlace.mensajes.where((m) => m.canal == Canal.juego).listen(_alMensaje))
      ..add(enlace.estados.listen(_alEstadoEnlace))
      ..add(enlace.erroresProtocolo.listen((e) {
        aviso = 'Mensaje inválido recibido: ${e.mensaje}';
        notifyListeners();
      }));
  }

  final Enlace enlace;
  final AlmacenDuelo almacen;
  final String nombreLocal;

  /// Anfitrión: el usuario acepta o rechaza explícitamente al invitado.
  final Future<bool> Function(String nombre)? decidirInvitado;
  final Difficulty dificultad;
  final int rondas;
  final Duration esperaRetransmision;
  final int maxRetransmisiones;

  final List<StreamSubscription<Object?>> _subs = <StreamSubscription<Object?>>[];
  EstadoDuelo? estado;
  int _secuencia = 0;
  int _secEnvio = 0;
  Mensaje? _ultimoMovimiento;
  Timer? _retransmision;
  int _reintentos = 0;

  /// Mensaje transitorio para la interfaz (errores, rechazos, avisos).
  String? aviso;
  bool rechazado = false;
  bool esperandoConfirmacion = false;
  bool conexionPerdida = false;
  bool esperandoDecision = false;
  int duplicadosIgnorados = 0;

  RolEnlace get rol => enlace.rol;
  int get jugadorLocal => rol == RolEnlace.anfitrion ? jugadorAnfitrion : jugadorInvitado;
  bool get esMiTurno =>
      estado != null && !estado!.terminada && estado!.turno == jugadorLocal && !esperandoConfirmacion;

  // ------------------------------------------------------------- Acciones

  /// Turno local. El anfitrión aplica y difunde; el invitado envía MOVE y
  /// espera el STATE autoritativo.
  Future<void> jugar(List<int> ruta) async {
    final e = estado;
    if (e == null) return;
    try {
      LogicaDuelo.validar(e, jugadorLocal, ruta);
    } on JugadaInvalida catch (error) {
      aviso = error.mensaje;
      notifyListeners();
      return;
    }
    if (rol == RolEnlace.anfitrion) {
      final r = LogicaDuelo.aplicar(e, jugadorAnfitrion, ruta);
      aviso = r.mensaje;
      await _persistir();
      notifyListeners();
      await _difundir();
      return;
    }
    if (!enlace.estado.conectado) {
      aviso = 'Sin conexión: la jugada no se envió';
      notifyListeners();
      return;
    }
    _secuencia++;
    await _persistir();
    _ultimoMovimiento = Mensaje(
      canal: Canal.juego,
      tipo: TipoJuego.movimiento,
      sesion: e.idPartida,
      secuencia: _secuencia,
      cuerpo: <String, Object?>{'ruta': ruta, 'ronda': e.ronda, 'version': e.version},
    );
    esperandoConfirmacion = true;
    _reintentos = 0;
    notifyListeners();
    await _enviarSeguro(_ultimoMovimiento!);
    _programarRetransmision();
  }

  /// Prueba de la matriz: reenvía la última jugada con la misma secuencia.
  /// El anfitrión debe ignorarla y no repetir la jugada.
  Future<void> reenviarUltimaJugada() async {
    final m = _ultimoMovimiento;
    if (m == null) return;
    await _enviarSeguro(m);
  }

  void _programarRetransmision() {
    _retransmision?.cancel();
    _retransmision = Timer(esperaRetransmision, () async {
      if (!esperandoConfirmacion || _ultimoMovimiento == null) return;
      if (_reintentos >= maxRetransmisiones) {
        esperandoConfirmacion = false;
        aviso = 'El anfitrión no confirmó la jugada';
        notifyListeners();
        return;
      }
      _reintentos++;
      await _enviarSeguro(_ultimoMovimiento!);
      _programarRetransmision();
    });
  }

  /// Salida voluntaria: avisa al otro extremo y cierra la partida sin
  /// corromperla (queda como abandonada).
  Future<void> salir() async {
    final e = estado;
    if (e != null && !e.terminada) {
      LogicaDuelo.abandonar(e, jugadorLocal);
      await _enviarSeguro(_mensaje(TipoJuego.salir, e.idPartida, {'motivo': e.motivoFin}));
    }
    await almacen.guardar(null);
    notifyListeners();
  }

  /// Invitado: solicita unirse (o reanudar si hay una partida guardada).
  Future<void> solicitarUnion() async {
    rechazado = false;
    await _enviarSeguro(
      _mensaje(TipoJuego.unirse, estado?.idPartida ?? '', <String, Object?>{
        'nombre': nombreLocal,
        'idPartida': estado?.idPartida,
      }),
    );
  }

  // ------------------------------------------------------------ Recepción

  Future<void> _alMensaje(Mensaje m) async {
    if (rol == RolEnlace.anfitrion) {
      await _comoAnfitrion(m);
    } else {
      await _comoInvitado(m);
    }
    notifyListeners();
  }

  Future<void> _comoAnfitrion(Mensaje m) async {
    switch (m.tipo) {
      case TipoJuego.unirse:
        await _alSolicitudUnion(m);
      case TipoJuego.movimiento:
        await _alMovimientoInvitado(m);
      case TipoJuego.salir:
        final e = estado;
        if (e != null && e.idPartida == m.sesion && !e.terminada) {
          LogicaDuelo.abandonar(e, jugadorInvitado);
          aviso = e.motivoFin;
          await almacen.guardar(null);
        }
    }
  }

  Future<void> _alSolicitudUnion(Mensaje m) async {
    final nombre = '${m.cuerpo['nombre'] ?? 'Invitado'}';
    final idPrevio = m.cuerpo['idPartida'] as String?;
    final e = estado;
    if (idPrevio != null && idPrevio.isNotEmpty) {
      if (e != null && e.idPartida == idPrevio) {
        aviso = '$nombre se reconectó';
        conexionPerdida = false;
        await _difundir();
      } else {
        await _enviarSeguro(
          _mensaje(TipoJuego.terminada, idPrevio, const {'motivo': 'La partida ya no existe en el anfitrión'}),
        );
      }
      return;
    }
    if (e != null && !e.terminada) {
      await _enviarSeguro(_mensaje(TipoJuego.rechazar, '', const {'motivo': 'El anfitrión ya tiene una partida en curso'}));
      return;
    }
    if (esperandoDecision) return; // JOIN duplicado mientras se decide
    esperandoDecision = true;
    notifyListeners();
    final acepta = await (decidirInvitado?.call(nombre) ?? Future<bool>.value(true));
    esperandoDecision = false;
    if (!acepta) {
      await _enviarSeguro(_mensaje(TipoJuego.rechazar, '', const {'motivo': 'El anfitrión rechazó la invitación'}));
      return;
    }
    final nueva = LogicaDuelo.nueva(
      idPartida: nuevoId(),
      semilla: Random.secure().nextInt(1 << 30),
      dificultad: dificultad,
      anfitrion: nombreLocal,
      invitado: nombre,
      rondas: rondas,
    );
    estado = nueva;
    await _persistir();
    await _enviarSeguro(_mensaje(TipoJuego.aceptar, nueva.idPartida, {'estado': nueva.toJson()}));
  }

  Future<void> _alMovimientoInvitado(Mensaje m) async {
    final e = estado;
    if (e == null || e.idPartida != m.sesion) {
      await _enviarSeguro(_mensaje(TipoJuego.error, m.sesion, {
        'codigo': 'PARTIDA',
        'mensaje': 'Partida desconocida',
        'secuencia': m.secuencia,
      }));
      return;
    }
    if (m.secuencia <= e.ultimaSecuenciaInvitado) {
      // Duplicado: no se repite la jugada; se reenvía el estado vigente.
      duplicadosIgnorados++;
      aviso = 'Jugada duplicada #${m.secuencia} ignorada';
      await _difundir();
      return;
    }
    e.ultimaSecuenciaInvitado = m.secuencia;
    final ruta = (m.cuerpo['ruta'] as List?)?.whereType<int>().toList() ?? const <int>[];
    try {
      final r = LogicaDuelo.aplicar(e, jugadorInvitado, ruta);
      aviso = r.mensaje;
    } on JugadaInvalida catch (error) {
      e.version++;
      aviso = 'Jugada rechazada: ${error.mensaje}';
      await _enviarSeguro(_mensaje(TipoJuego.error, e.idPartida, {
        'codigo': error.codigo,
        'mensaje': error.mensaje,
        'secuencia': m.secuencia,
      }));
    }
    await _persistir();
    await _difundir();
  }

  Future<void> _comoInvitado(Mensaje m) async {
    switch (m.tipo) {
      case TipoJuego.aceptar:
      case TipoJuego.estado:
        final j = m.cuerpo['estado'];
        if (j is! Map<String, Object?>) return;
        final EstadoDuelo recibido;
        try {
          recibido = EstadoDuelo.fromJson(j);
        } on Object {
          aviso = 'Estado inválido recibido';
          return;
        }
        final actual = estado;
        final nuevaPartida = actual == null || actual.idPartida != recibido.idPartida;
        if (nuevaPartida && m.tipo != TipoJuego.aceptar && actual != null) return;
        if (!nuevaPartida && recibido.version <= actual.version) {
          duplicadosIgnorados++;
          return; // estado viejo o repetido
        }
        estado = recibido;
        conexionPerdida = false;
        rechazado = false;
        if (recibido.ultimaSecuenciaInvitado >= _secuencia) {
          esperandoConfirmacion = false;
          _retransmision?.cancel();
        }
        if (nuevaPartida) _secuencia = max(_secuencia, recibido.ultimaSecuenciaInvitado);
        aviso = recibido.ultimoEvento;
        if (recibido.terminada) {
          await almacen.guardar(null);
        } else {
          await _persistir();
        }
      case TipoJuego.rechazar:
        rechazado = true;
        aviso = '${m.cuerpo['motivo'] ?? 'Solicitud rechazada'}';
      case TipoJuego.error:
        aviso = 'El anfitrión rechazó la jugada: ${m.cuerpo['mensaje']}';
        if (m.cuerpo['secuencia'] == _secuencia) {
          esperandoConfirmacion = false;
          _retransmision?.cancel();
        }
      case TipoJuego.terminada:
        final e = estado;
        if (e != null && e.idPartida == m.sesion) {
          e
            ..fase = FaseDuelo.abandonada
            ..motivoFin = '${m.cuerpo['motivo']}'
            ..ultimoEvento = e.motivoFin;
        }
        aviso = 'La partida terminó: ${m.cuerpo['motivo']}';
        await almacen.guardar(null);
      case TipoJuego.salir:
        final e = estado;
        if (e != null && e.idPartida == m.sesion && !e.terminada) {
          LogicaDuelo.abandonar(e, jugadorAnfitrion);
          aviso = e.motivoFin;
          await almacen.guardar(null);
        }
    }
  }

  void _alEstadoEnlace(EstadoEnlace nuevo) {
    if (nuevo.conectado) {
      if (conexionPerdida) aviso = 'Conexión restablecida. Sincronizando partida…';
      conexionPerdida = false;
      if (rol == RolEnlace.cliente) unawaited(solicitarUnion());
    } else if (nuevo == EstadoEnlace.desconectado ||
        nuevo == EstadoEnlace.bluetoothApagado ||
        (rol == RolEnlace.anfitrion && nuevo == EstadoEnlace.anunciando && estado != null)) {
      if (estado != null && !estado!.terminada) {
        conexionPerdida = true;
        aviso = 'Conexión perdida. La partida está guardada y puede reanudarse.';
      }
      esperandoConfirmacion = false;
      _retransmision?.cancel();
    }
    notifyListeners();
  }

  // --------------------------------------------------------------- Comunes

  Future<void> _difundir() async {
    final e = estado;
    if (e == null) return;
    await _enviarSeguro(_mensaje(TipoJuego.estado, e.idPartida, {'estado': e.toJson()}));
  }

  Mensaje _mensaje(String tipo, String sesion, Map<String, Object?> cuerpo) =>
      Mensaje(canal: Canal.juego, tipo: tipo, sesion: sesion, secuencia: _secEnvio++, cuerpo: cuerpo);

  Future<void> _enviarSeguro(Mensaje m) async {
    if (!enlace.estado.conectado) return;
    try {
      await enlace.enviar(m);
    } on Object {
      // La pérdida de conexión se refleja por el flujo de estados.
    }
  }

  Future<void> _persistir() async {
    final e = estado;
    if (e == null || e.terminada) {
      await almacen.guardar(null);
      return;
    }
    await almacen.guardar(jsonEncode({'rol': rol.name, 'estado': e.toJson(), 'sec': _secuencia}));
  }

  bool _desechado = false;

  /// Los manejadores asíncronos pueden terminar después de cerrar la pantalla.
  @override
  void notifyListeners() {
    if (!_desechado) super.notifyListeners();
  }

  @override
  void dispose() {
    _desechado = true;
    _retransmision?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
