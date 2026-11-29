import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:p6_core/p6_core.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Acelerómetro físico (incluye gravedad) mediante sensors_plus.
///
/// iOS (CoreMotion) entrega la aceleración en unidades g y con signo opuesto
/// al de Android; sensors_plus ya la convierte a m/s² con la convención de
/// Android, por lo que la lógica es común.
class AcelerometroFisico implements FuenteSensor {
  @override
  TipoSensor get tipo => TipoSensor.acelerometro;
  @override
  OrigenLectura get origen => OrigenLectura.fisico;

  @override
  Stream<LecturaSensor> lecturas(Duration periodo) => accelerometerEventStream(samplingPeriod: periodo)
      .map((e) => LecturaSensor(tipo: tipo, x: e.x, y: e.y, z: e.z, instante: e.timestamp, origen: origen))
      .handleError((Object error) => throw _traducir(tipo, error));
}

class GiroscopioFisico implements FuenteSensor {
  @override
  TipoSensor get tipo => TipoSensor.giroscopio;
  @override
  OrigenLectura get origen => OrigenLectura.fisico;

  @override
  Stream<LecturaSensor> lecturas(Duration periodo) => gyroscopeEventStream(samplingPeriod: periodo)
      .map((e) => LecturaSensor(tipo: tipo, x: e.x, y: e.y, z: e.z, instante: e.timestamp, origen: origen))
      .handleError((Object error) => throw _traducir(tipo, error));
}

Object _traducir(TipoSensor tipo, Object error) {
  if (error is PlatformException && error.code == 'NO_SENSOR') {
    return SensorNoDisponible(tipo, error.message);
  }
  if (error is MissingPluginException) {
    return SensorNoDisponible(tipo, 'Plataforma sin soporte');
  }
  return error;
}

/// Fuentes físicas cuando la plataforma las soporta; en escritorio/pruebas
/// devuelve fuentes simuladas **marcadas como simuladas**.
FuenteSensor fuenteFisica(TipoSensor tipo) {
  final movil = Platform.isAndroid || Platform.isIOS;
  if (!movil) return FuenteSimulada(tipo, disponible: false);
  return switch (tipo) {
    TipoSensor.acelerometro => AcelerometroFisico(),
    TipoSensor.giroscopio => GiroscopioFisico(),
  };
}
