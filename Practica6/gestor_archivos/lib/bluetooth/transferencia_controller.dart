import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:p6_core/p6_core.dart';
import 'package:p6_plataforma/p6_plataforma.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Une el enlace BLE, la sesión de transferencia y el historial persistente.
class TransferenciaController extends ChangeNotifier {
  TransferenciaController({required this.carpetaPrivada, this.enlacePrueba});

  static const _claveHistorial = 'p6_historial_transferencias';

  /// Raíz privada del gestor; los recibidos van a `Recibidos/`.
  final Directory carpetaPrivada;
  final Enlace? enlacePrueba;

  final HistorialTransferencias historial = HistorialTransferencias();
  late final AlmacenDisco almacen = AlmacenDisco(carpetaPrivada);
  Enlace? enlace;
  SesionTransferencia? sesion;
  EstadoEnlace? problema;
  StreamSubscription<EstadoEnlace>? _subEstado;
  Timer? _guardado;
  int temporalesLimpiados = 0;

  /// La interfaz asigna el diálogo de aceptación explícita.
  DecisionOferta? decidir;

  EnlaceBleAnfitrion? get anfitrion => enlace is EnlaceBleAnfitrion ? enlace as EnlaceBleAnfitrion : null;
  EnlaceBleCliente? get cliente => enlace is EnlaceBleCliente ? enlace as EnlaceBleCliente : null;
  EstadoEnlace get estado => enlace?.estado ?? EstadoEnlace.inactivo;

  Future<void> cargar() async {
    final prefs = await SharedPreferences.getInstance();
    historial.restaurar(prefs.getString(_claveHistorial));
    // Temporales de una recepción interrumpida por cierre de la app.
    temporalesLimpiados = await almacen.limpiarTemporales();
    await _guardar();
    notifyListeners();
  }

  Future<void> iniciar(RolEnlace rol) async {
    await detener();
    final nuevo = enlacePrueba ??
        (rol == RolEnlace.anfitrion
            ? EnlaceBleAnfitrion(uuidServicio: UuidsBle.servicioArchivos)
            : EnlaceBleCliente(uuidServicio: UuidsBle.servicioArchivos));
    enlace = nuevo;
    sesion = SesionTransferencia(
      enlace: nuevo,
      almacen: almacen,
      historial: historial,
      decidir: (meta, dispositivo) => decidir?.call(meta, dispositivo) ?? Future<bool>.value(false),
      alCambiar: _alCambiar,
    );
    _subEstado = nuevo.estados.listen((_) => notifyListeners());
    if (enlacePrueba != null) {
      problema = null;
    } else if (nuevo is EnlaceBleAnfitrion) {
      problema = await nuevo.iniciar();
    } else if (nuevo is EnlaceBleCliente) {
      problema = await nuevo.buscar();
    }
    notifyListeners();
  }

  Future<void> conectar(DispositivoEncontrado d) async {
    await cliente?.conectar(d);
    notifyListeners();
  }

  Future<void> detener() async {
    await _subEstado?.cancel();
    _subEstado = null;
    await sesion?.dispose();
    sesion = null;
    if (enlacePrueba == null) await enlace?.cerrar();
    enlace = null;
    problema = null;
    await _guardar();
    notifyListeners();
  }

  void _alCambiar() {
    notifyListeners();
    _guardado?.cancel();
    _guardado = Timer(const Duration(milliseconds: 400), _guardar);
  }

  Future<void> _guardar() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_claveHistorial, historial.serializar());
  }

  void limpiarHistorial() {
    historial.registros.removeWhere((r) => r.estado.terminal);
    _alCambiar();
  }

  bool _desechado = false;

  @override
  void notifyListeners() {
    if (!_desechado) super.notifyListeners();
  }

  @override
  void dispose() {
    _desechado = true;
    _guardado?.cancel();
    unawaited(detener());
    super.dispose();
  }
}
