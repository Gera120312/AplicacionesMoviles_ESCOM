import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:typed_data';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart' as ble;
import 'package:p6_core/p6_core.dart';

/// Identificador de fabricante 0xFFFF: reservado por Bluetooth SIG para
/// pruebas; transporta el código de sala de 4 caracteres en Android.
const int _idFabricantePruebas = 0xFFFF;
const String _prefijoNombre = 'P6-';

String nuevoCodigoSala() {
  const alfabeto = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(4, (_) => alfabeto[r.nextInt(alfabeto.length)]).join();
}

/// Estado de BLE traducido a un estado de enlace presentable.
EstadoEnlace? _estadoDesdePlataforma(ble.BluetoothLowEnergyState estado) =>
    switch (estado) {
      ble.BluetoothLowEnergyState.poweredOn => null,
      ble.BluetoothLowEnergyState.poweredOff => EstadoEnlace.bluetoothApagado,
      ble.BluetoothLowEnergyState.unauthorized => EstadoEnlace.sinPermiso,
      ble.BluetoothLowEnergyState.unsupported => EstadoEnlace.noDisponible,
      ble.BluetoothLowEnergyState.unknown => null,
    };

/// Pide permiso sólo cuando se va a usar Bluetooth y traduce el resultado.
///
/// Devuelve `null` si BLE está listo o el [EstadoEnlace] que lo impide.
Future<EstadoEnlace?> prepararBluetooth(ble.BluetoothLowEnergyManager gestor) async {
  // El estado inicial puede ser `unknown` durante unos milisegundos.
  for (var i = 0; i < 10 && gestor.state == ble.BluetoothLowEnergyState.unknown; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  if (gestor.state == ble.BluetoothLowEnergyState.unauthorized) {
    try {
      final concedido = await gestor.authorize();
      if (!concedido) return EstadoEnlace.sinPermiso;
    } on UnsupportedError {
      // iOS: el sistema muestra el diálogo al crear el gestor; no hay
      // autorización explícita. Si fue denegado, se queda en unauthorized.
      return EstadoEnlace.sinPermiso;
    } on Object {
      return EstadoEnlace.sinPermiso;
    }
    for (var i = 0; i < 10 && gestor.state == ble.BluetoothLowEnergyState.unauthorized; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
  return _estadoDesdePlataforma(gestor.state);
}

Future<void> abrirAjustesBluetooth(ble.BluetoothLowEnergyManager gestor) async {
  try {
    await gestor.showAppSettings();
  } on Object {
    // No disponible en la plataforma.
  }
}

/// Características GATT de un servicio de la práctica.
({ble.GATTService servicio, ble.GATTCharacteristic rx, ble.GATTCharacteristic tx}) _construirServicio(String uuidServicio) {
  final rx = ble.GATTCharacteristic.mutable(
    uuid: ble.UUID.fromString(UuidsBle.caracteristicaRx),
    properties: const [ble.GATTCharacteristicProperty.write],
    permissions: const [ble.GATTCharacteristicPermission.write],
    descriptors: const [],
  );
  final tx = ble.GATTCharacteristic.mutable(
    uuid: ble.UUID.fromString(UuidsBle.caracteristicaTx),
    properties: const [ble.GATTCharacteristicProperty.notify],
    permissions: const [ble.GATTCharacteristicPermission.read],
    descriptors: const [],
  );
  final servicio = ble.GATTService(
    uuid: ble.UUID.fromString(uuidServicio),
    isPrimary: true,
    includedServices: const [],
    characteristics: [rx, tx],
  );
  return (servicio: servicio, rx: rx, tx: tx);
}

/// Periférico GATT: anuncia el servicio y acepta **una** central.
class EnlaceBleAnfitrion extends EnlaceTramas {
  EnlaceBleAnfitrion({required this.uuidServicio, String? codigoSala, ble.PeripheralManager? gestor})
    : codigoSala = codigoSala ?? nuevoCodigoSala(),
      gestor = gestor ?? ble.PeripheralManager(),
      super(RolEnlace.anfitrion);

  final String uuidServicio;
  final String codigoSala;
  final ble.PeripheralManager gestor;
  final List<StreamSubscription<Object?>> _subs = <StreamSubscription<Object?>>[];
  ble.Central? _central;
  ble.GATTCharacteristic? _tx;
  int _maxTrama = Trama.minimo;
  bool _activo = false;

  @override
  int get maxTrama => _maxTrama;

  /// Inicia el anuncio. Devuelve el problema si BLE no está listo.
  Future<EstadoEnlace?> iniciar() async {
    final problema = await prepararBluetooth(gestor);
    if (problema != null) {
      cambiarEstado(problema);
      return problema;
    }
    _escucharEstado();
    final (:servicio, :rx, :tx) = _construirServicio(uuidServicio);
    _tx = tx;
    _subs
      ..add(gestor.characteristicWriteRequested.listen((e) async {
        if (e.characteristic.uuid != rx.uuid) return;
        final actual = _central;
        if (actual != null && actual.uuid != e.central.uuid) {
          // Sólo un participante por sesión.
          await gestor.respondWriteRequestWithError(e.request, error: ble.GATTError.insufficientAuthorization);
          return;
        }
        await gestor.respondWriteRequest(e.request);
        recibirTrama(e.request.value);
      }))
      ..add(gestor.characteristicNotifyStateChanged.listen((e) async {
        if (e.characteristic.uuid != tx.uuid) return;
        if (e.state) {
          if (_central != null && _central!.uuid != e.central.uuid) return;
          _central = e.central;
          try {
            _maxTrama = max(Trama.minimo, await gestor.getMaximumNotifyLength(e.central));
          } on Object {
            _maxTrama = Trama.minimo;
          }
          nombreRemoto = 'Central ${e.central.uuid.toString().substring(24)}';
          cambiarEstado(EstadoEnlace.conectado);
        } else if (_central?.uuid == e.central.uuid) {
          _perderCentral();
        }
      }))
      ..add(gestor.connectionStateChanged.listen((e) {
        // Sólo Android informa esta transición en el rol periférico.
        if (e.state == ble.ConnectionState.disconnected && _central?.uuid == e.central.uuid) {
          _perderCentral();
        }
      }))
      ..add(gestor.mtuChanged.listen((e) async {
        if (_central?.uuid == e.central.uuid) {
          try {
            _maxTrama = max(Trama.minimo, await gestor.getMaximumNotifyLength(e.central));
          } on Object {
            // Se conserva el valor anterior.
          }
        }
      }));
    try {
      await gestor.removeAllServices();
      await gestor.addService(servicio);
      await _anunciar();
      _activo = true;
      cambiarEstado(EstadoEnlace.anunciando);
      return null;
    } on Object {
      cambiarEstado(EstadoEnlace.error);
      return EstadoEnlace.error;
    }
  }

  Future<void> _anunciar() async {
    final ble.Advertisement anuncio;
    if (Platform.isIOS || Platform.isMacOS) {
      // CoreBluetooth sólo anuncia nombre local y UUIDs de servicio.
      anuncio = ble.Advertisement(
        name: '$_prefijoNombre$codigoSala',
        serviceUUIDs: [ble.UUID.fromString(uuidServicio)],
      );
    } else {
      // En Android `name` renombraría el adaptador del teléfono; el código
      // de sala viaja como dato de fabricante de prueba.
      anuncio = ble.Advertisement(
        serviceUUIDs: [ble.UUID.fromString(uuidServicio)],
        manufacturerSpecificData: [
          ble.ManufacturerSpecificData(id: _idFabricantePruebas, data: Uint8List.fromList(ascii.encode(codigoSala))),
        ],
      );
    }
    await gestor.startAdvertising(anuncio);
  }

  void _escucharEstado() {
    _subs.add(gestor.stateChanged.listen((e) {
      final problema = _estadoDesdePlataforma(e.state);
      if (problema != null) {
        _central = null;
        cambiarEstado(problema);
      } else if (e.state == ble.BluetoothLowEnergyState.poweredOn && !estado.conectado && _activo) {
        unawaited(_anunciar().then((_) => cambiarEstado(EstadoEnlace.anunciando)).catchError((Object _) {}));
      }
    }));
  }

  void _perderCentral() {
    _central = null;
    cambiarEstado(EstadoEnlace.desconectado);
    // Se sigue anunciando para permitir la reconexión del mismo participante.
    if (_activo) cambiarEstado(EstadoEnlace.anunciando);
  }

  /// Desconecta a la central actual (sólo Android lo permite).
  Future<void> expulsar() async {
    final central = _central;
    if (central == null) return;
    try {
      await gestor.disconnect(central);
    } on Object {
      // iOS no permite desconectar desde el periférico.
    }
    _perderCentral();
  }

  @override
  Future<void> enviarTrama(Uint8List trama) async {
    final central = _central;
    final tx = _tx;
    if (central == null || tx == null) throw StateError('Sin central conectada');
    await gestor.notifyCharacteristic(central, tx, value: trama);
  }

  @override
  Future<void> cerrar() async {
    _activo = false;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    try {
      await gestor.stopAdvertising();
      await gestor.removeAllServices();
    } on Object {
      // Bluetooth apagado o servicio ya retirado.
    }
    _central = null;
    cambiarEstado(EstadoEnlace.inactivo);
  }
}

class DispositivoEncontrado {
  DispositivoEncontrado(this.periferico, this.codigoSala, this.nombre, this.rssi);

  final ble.Peripheral periferico;
  final String? codigoSala;
  final String? nombre;
  int rssi;

  String get id => periferico.uuid.toString();
  String get etiqueta => codigoSala != null ? 'Sala $codigoSala' : (nombre ?? 'Dispositivo ${id.substring(24)}');
}

/// Central GATT: busca el servicio, se conecta, se suscribe y escribe.
class EnlaceBleCliente extends EnlaceTramas {
  EnlaceBleCliente({required this.uuidServicio, ble.CentralManager? gestor})
    : gestor = gestor ?? ble.CentralManager(),
      super(RolEnlace.cliente);

  final String uuidServicio;
  final ble.CentralManager gestor;
  final List<StreamSubscription<Object?>> _subs = <StreamSubscription<Object?>>[];
  final Map<String, DispositivoEncontrado> _encontrados = <String, DispositivoEncontrado>{};
  final StreamController<List<DispositivoEncontrado>> _resultados =
      StreamController<List<DispositivoEncontrado>>.broadcast();
  StreamSubscription<ble.DiscoveredEventArgs>? _busqueda;
  Timer? _finBusqueda;
  ble.Peripheral? _periferico;
  ble.GATTCharacteristic? _rx;
  int _maxTrama = Trama.minimo;
  bool _escuchando = false;
  DispositivoEncontrado? ultimo;

  @override
  int get maxTrama => _maxTrama;

  Stream<List<DispositivoEncontrado>> get resultados => _resultados.stream;
  List<DispositivoEncontrado> get encontrados => _encontrados.values.toList();

  void _prepararEscuchas() {
    if (_escuchando) return;
    _escuchando = true;
    _subs
      ..add(gestor.stateChanged.listen((e) {
        final problema = _estadoDesdePlataforma(e.state);
        if (problema != null) {
          _periferico = null;
          cambiarEstado(problema);
        }
      }))
      ..add(gestor.connectionStateChanged.listen((e) {
        if (e.peripheral.uuid == _periferico?.uuid && e.state == ble.ConnectionState.disconnected) {
          _periferico = null;
          cambiarEstado(EstadoEnlace.desconectado);
        }
      }))
      ..add(gestor.characteristicNotified.listen((e) {
        if (e.peripheral.uuid == _periferico?.uuid &&
            e.characteristic.uuid == ble.UUID.fromString(UuidsBle.caracteristicaTx)) {
          recibirTrama(e.value);
        }
      }))
      ..add(gestor.mtuChanged.listen((e) async {
        if (e.peripheral.uuid == _periferico?.uuid) await _actualizarMaximo(e.peripheral);
      }));
  }

  /// Busca durante [duracion] (para ahorrar batería la búsqueda se detiene
  /// sola). Devuelve el problema si BLE no está listo.
  Future<EstadoEnlace?> buscar({Duration duracion = const Duration(seconds: 15)}) async {
    final problema = await prepararBluetooth(gestor);
    if (problema != null) {
      cambiarEstado(problema);
      return problema;
    }
    _prepararEscuchas();
    await detenerBusqueda();
    _encontrados.clear();
    _resultados.add(const []);
    _busqueda = gestor.discovered.listen((e) {
      final id = e.peripheral.uuid.toString();
      String? codigo;
      final nombre = e.advertisement.name;
      if (nombre != null && nombre.startsWith(_prefijoNombre)) {
        codigo = nombre.substring(_prefijoNombre.length);
      }
      for (final m in e.advertisement.manufacturerSpecificData) {
        if (m.id == _idFabricantePruebas && m.data.length == 4) {
          codigo = ascii.decode(m.data, allowInvalid: true);
        }
      }
      final previo = _encontrados[id];
      if (previo != null) {
        previo.rssi = e.rssi;
      } else {
        _encontrados[id] = DispositivoEncontrado(e.peripheral, codigo, nombre, e.rssi);
      }
      if (!_resultados.isClosed) _resultados.add(encontrados);
    });
    try {
      await gestor.startDiscovery(serviceUUIDs: [ble.UUID.fromString(uuidServicio)]);
    } on Object {
      cambiarEstado(EstadoEnlace.error);
      return EstadoEnlace.error;
    }
    cambiarEstado(EstadoEnlace.buscando);
    _finBusqueda = Timer(duracion, detenerBusqueda);
    return null;
  }

  Future<void> detenerBusqueda() async {
    _finBusqueda?.cancel();
    _finBusqueda = null;
    final busqueda = _busqueda;
    _busqueda = null;
    if (busqueda != null) {
      await busqueda.cancel();
      try {
        await gestor.stopDiscovery();
      } on Object {
        // Ya detenida.
      }
      if (estado == EstadoEnlace.buscando) cambiarEstado(EstadoEnlace.inactivo);
    }
  }

  Future<void> conectar(DispositivoEncontrado dispositivo) async {
    final problema = await prepararBluetooth(gestor);
    if (problema != null) {
      cambiarEstado(problema);
      throw StateError(problema.etiqueta);
    }
    _prepararEscuchas();
    await detenerBusqueda();
    ultimo = dispositivo;
    cambiarEstado(EstadoEnlace.conectando);
    final periferico = dispositivo.periferico;
    try {
      await gestor.connect(periferico).timeout(const Duration(seconds: 12));
      _periferico = periferico;
      if (Platform.isAndroid) {
        try {
          await gestor.requestMTU(periferico, mtu: 517);
        } on Object {
          // Se usa el MTU negociado por omisión.
        }
      }
      final servicios = await gestor.discoverGATT(periferico);
      final servicio = servicios.firstWhere(
        (s) => s.uuid == ble.UUID.fromString(uuidServicio),
        orElse: () => throw StateError('El dispositivo no ofrece el servicio esperado'),
      );
      ble.GATTCharacteristic buscarCar(String uuid) => servicio.characteristics.firstWhere(
        (c) => c.uuid == ble.UUID.fromString(uuid),
        orElse: () => throw StateError('Falta la característica $uuid'),
      );
      _rx = buscarCar(UuidsBle.caracteristicaRx);
      final tx = buscarCar(UuidsBle.caracteristicaTx);
      await gestor.setCharacteristicNotifyState(periferico, tx, state: true);
      await _actualizarMaximo(periferico);
      nombreRemoto = dispositivo.etiqueta;
      cambiarEstado(EstadoEnlace.conectado);
    } on Object {
      _periferico = null;
      try {
        await gestor.disconnect(periferico);
      } on Object {
        // Nada que desconectar.
      }
      cambiarEstado(EstadoEnlace.error);
      rethrow;
    }
  }

  /// Intento de reconexión con el último dispositivo.
  Future<bool> reconectar() async {
    final previo = ultimo;
    if (previo == null) return false;
    try {
      await conectar(previo);
      return true;
    } on Object {
      return false;
    }
  }

  Future<void> _actualizarMaximo(ble.Peripheral periferico) async {
    try {
      _maxTrama = max(
        Trama.minimo,
        await gestor.getMaximumWriteLength(periferico, type: ble.GATTCharacteristicWriteType.withResponse),
      );
    } on Object {
      _maxTrama = Trama.minimo;
    }
  }

  @override
  Future<void> enviarTrama(Uint8List trama) async {
    final periferico = _periferico;
    final rx = _rx;
    if (periferico == null || rx == null) throw StateError('Sin conexión');
    // Escritura con respuesta: confirma la entrega de cada trama en el
    // nivel ATT y conserva el orden.
    await gestor.writeCharacteristic(periferico, rx, value: trama, type: ble.GATTCharacteristicWriteType.withResponse);
  }

  Future<void> desconectar() async {
    final periferico = _periferico;
    _periferico = null;
    if (periferico != null) {
      try {
        await gestor.disconnect(periferico);
      } on Object {
        // Ya desconectado.
      }
    }
    cambiarEstado(EstadoEnlace.desconectado);
  }

  @override
  Future<void> cerrar() async {
    await detenerBusqueda();
    await desconectar();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _escuchando = false;
    cambiarEstado(EstadoEnlace.inactivo);
  }
}
