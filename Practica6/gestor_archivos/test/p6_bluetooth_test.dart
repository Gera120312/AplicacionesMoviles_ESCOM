import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_archivos/bluetooth/consulta_web_screen.dart';
import 'package:gestor_archivos/bluetooth/transferencia_controller.dart';
import 'package:gestor_archivos/widgets/proteccion_sensible.dart';
import 'package:p6_core/p6_core.dart';
import 'package:p6_plataforma/p6_plataforma.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AutenticadorFalso extends AutenticadorSistema {
  AutenticadorFalso(this.resultado);

  final ResultadoAutenticacion resultado;
  int llamadas = 0;

  @override
  Future<ResultadoAutenticacion> autenticar(String motivo) async {
    llamadas++;
    return resultado;
  }
}

Future<void> esperar(bool Function() c) async {
  for (var i = 0; i < 300; i++) {
    if (c()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw TimeoutException('condición no cumplida');
}

Widget _app(Future<bool> Function(BuildContext) accion, void Function(bool) resultado) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () async => resultado(await accion(context)),
        child: const Text('Eliminar'),
      ),
    ),
  ),
);

void main() {
  group('Acción sensible protegida', () {
    for (final caso in <ResultadoAutenticacion, bool>{
      ResultadoAutenticacion.autorizado: true,
      ResultadoAutenticacion.cancelado: false,
      ResultadoAutenticacion.bloqueado: false,
      ResultadoAutenticacion.error: false,
    }.entries) {
      testWidgets('${caso.key.name} → ${caso.value}', (tester) async {
        bool? obtenido;
        final auth = AutenticadorFalso(caso.key);
        await tester.pumpWidget(_app(
          (c) => confirmarAccionSensible(c, auth, motivo: 'm', textoAlternativo: 'nota.txt'),
          (r) => obtenido = r,
        ));
        await tester.tap(find.text('Eliminar'));
        await tester.pumpAndSettle();
        expect(obtenido, caso.value);
        expect(auth.llamadas, 1);
        if (!caso.value) expect(find.byType(SnackBar), findsOneWidget);
      });
    }

    testWidgets('sin credenciales: alternativa exige escribir el nombre exacto', (tester) async {
      bool? obtenido;
      await tester.pumpWidget(_app(
        (c) => confirmarAccionSensible(c, AutenticadorFalso(ResultadoAutenticacion.sinCredenciales),
            motivo: 'm', textoAlternativo: 'nota.txt'),
        (r) => obtenido = r,
      ));
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(find.text('Confirmación alternativa'), findsOneWidget);
      final confirmar = find.widgetWithText(FilledButton, 'Confirmar');
      expect(tester.widget<FilledButton>(confirmar).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'nota.tx');
      await tester.pump();
      expect(tester.widget<FilledButton>(confirmar).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'nota.txt');
      await tester.pump();
      await tester.tap(confirmar);
      await tester.pumpAndSettle();
      expect(obtenido, isTrue);
    });
  });

  group('Transferencia entre dos gestores', () {
    late Directory dirA;
    late Directory dirB;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      dirA = await Directory.systemTemp.createTemp('p6a_');
      dirB = await Directory.systemTemp.createTemp('p6b_');
    });

    tearDown(() async {
      await dirA.delete(recursive: true);
      await dirB.delete(recursive: true);
    });

    test('envía un JSON, lo guarda en Recibidos y persiste el historial', () async {
      final (ea, eb) = EnlaceMemoria.par(maxTrama: 100);
      final a = TransferenciaController(carpetaPrivada: dirA, enlacePrueba: ea);
      final b = TransferenciaController(carpetaPrivada: dirB, enlacePrueba: eb)..decidir = (_, _) async => true;
      await a.iniciar(RolEnlace.anfitrion);
      await b.iniciar(RolEnlace.cliente);
      final datos = Uint8List.fromList(utf8.encode('{"practica":6}'));
      a.sesion!.encolar(ArchivoSaliente(nombre: '../../datos.json', datos: datos));
      await esperar(() => b.historial.registros.firstOrNull?.estado == EstadoTransferencia.completado);
      final recibido = File('${dirB.path}/Recibidos/datos.json');
      expect(await recibido.readAsBytes(), datos);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('p6_historial_transferencias'), contains('completado'));
      a.dispose();
      b.dispose();
    });

    test('al reiniciar: temporales huérfanos se borran y "en curso" queda fallido', () async {
      final h = HistorialTransferencias()
        ..agregar(RegistroTransferencia(
          id: 'abcd1234',
          direccion: DireccionTransferencia.recibido,
          nombre: 'x.txt',
          tipo: 'txt',
          longitud: 10,
          sha256: 'a' * 64,
          estado: EstadoTransferencia.enCurso,
          creado: DateTime(2026, 11, 28),
          bytesTransferidos: 5,
        ));
      SharedPreferences.setMockInitialValues(<String, Object>{'p6_historial_transferencias': h.serializar()});
      final tmp = Directory('${dirB.path}/.recepcion_tmp')..createSync();
      File('${tmp.path}/abcd1234.part').writeAsStringSync('parcial');
      final c = TransferenciaController(carpetaPrivada: dirB);
      await c.cargar();
      expect(c.temporalesLimpiados, 1);
      expect(c.historial.registros.single.estado, EstadoTransferencia.fallido);
      expect(Directory('${dirB.path}/Recibidos').existsSync(), isFalse);
      c.dispose();
    });
  });

  test('HTML se muestra como texto sin scripts', () {
    expect(textoSeguro('<p>Hola</p><script>alert(1)</script><b>ESCOM</b> &amp; IPN'), 'Hola ESCOM & IPN');
  });
}
