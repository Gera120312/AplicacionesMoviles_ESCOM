import 'dart:async';

import 'sensores.dart';

enum EstadoSensor {
  detenido,
  escuchando,
  pausado,
  sinDatos,
  noDisponible,
  valorInvalido,
}

extension EstadoSensorTexto on EstadoSensor {
  String get etiqueta => switch (this) {
    EstadoSensor.detenido => 'Detenido',
    EstadoSensor.escuchando => 'Recibiendo lecturas',
    EstadoSensor.pausado => 'En pausa (app en segundo plano)',
    EstadoSensor.sinDatos => 'Sin datos recientes',
    EstadoSensor.noDisponible => 'Sensor ausente',
    EstadoSensor.valorInvalido => 'Lectura inválida descartada',
  };
}

class EventoCicloVida {
  const EventoCicloVida(this.instante, this.descripcion);

  final DateTime instante;
  final String descripcion;
}

/// Administra una suscripción: la inicia, la pausa/reanuda con el ciclo de
/// vida, detecta ausencia de datos y descarta valores no finitos.
class MonitorSensor {
  MonitorSensor(
    this.fuente, {
    this.periodo = const Duration(milliseconds: 100),
    this.limiteSinDatos = const Duration(seconds: 2),
    this.alCambiar,
  });

  final FuenteSensor fuente;

  /// 100 ms (10 Hz) basta para interacción de juego y ahorra batería frente a
  /// `SENSOR_DELAY_GAME`/`FASTEST`.
  final Duration periodo;
  final Duration limiteSinDatos;
  final void Function()? alCambiar;

  final List<EventoCicloVida> bitacora = <EventoCicloVida>[];
  final StreamController<LecturaSensor> _salida =
      StreamController<LecturaSensor>.broadcast();
  StreamSubscription<LecturaSensor>? _suscripcion;
  Timer? _vigilante;
  EstadoSensor estado = EstadoSensor.detenido;
  LecturaSensor? ultima;
  int lecturasRecibidas = 0;
  int lecturasDescartadas = 0;
  String? detalleError;

  Stream<LecturaSensor> get lecturas => _salida.stream;
  bool get activo => _suscripcion != null;

  void iniciar() {
    if (_suscripcion != null || estado == EstadoSensor.noDisponible) return;
    _registrar('Suscripción iniciada (${periodo.inMilliseconds} ms)');
    _suscripcion = fuente
        .lecturas(periodo)
        .listen(_alRecibir, onError: _alError, cancelOnError: false);
    _cambiar(EstadoSensor.escuchando);
    _vigilar();
  }

  /// Detiene la suscripción (sin uso o pantalla cerrada).
  Future<void> detener() async {
    await _cancelar();
    if (estado != EstadoSensor.noDisponible) _cambiar(EstadoSensor.detenido);
    _registrar('Suscripción detenida');
  }

  /// Al pasar a segundo plano se cancela la suscripción para no consumir
  /// batería; al volver se reanuda.
  Future<void> pausar() async {
    if (_suscripcion == null) return;
    await _cancelar();
    _cambiar(EstadoSensor.pausado);
    _registrar('App en pausa: suscripción cancelada');
  }

  void reanudar() {
    if (estado != EstadoSensor.pausado) return;
    _registrar('App reanudada: suscripción restablecida');
    estado = EstadoSensor.detenido;
    iniciar();
  }

  Future<void> dispose() async {
    await _cancelar();
    await _salida.close();
  }

  void _alRecibir(LecturaSensor lectura) {
    if (!lectura.esValida) {
      lecturasDescartadas++;
      _cambiar(EstadoSensor.valorInvalido);
      return;
    }
    lecturasRecibidas++;
    ultima = lectura;
    if (estado != EstadoSensor.escuchando) _cambiar(EstadoSensor.escuchando);
    if (!_salida.isClosed) _salida.add(lectura);
    _vigilar();
    alCambiar?.call();
  }

  void _alError(Object error) {
    if (error is SensorNoDisponible) {
      detalleError = error.toString();
      _registrar('Sensor ausente');
      _cancelar();
      _cambiar(EstadoSensor.noDisponible);
    } else {
      detalleError = '$error';
      _cambiar(EstadoSensor.sinDatos);
    }
  }

  void _vigilar() {
    _vigilante?.cancel();
    _vigilante = Timer(limiteSinDatos, () {
      if (_suscripcion != null) _cambiar(EstadoSensor.sinDatos);
    });
  }

  Future<void> _cancelar() async {
    _vigilante?.cancel();
    _vigilante = null;
    final suscripcion = _suscripcion;
    _suscripcion = null;
    await suscripcion?.cancel();
  }

  void _cambiar(EstadoSensor nuevo) {
    if (estado == nuevo) return;
    estado = nuevo;
    alCambiar?.call();
  }

  void _registrar(String texto) {
    bitacora.insert(0, EventoCicloVida(DateTime.now(), texto));
    if (bitacora.length > 30) bitacora.removeLast();
  }
}
