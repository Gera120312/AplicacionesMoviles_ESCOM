import 'dart:async';
import 'dart:typed_data';

import '../protocolo/fragmentacion.dart';
import '../protocolo/mensaje.dart';

enum EstadoEnlace {
  inactivo,
  sinPermiso,
  bluetoothApagado,
  noDisponible,
  anunciando,
  buscando,
  conectando,
  conectado,
  desconectado,
  error,
}

extension EstadoEnlaceTexto on EstadoEnlace {
  String get etiqueta => switch (this) {
    EstadoEnlace.inactivo => 'Inactivo',
    EstadoEnlace.sinPermiso => 'Permiso de Bluetooth denegado',
    EstadoEnlace.bluetoothApagado => 'Bluetooth apagado',
    EstadoEnlace.noDisponible => 'Bluetooth LE no disponible',
    EstadoEnlace.anunciando => 'Esperando conexión (anunciando)',
    EstadoEnlace.buscando => 'Buscando dispositivos',
    EstadoEnlace.conectando => 'Conectando',
    EstadoEnlace.conectado => 'Conectado',
    EstadoEnlace.desconectado => 'Desconectado',
    EstadoEnlace.error => 'Error de enlace',
  };

  bool get conectado => this == EstadoEnlace.conectado;
}

/// Rol del dispositivo en el enlace BLE.
///
/// * [anfitrion]: periférico GATT; anuncia el servicio y acepta conexiones.
/// * [cliente]: central GATT; busca, se conecta y se suscribe.
enum RolEnlace { anfitrion, cliente }

/// Interfaz de transporte usada por el juego, la transferencia y la consulta
/// web. La lógica no conoce BLE: en pruebas se usa [EnlaceMemoria].
abstract class Enlace {
  RolEnlace get rol;
  EstadoEnlace get estado;
  Stream<EstadoEnlace> get estados;
  Stream<Mensaje> get mensajes;

  /// Errores de protocolo recibidos (trama o mensaje inválido).
  Stream<ProtocoloException> get erroresProtocolo;

  /// Nombre del otro extremo, si se conoce.
  String? get nombreRemoto;

  Future<void> enviar(Mensaje mensaje);
  Future<void> cerrar();
}

/// Implementación base que resuelve fragmentación, reensamblado, cola de
/// envío y decodificación. Los adaptadores sólo mueven tramas.
abstract class EnlaceTramas implements Enlace {
  EnlaceTramas(this.rol);

  @override
  final RolEnlace rol;
  final Fragmentador _fragmentador = Fragmentador();
  final Reensamblador _reensamblador = Reensamblador();
  final StreamController<Mensaje> _mensajes =
      StreamController<Mensaje>.broadcast();
  final StreamController<EstadoEnlace> _estados =
      StreamController<EstadoEnlace>.broadcast();
  final StreamController<ProtocoloException> _errores =
      StreamController<ProtocoloException>.broadcast();
  EstadoEnlace _estado = EstadoEnlace.inactivo;
  Future<void> _cola = Future<void>.value();

  @override
  String? nombreRemoto;

  /// Bytes máximos por trama según lo negociado con el otro extremo.
  int get maxTrama;

  /// Tiempo máximo para que el transporte confirme una trama.
  Duration tiempoMaximoTrama = const Duration(seconds: 10);

  /// Envía una trama ya construida.
  Future<void> enviarTrama(Uint8List trama);

  @override
  EstadoEnlace get estado => _estado;
  @override
  Stream<EstadoEnlace> get estados => _estados.stream;
  @override
  Stream<Mensaje> get mensajes => _mensajes.stream;
  @override
  Stream<ProtocoloException> get erroresProtocolo => _errores.stream;

  int get tramasDescartadas => _reensamblador.descartadas;

  void cambiarEstado(EstadoEnlace nuevo) {
    if (nuevo == _estado) return;
    _estado = nuevo;
    if (nuevo != EstadoEnlace.conectado) _reensamblador.reiniciar();
    if (!_estados.isClosed) _estados.add(nuevo);
  }

