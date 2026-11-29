import 'dart:async';

import 'package:p6_core/p6_core.dart';
import 'package:test/test.dart';

LecturaSensor _l(TipoSensor t, double x, double y, double z, DateTime i) =>
    LecturaSensor(tipo: t, x: x, y: y, z: z, instante: i, origen: OrigenLectura.simulado);

void main() {
  group('MonitorSensor', () {
    test('lecturas normales: estado, unidad y origen simulado', () async {
      final fuente = FuenteSimulada(TipoSensor.acelerometro, secuencia: const [(0.1, 0.2, 9.8)]);
      final monitor = MonitorSensor(fuente, periodo: const Duration(milliseconds: 10));
      monitor.iniciar();
      final lectura = await monitor.lecturas.first.timeout(const Duration(seconds: 1));
      expect(lectura.unidad, 'm/s²');
      expect(lectura.origen, OrigenLectura.simulado);
      expect(monitor.estado, EstadoSensor.escuchando);
      await monitor.detener();
      expect(fuente.suscripcionesActivas, 0);
      expect(monitor.estado, EstadoSensor.detenido);
    });

    test('sensor ausente', () async {
      final monitor = MonitorSensor(FuenteSimulada(TipoSensor.giroscopio, disponible: false));
      monitor.iniciar();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(monitor.estado, EstadoSensor.noDisponible);
      expect(monitor.activo, isFalse);
    });

    test('ausencia de datos', () async {
      final monitor = MonitorSensor(
        FuenteSimulada(TipoSensor.acelerometro, secuencia: const []),
        periodo: const Duration(milliseconds: 10),
        limiteSinDatos: const Duration(milliseconds: 50),
      );
      monitor.iniciar();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(monitor.estado, EstadoSensor.sinDatos);
      await monitor.dispose();
    });

    test('valores extremos y no finitos', () async {
      final fuente = FuenteSimulada(TipoSensor.giroscopio, secuencia: const []);
      final monitor = MonitorSensor(fuente);
      monitor.iniciar();
      await Future<void>.delayed(Duration.zero);
      fuente.emitir(double.nan, 0, 0);
      await Future<void>.delayed(Duration.zero);
      expect(monitor.estado, EstadoSensor.valorInvalido);
      expect(monitor.lecturasDescartadas, 1);
      fuente.emitir(1e6, -1e6, 34.9);
      await Future<void>.delayed(Duration.zero);
      expect(monitor.ultima!.x, 1e6);
      expect(monitor.estado, EstadoSensor.escuchando);
      await monitor.dispose();
    });

    test('pausa cancela la suscripción y reanudar la restablece', () async {
      final fuente = FuenteSimulada(TipoSensor.acelerometro, secuencia: const [(0, 0, 9.8)]);
      final monitor = MonitorSensor(fuente, periodo: const Duration(milliseconds: 10));
      monitor.iniciar();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await monitor.pausar();
      expect(monitor.estado, EstadoSensor.pausado);
      expect(fuente.suscripcionesActivas, 0);
      final antes = monitor.lecturasRecibidas;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(monitor.lecturasRecibidas, antes);
      monitor.reanudar();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(monitor.lecturasRecibidas, greaterThan(antes));
      expect(monitor.bitacora.map((e) => e.descripcion), contains(contains('reanudada')));
      await monitor.dispose();
    });
  });

  group('Gestos', () {
    final t0 = DateTime(2026);

    test('inclinación produce direcciones con intervalo mínimo', () {
      final d = DetectorInclinacion();
      expect(d.procesar(_l(TipoSensor.acelerometro, 0.5, 0.5, 9.8, t0)), isNull);
      expect(d.procesar(_l(TipoSensor.acelerometro, -5, 0, 8, t0)), Direccion.derecha);
      expect(d.procesar(_l(TipoSensor.acelerometro, -5, 0, 8, t0.add(const Duration(milliseconds: 100)))), isNull);
      expect(d.procesar(_l(TipoSensor.acelerometro, 5, 1, 8, t0.add(const Duration(milliseconds: 400)))), Direccion.izquierda);
      expect(d.procesar(_l(TipoSensor.acelerometro, 0, 6, 8, t0.add(const Duration(milliseconds: 800)))), Direccion.abajo);
      expect(d.procesar(_l(TipoSensor.acelerometro, 0, -6, 8, t0.add(const Duration(milliseconds: 1200)))), Direccion.arriba);
      expect(d.procesar(_l(TipoSensor.giroscopio, 0, -6, 8, t0.add(const Duration(seconds: 3)))), isNull);
    });

    test('giro rápido con enfriamiento', () {
      final g = DetectorGiro();
      expect(g.procesar(_l(TipoSensor.giroscopio, 0, 0, 1, t0)), isFalse);
      expect(g.procesar(_l(TipoSensor.giroscopio, 0, 0, -4, t0)), isTrue);
      expect(g.procesar(_l(TipoSensor.giroscopio, 0, 0, 4, t0.add(const Duration(milliseconds: 200)))), isFalse);
      expect(g.procesar(_l(TipoSensor.giroscopio, 0, 0, 4, t0.add(const Duration(seconds: 1)))), isTrue);
      expect(g.procesar(_l(TipoSensor.giroscopio, 0, 0, double.infinity, t0.add(const Duration(seconds: 3)))), isFalse);
    });

    test('cursor no sale del tablero', () {
      expect(moverCursor(0, 4, Direccion.arriba), 0);
      expect(moverCursor(0, 4, Direccion.izquierda), 0);
      expect(moverCursor(0, 4, Direccion.derecha), 1);
      expect(moverCursor(0, 4, Direccion.abajo), 4);
      expect(moverCursor(15, 4, Direccion.abajo), 15);
      expect(moverCursor(15, 4, Direccion.derecha), 15);
    });
  });
}
