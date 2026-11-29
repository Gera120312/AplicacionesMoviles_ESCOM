import 'sensores.dart';

enum Direccion { arriba, abajo, izquierda, derecha }

/// Convierte la inclinación del acelerómetro en movimientos discretos del
/// cursor del tablero.
///
/// Con el teléfono en vertical y la pantalla hacia arriba, inclinar a la
/// derecha produce `x` negativo y hacia el usuario produce `y` positivo
/// (convención de Android; iOS se normaliza en el adaptador).
class DetectorInclinacion {
  DetectorInclinacion({
    this.umbral = 3.0,
    this.intervalo = const Duration(milliseconds: 350),
  });

  /// m/s² de componente lateral necesaria (≈ 18° de inclinación).
  final double umbral;
  final Duration intervalo;
  DateTime? _ultimo;

  Direccion? procesar(LecturaSensor lectura) {
    if (lectura.tipo != TipoSensor.acelerometro || !lectura.esValida) {
      return null;
    }
    final ahora = lectura.instante;
    if (_ultimo != null && ahora.difference(_ultimo!) < intervalo) return null;
    final ax = lectura.x;
    final ay = lectura.y;
    if (ax.abs() < umbral && ay.abs() < umbral) return null;
    _ultimo = ahora;
    if (ax.abs() >= ay.abs()) {
      return ax > 0 ? Direccion.izquierda : Direccion.derecha;
    }
    return ay > 0 ? Direccion.abajo : Direccion.arriba;
  }

  void reiniciar() => _ultimo = null;
}

/// Detecta un giro rápido de muñeca alrededor del eje Z (giroscopio) para
/// confirmar la casilla bajo el cursor.
class DetectorGiro {
  DetectorGiro({
    this.umbral = 3.0,
    this.enfriamiento = const Duration(milliseconds: 700),
  });

  /// rad/s; un giro deliberado supera 3 rad/s, el temblor de mano no.
  final double umbral;
  final Duration enfriamiento;
  DateTime? _ultimo;

  bool procesar(LecturaSensor lectura) {
    if (lectura.tipo != TipoSensor.giroscopio || !lectura.esValida) {
      return false;
    }
    if (lectura.z.abs() < umbral) return false;
    final ahora = lectura.instante;
    if (_ultimo != null && ahora.difference(_ultimo!) < enfriamiento) {
      return false;
    }
    _ultimo = ahora;
    return true;
  }

  void reiniciar() => _ultimo = null;
}

/// Mueve un índice de casilla en un tablero cuadrado sin salir de él.
int moverCursor(int indice, int tamano, Direccion direccion) {
  final fila = indice ~/ tamano;
  final columna = indice % tamano;
  return switch (direccion) {
    Direccion.arriba => fila > 0 ? indice - tamano : indice,
    Direccion.abajo => fila < tamano - 1 ? indice + tamano : indice,
    Direccion.izquierda => columna > 0 ? indice - 1 : indice,
    Direccion.derecha => columna < tamano - 1 ? indice + 1 : indice,
  };
}
