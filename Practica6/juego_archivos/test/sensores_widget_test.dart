import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juego_archivos/controllers/control_movimiento.dart';
import 'package:p6_core/p6_core.dart';
import 'package:p6_plataforma/p6_plataforma.dart';

void main() {
  testWidgets('Pantalla de sensores: lectura simulada marcada y sensor ausente', (tester) async {
    final acel = FuenteSimulada(TipoSensor.acelerometro, secuencia: const [(1.5, -2.0, 9.6)]);
    final giro = FuenteSimulada(TipoSensor.giroscopio, disponible: false);
    await tester.pumpWidget(MaterialApp(
      home: PantallaSensores(
        fabricaFuente: (tipo, _) => tipo == TipoSensor.acelerometro ? acel : giro,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('SIMULADO'), findsNWidgets(2));
    expect(find.textContaining('Recibiendo lecturas'), findsOneWidget);
    expect(find.textContaining('m/s²'), findsWidgets);
    expect(find.textContaining('Sensor ausente'), findsWidgets);
    // Al cerrar la pantalla se cancelan las suscripciones.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    expect(acel.suscripcionesActivas, 0);
  });

  testWidgets('Control por movimiento: inclinación mueve el cursor y giro selecciona', (tester) async {
    final acel = FuenteSimulada(TipoSensor.acelerometro, secuencia: const []);
    final giro = FuenteSimulada(TipoSensor.giroscopio, secuencia: const []);
    final seleccionadas = <int>[];
    final control = ControlMovimiento(
      fabrica: (t) => t == TipoSensor.acelerometro ? acel : giro,
      tamanoTablero: 4,
      alSeleccionar: seleccionadas.add,
    );
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    control.activar();
    await tester.pump();
    acel.emitir(-6, 0, 8); // inclinación a la derecha
    await tester.pump();
    expect(control.cursor, 1);
    // El intervalo mínimo usa el instante real de la lectura.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    acel.emitir(0, 6, 8); // hacia el usuario: baja una fila
    await tester.pump();
    expect(control.cursor, 5);
    giro.emitir(0, 0, 4.2);
    await tester.pump();
    expect(seleccionadas, [5]);

    // Pausa del juego: la suscripción se cancela y se restablece al reanudar.
    // (Las cancelaciones de flujos se completan con el reloj real.)
    await tester.runAsync(() async {
      await control.pausarPorJuego(true);
      expect(acel.suscripcionesActivas, 0);
      expect(control.acelerometro!.estado, EstadoSensor.pausado);
      await control.pausarPorJuego(false);
      expect(acel.suscripcionesActivas, 1);
      await control.desactivar();
      expect(giro.suscripcionesActivas, 0);
    });
    control.dispose();
  });
}
