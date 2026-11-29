import 'dart:async';
import 'dart:math';

enum TipoSensor { acelerometro, giroscopio }

extension TipoSensorInfo on TipoSensor {
  String get nombre => switch (this) {
    TipoSensor.acelerometro => 'Acelerómetro',
    TipoSensor.giroscopio => 'Giroscopio',
  };

  String get unidad => switch (this) {
    TipoSensor.acelerometro => 'm/s²',
    TipoSensor.giroscopio => 'rad/s',
  };
}

/// Origen de la lectura: las simuladas nunca se presentan como físicas.
enum OrigenLectura { fisico, simulado }

class LecturaSensor {
  const LecturaSensor({
    required this.tipo,
    required this.x,
    required this.y,
    required this.z,
    required this.instante,
    required this.origen,
  });

  final TipoSensor tipo;
  final double x;
  final double y;
  final double z;
  final DateTime instante;
  final OrigenLectura origen;

  String get unidad => tipo.unidad;
  double get magnitud => sqrt(x * x + y * y + z * z);
  bool get esValida => x.isFinite && y.isFinite && z.isFinite;
}

class SensorNoDisponible implements Exception {
  const SensorNoDisponible(this.tipo, [this.detalle]);

  final TipoSensor tipo;
  final String? detalle;

  @override
  String toString() => '${tipo.nombre} no disponible${detalle == null ? '' : ': $detalle'}';
}

/// Interfaz que separa la lógica del sensor real. Las implementaciones
/// físicas viven en `p6_plataforma` (sensors_plus); la simulada aquí.
abstract class FuenteSensor {
  TipoSensor get tipo;
  OrigenLectura get origen;

  /// Flujo de lecturas con el periodo pedido. Si el sensor no existe, el flujo
  /// emite [SensorNoDisponible] como error.
  Stream<LecturaSensor> lecturas(Duration periodo);
}

/// Fuente programable para pruebas y para el "modo simulado" de la app.
class FuenteSimulada implements FuenteSensor {
  FuenteSimulada(
    this.tipo, {
    this.disponible = true,
    Iterable<(double, double, double)>? secuencia,
  }) : _secuencia = secuencia?.toList();

  @override
  final TipoSensor tipo;
  @override
  OrigenLectura get origen => OrigenLectura.simulado;
  bool disponible;
  final List<(double, double, double)>? _secuencia;
  final StreamController<LecturaSensor> _manual =
      StreamController<LecturaSensor>.broadcast();
  int suscripcionesActivas = 0;

  /// Inyecta un valor manualmente (pruebas de extremos).
  void emitir(double x, double y, double z) {
    _manual.add(
      LecturaSensor(
        tipo: tipo,
        x: x,
        y: y,
        z: z,
        instante: DateTime.now(),
        origen: OrigenLectura.simulado,
      ),
    );
  }

  @override
  Stream<LecturaSensor> lecturas(Duration periodo) {
    if (!disponible) {
      return Stream<LecturaSensor>.error(SensorNoDisponible(tipo, 'simulado'));
    }
    late StreamController<LecturaSensor> controlador;
    Timer? temporizador;
    StreamSubscription<LecturaSensor>? manual;
    var indice = 0;
    final aleatorio = Random(tipo.index + 7);
    controlador = StreamController<LecturaSensor>(
      onListen: () {
        suscripcionesActivas++;
        manual = _manual.stream.listen(controlador.add);
        temporizador = Timer.periodic(periodo, (_) {
          final secuencia = _secuencia;
          final (double, double, double) valor;
          if (secuencia != null) {
            if (secuencia.isEmpty) return;
            valor = secuencia[indice % secuencia.length];
            indice++;
          } else {
            final t = indice++ / 10;
            valor = tipo == TipoSensor.acelerometro
                ? (sin(t) * 2, cos(t) * 2, 9.81 + aleatorio.nextDouble() * 0.1)
                : (aleatorio.nextDouble() * 0.05, 0.0, sin(t) * 0.5);
          }
          controlador.add(
            LecturaSensor(
              tipo: tipo,
              x: valor.$1,
              y: valor.$2,
              z: valor.$3,
              instante: DateTime.now(),
              origen: OrigenLectura.simulado,
            ),
          );
        });
      },
      onCancel: () async {
        suscripcionesActivas--;
        temporizador?.cancel();
        await manual?.cancel();
      },
    );
    return controlador.stream;
  }
}