  /// Debe llamarse con cada trama recibida del transporte.
  void recibirTrama(List<int> trama) {
    final completo = _reensamblador.agregar(trama);
    if (completo == null) return;
    try {
      final mensaje = Mensaje.decodificar(completo);
      if (!_mensajes.isClosed) _mensajes.add(mensaje);
    } on ProtocoloException catch (error) {
      if (!_errores.isClosed) _errores.add(error);
    }
  }

  @override
  Future<void> enviar(Mensaje mensaje) {
    final bytes = mensaje.codificar();
    // Serializa los envíos para que las tramas de mensajes distintos no se
    // intercalen en transportes que no garantizan orden entre escrituras.
    final envio = _cola.then((_) async {
      if (!_estado.conectado) {
        throw StateError('El enlace no está conectado');
      }
      for (final trama in _fragmentador.fragmentar(bytes, maxTrama)) {
        if (!_estado.conectado) throw StateError('Conexión perdida');
        try {
          // Una escritura BLE puede no regresar nunca si el enlace se cae a
          // mitad; el límite evita que la cola de envío quede bloqueada.
          await enviarTrama(trama).timeout(tiempoMaximoTrama);
        } on TimeoutException {
          throw StateError('Tiempo de escritura agotado');
        }
      }
    });
    _cola = envio.catchError((Object _) {});
    return envio;
  }

  Future<void> cerrarFlujos() async {
    await _mensajes.close();
    await _estados.close();
    await _errores.close();
  }
}

/// Enlace en memoria para pruebas automatizadas. Permite simular pérdida de
/// conexión, duplicados y un tamaño de trama pequeño.
class EnlaceMemoria extends EnlaceTramas {
  EnlaceMemoria._(super.rol, this.maxTrama);

  @override
  final int maxTrama;
  EnlaceMemoria? _par;

  /// Si es `true`, cada trama se entrega dos veces (prueba de duplicados a
  /// nivel transporte; el reensamblador debe descartarlas).
  bool duplicarTramas = false;

  /// Cuenta de tramas enviadas por este extremo.
  int tramasEnviadas = 0;

  /// Si es `true`, las escrituras nunca se confirman (como una escritura BLE
  /// pendiente cuando el enlace se cae).
  bool colgarEscrituras = false;

  /// Error que lanzará cada escritura (simula fallos del plugin).
  Object? errorEnEscritura;

  /// Mensajes de aplicación duplicados intencionalmente.
  Future<void> enviarDuplicado(Mensaje mensaje) async {
    await enviar(mensaje);
    await enviar(mensaje);
  }

  static (EnlaceMemoria, EnlaceMemoria) par({int maxTrama = 40}) {
    final anfitrion = EnlaceMemoria._(RolEnlace.anfitrion, maxTrama);
    final cliente = EnlaceMemoria._(RolEnlace.cliente, maxTrama);
    anfitrion._par = cliente;
    cliente._par = anfitrion;
    anfitrion.nombreRemoto = 'cliente-memoria';
    cliente.nombreRemoto = 'anfitrion-memoria';
    anfitrion.cambiarEstado(EstadoEnlace.conectado);
    cliente.cambiarEstado(EstadoEnlace.conectado);
    return (anfitrion, cliente);
  }

  @override
  Future<void> enviarTrama(Uint8List trama) async {
    final par = _par;
    if (par == null || !par.estado.conectado) {
      throw StateError('Sin conexión');
    }
    if (colgarEscrituras) return Completer<void>().future;
    final error = errorEnEscritura;
    if (error != null) throw error;
    tramasEnviadas++;
    // Entrega asíncrona, como un transporte real.
    await Future<void>.delayed(Duration.zero);
    par.recibirTrama(trama);
    if (duplicarTramas) par.recibirTrama(trama);
  }

  /// Simula la pérdida del enlace en ambos extremos.
  void desconectar() {
    cambiarEstado(EstadoEnlace.desconectado);
    _par?.cambiarEstado(EstadoEnlace.desconectado);
  }

  /// Simula la reconexión.
  void reconectar() {
    cambiarEstado(EstadoEnlace.conectado);
    _par?.cambiarEstado(EstadoEnlace.conectado);
  }

  @override
  Future<void> cerrar() async {
    desconectar();
    await cerrarFlujos();
  }
}
