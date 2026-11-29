import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:p6_core/p6_core.dart';

/// Control del tablero con sensores:
///
/// * **Acelerómetro** (inclinación): mueve el cursor una casilla.
/// * **Giroscopio** (giro rápido de muñeca sobre el eje Z): selecciona la
///   casilla bajo el cursor.
///
/// Las suscripciones sólo existen mientras el control está activo y la app
/// en primer plano.
class ControlMovimiento extends ChangeNotifier with WidgetsBindingObserver {
  ControlMovimiento({
    required this.fabrica,
    required this.tamanoTablero,
    required this.alSeleccionar,
  });

  final FuenteSensor Function(TipoSensor tipo) fabrica;
  int tamanoTablero;
  final void Function(int indice) alSeleccionar;

  final DetectorInclinacion _inclinacion = DetectorInclinacion();
  final DetectorGiro _giro = DetectorGiro();
  MonitorSensor? _acel;
  MonitorSensor? _gir;
  final List<StreamSubscription<LecturaSensor>> _subs = <StreamSubscription<LecturaSensor>>[];

  bool activo = false;
  int cursor = 0;
  String? ultimoGesto;
  bool _pausadoPorJuego = false;

  MonitorSensor? get acelerometro => _acel;
  MonitorSensor? get giroscopio => _gir;

  bool get sinSensores =>
      _acel?.estado == EstadoSensor.noDisponible && _gir?.estado == EstadoSensor.noDisponible;

  String get resumen {
    if (!activo) return 'Control por movimiento apagado';
    final a = _acel?.estado.etiqueta ?? '-';
    final g = _gir?.estado.etiqueta ?? '-';
    final origen = _acel?.fuente.origen == OrigenLectura.simulado ? ' (SIMULADO)' : '';
    return 'Inclinación: $a · Giro: $g$origen';
  }

  void activar() {
    if (activo) return;
    activo = true;
    WidgetsBinding.instance.addObserver(this);
    _acel = MonitorSensor(fabrica(TipoSensor.acelerometro), alCambiar: notifyListeners);
    _gir = MonitorSensor(fabrica(TipoSensor.giroscopio), alCambiar: notifyListeners);
    _suscribir();
    notifyListeners();
  }

  void _suscribir() {
    _acel!.iniciar();
    _gir!.iniciar();
    _subs
      ..add(_acel!.lecturas.listen((l) {
        final d = _inclinacion.procesar(l);
        if (d == null) return;
        cursor = moverCursor(cursor, tamanoTablero, d);
        ultimoGesto = 'Inclinación → ${d.name}';
        notifyListeners();
      }))
      ..add(_gir!.lecturas.listen((l) {
        if (!_giro.procesar(l)) return;
        ultimoGesto = 'Giro: seleccionar casilla ${cursor + 1}';
        alSeleccionar(cursor);
        notifyListeners();
      }));
  }

  Future<void> desactivar() async {
    if (!activo) return;
    activo = false;
    WidgetsBinding.instance.removeObserver(this);
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _acel?.dispose();
    await _gir?.dispose();
    _acel = null;
    _gir = null;
    notifyListeners();
  }

  /// Pausa del juego: se detienen las lecturas aunque la app siga visible.
  Future<void> pausarPorJuego(bool pausado) async {
    if (!activo || pausado == _pausadoPorJuego) return;
    _pausadoPorJuego = pausado;
    if (pausado) {
      await _acel?.pausar();
      await _gir?.pausar();
    } else {
      _acel?.reanudar();
      _gir?.reanudar();
    }
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _acel?.pausar();
      _gir?.pausar();
    } else if (state == AppLifecycleState.resumed && !_pausadoPorJuego) {
      _inclinacion.reiniciar();
      _giro.reiniciar();
      _acel?.reanudar();
      _gir?.reanudar();
    }
  }

  bool _desechado = false;

  @override
  void notifyListeners() {
    if (!_desechado) super.notifyListeners();
  }

  @override
  void dispose() {
    _desechado = true;
    desactivar();
    super.dispose();
  }
}
