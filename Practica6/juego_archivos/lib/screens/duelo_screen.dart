import 'dart:async';

import 'package:flutter/material.dart';
import 'package:p6_core/p6_core.dart';
import 'package:p6_plataforma/p6_plataforma.dart';

import '../controllers/app_settings.dart';
import '../controllers/control_movimiento.dart';
import '../duelo/duelo_logica.dart';
import '../duelo/sesion_duelo.dart';
import '../models/game_models.dart';
import '../services/game_generator.dart';

class DueloScreen extends StatefulWidget {
  const DueloScreen({
    required this.rol,
    required this.nombre,
    required this.dificultad,
    required this.settings,
    required this.almacen,
    this.reanudar,
    this.enlacePrueba,
    super.key,
  });

  final RolEnlace rol;
  final String nombre;
  final Difficulty dificultad;
  final AppSettings settings;
  final AlmacenDuelo almacen;
  final PartidaGuardada? reanudar;

  /// Pruebas de widget: enlace ya conectado (EnlaceMemoria).
  final Enlace? enlacePrueba;

  @override
  State<DueloScreen> createState() => _DueloScreenState();
}

class _DueloScreenState extends State<DueloScreen> {
  late final Enlace enlace;
  late final SesionDuelo sesion;
  ControlMovimiento? movimiento;
  final List<int> seleccion = <int>[];
  StreamSubscription<EstadoEnlace>? _subEstado;
  EstadoEnlace? problema;
  bool reconectando = false;
  int intentosReconexion = 0;

  EnlaceBleAnfitrion? get anfitrion => enlace is EnlaceBleAnfitrion ? enlace as EnlaceBleAnfitrion : null;
  EnlaceBleCliente? get cliente => enlace is EnlaceBleCliente ? enlace as EnlaceBleCliente : null;

  @override
  void initState() {
    super.initState();
    enlace = widget.enlacePrueba ??
        (widget.rol == RolEnlace.anfitrion
            ? EnlaceBleAnfitrion(uuidServicio: UuidsBle.servicioJuego)
            : EnlaceBleCliente(uuidServicio: UuidsBle.servicioJuego));
    sesion = SesionDuelo(
      enlace: enlace,
      almacen: widget.almacen,
      nombreLocal: widget.nombre,
      dificultad: widget.dificultad,
      reanudar: widget.reanudar,
      decidirInvitado: _confirmarInvitado,
    )..addListener(_alCambiarSesion);
    _subEstado = enlace.estados.listen(_alEstadoEnlace);
    WidgetsBinding.instance.addPostFrameCallback((_) => _arrancar());
  }

  Future<void> _arrancar() async {
    if (widget.enlacePrueba != null) {
      if (widget.rol == RolEnlace.cliente) await sesion.solicitarUnion();
      return;
    }
    final p = widget.rol == RolEnlace.anfitrion ? await anfitrion!.iniciar() : await cliente!.buscar();
    if (mounted) setState(() => problema = p);
  }

  void _alCambiarSesion() {
    final tablero = sesion.estado?.tablero;
    if (tablero != null) movimiento?.tamanoTablero = tablero.size;
    if (!sesion.esMiTurno) seleccion.clear();
    if (mounted) setState(() {});
  }

  /// Reconexión automática del invitado: hasta 3 intentos con espera
  /// creciente. El anfitrión sigue anunciando para aceptar el regreso.
  Future<void> _alEstadoEnlace(EstadoEnlace estado) async {
    if (!mounted) return;
    setState(() {});
    final c = cliente;
    final e = sesion.estado;
    if (c == null || estado != EstadoEnlace.desconectado || e == null || e.terminada || reconectando) return;
    reconectando = true;
    while (mounted && intentosReconexion < 3 && !c.estado.conectado) {
      intentosReconexion++;
      setState(() {});
      await Future<void>.delayed(Duration(seconds: 2 * intentosReconexion));
      if (!mounted || sesion.estado?.terminada == true) break;
      if (await c.reconectar()) break;
    }
    reconectando = false;
    if (c.estado.conectado) intentosReconexion = 0;
    if (mounted) setState(() {});
  }

  Future<bool> _confirmarInvitado(String nombre) async {
    if (!mounted) return false;
    final r = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Solicitud para unirse'),
        content: Text('“$nombre” quiere jugar contigo. Serás el anfitrión y tendrás el primer turno.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Rechazar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Aceptar')),
        ],
      ),
    );
    return r ?? false;
  }

  @override
  void dispose() {
    _subEstado?.cancel();
    movimiento?.dispose();
    sesion
      ..removeListener(_alCambiarSesion)
      ..dispose();
    if (widget.enlacePrueba == null) enlace.cerrar();
    super.dispose();
  }

  void _tocar(int indice) {
    final e = sesion.estado;
    if (e == null || !sesion.esMiTurno) return;
    final t = e.tablero;
    setState(() {
      if (seleccion.isNotEmpty && seleccion.last == indice) {
        seleccion.removeLast();
      } else if (!seleccion.contains(indice) &&
          !t.tiles[indice].blocked &&
          seleccion.length < 4 &&
          (seleccion.isEmpty || GameGenerator.adjacent(seleccion.last, t.size).contains(indice))) {
        seleccion.add(indice);
      }
    });
  }

  Future<void> _enviar() async {
    final ruta = List<int>.of(seleccion);
    seleccion.clear();
    await sesion.jugar(ruta);
  }

  Future<bool> _confirmarSalida() async {
    final e = sesion.estado;
    if (e == null || e.terminada) return true;
    final salir = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Salir de la partida?'),
        content: const Text('Se avisará al otro jugador y la partida terminará como abandonada.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Seguir jugando')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Salir')),
        ],
      ),
    );
    if (salir == true) await sesion.salir();
    return salir ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final e = sesion.estado;
    return PopScope(
      canPop: e == null || e.terminada,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _confirmarSalida()) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.rol == RolEnlace.anfitrion ? 'Duelo · Anfitrión' : 'Duelo · Invitado'),
          actions: <Widget>[
            if (e != null && !e.terminada)
              IconButton(
                isSelected: movimiento?.activo ?? false,
                tooltip: 'Control por movimiento',
                icon: const Icon(Icons.screen_rotation_outlined),
                selectedIcon: const Icon(Icons.screen_rotation),
                onPressed: _alternarMovimiento,
              ),
            PopupMenuButton<String>(
              tooltip: 'Pruebas',
              onSelected: (v) async {
                if (v == 'dup') await sesion.reenviarUltimaJugada();
                if (v == 'desc') {
                  final a = anfitrion;
                  if (a != null) await a.expulsar();
                  await cliente?.desconectar();
                }
              },
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                if (widget.rol == RolEnlace.cliente)
                  const PopupMenuItem(value: 'dup', child: Text('Reenviar última jugada (duplicado)')),
                const PopupMenuItem(value: 'desc', child: Text('Forzar desconexión')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Align(
                alignment: Alignment.centerLeft,
                child: IndicadorEnlace(estado: enlace.estado, rol: enlace.rol, remoto: enlace.nombreRemoto),
              ),
              if (problema != null) _problema(context, problema!),
              if (reconectando) Text('Intentando reconectar ($intentosReconexion/3)…'),
              if (!reconectando && intentosReconexion >= 3 && !enlace.estado.conectado)
                _botonReconectar(),
              if (sesion.aviso != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Card(
                      child: Padding(padding: const EdgeInsets.all(12), child: Text(sesion.aviso!)),
                    ),
                  ),
                ),
              if (e == null) ..._preparacion(context) else ..._partida(context, e),
            ],
          ),
        ),
      ),
    );
  }

  Widget _botonReconectar() => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: FilledButton.icon(
      onPressed: () async {
        intentosReconexion = 0;
        await cliente?.reconectar();
        if (mounted) setState(() {});
      },
      icon: const Icon(Icons.refresh),
      label: const Text('Reintentar conexión'),
    ),
  );

  Widget _problema(BuildContext context, EstadoEnlace p) {
    final gestor = anfitrion?.gestor ?? cliente?.gestor;
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(switch (p) {
              EstadoEnlace.sinPermiso => 'Sin permiso de Bluetooth. La partida no puede iniciar; puedes concederlo en Ajustes.',
              EstadoEnlace.bluetoothApagado => 'Bluetooth está apagado. Enciéndelo y vuelve a intentar.',
              EstadoEnlace.noDisponible => 'Este dispositivo no admite Bluetooth LE en el rol requerido.',
              _ => 'No se pudo iniciar Bluetooth.',
            }),
            Wrap(
              spacing: 8,
              children: <Widget>[
                TextButton(onPressed: _arrancar, child: const Text('Reintentar')),
                if (p == EstadoEnlace.sinPermiso && gestor != null)
                  TextButton(onPressed: () => abrirAjustesBluetooth(gestor), child: const Text('Abrir ajustes')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _preparacion(BuildContext context) {
    final a = anfitrion;
    if (widget.rol == RolEnlace.anfitrion) {
      return <Widget>[
        const SizedBox(height: 24),
        if (a != null && problema == null) ...<Widget>[
          Text('Sala ${a.codigoSala}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.displaySmall),
          const SizedBox(height: 8),
          const Text('Pide al invitado que busque esta sala. Esperando solicitud…', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          const Center(child: CircularProgressIndicator()),
        ],
        if (sesion.esperandoDecision) const Text('Solicitud recibida; decide en el diálogo.'),
      ];
    }
    final c = cliente;
    if (c == null) return const <Widget>[Text('Esperando aceptación del anfitrión…')];
    return <Widget>[
      Row(
        children: <Widget>[
          Expanded(child: Text('Salas encontradas', style: Theme.of(context).textTheme.titleMedium)),
          TextButton.icon(
            onPressed: c.estado == EstadoEnlace.buscando ? c.detenerBusqueda : _arrancar,
            icon: Icon(c.estado == EstadoEnlace.buscando ? Icons.stop : Icons.search),
            label: Text(c.estado == EstadoEnlace.buscando ? 'Detener' : 'Buscar'),
          ),
        ],
      ),
      StreamBuilder<List<DispositivoEncontrado>>(
        stream: c.resultados,
        initialData: c.encontrados,
        builder: (context, snap) {
          final lista = snap.data ?? const <DispositivoEncontrado>[];
          if (lista.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                c.estado == EstadoEnlace.buscando ? 'Buscando salas cercanas…' : 'Sin resultados. Pulsa Buscar.',
              ),
            );
          }
          return Column(
            children: <Widget>[
              for (final d in lista)
                ListTile(
                  leading: const Icon(Icons.sports_esports),
                  title: Text(d.etiqueta),
                  subtitle: Text('Señal ${d.rssi} dBm'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _unirse(d),
                ),
            ],
          );
        },
      ),
      if (enlace.estado.conectado && !sesion.rechazado) const Text('Solicitud enviada. Esperando aceptación…'),
      if (sesion.rechazado)
        TextButton(onPressed: sesion.solicitarUnion, child: const Text('Volver a solicitar')),
    ];
  }

  Future<void> _unirse(DispositivoEncontrado d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Unirse a la partida'),
        content: Text('¿Conectar con ${d.etiqueta} y solicitar unirte?'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Conectar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await cliente!.conectar(d);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo conectar: $error')));
      }
    }
  }

  void _alternarMovimiento() {
    final m = movimiento;
    if (m != null && m.activo) {
      m.desactivar();
    } else {
      movimiento ??= ControlMovimiento(
        fabrica: widget.settings.fuenteSensor,
        tamanoTablero: sesion.estado?.tablero.size ?? 4,
        alSeleccionar: _tocar,
      )..addListener(() {
          if (mounted) setState(() {});
        });
      movimiento!.activar();
    }
    setState(() {});
  }

  List<Widget> _partida(BuildContext context, EstadoDuelo e) {
    final t = e.tablero;
    final suma = seleccion.fold<int>(0, (s, i) => s + t.tiles[i].value);
    final yo = sesion.jugadorLocal;
    final esquema = Theme.of(context).colorScheme;
    return <Widget>[
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  for (final j in <int>[jugadorAnfitrion, jugadorInvitado])
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: e.turno == j && !e.terminada ? esquema.primaryContainer : null,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: <Widget>[
                            Text('${e.nombres[j]}${j == yo ? ' (tú)' : ''}', overflow: TextOverflow.ellipsis),
                            Text('${e.puntos[j]} pts', style: Theme.of(context).textTheme.titleLarge),
                            Text(j == jugadorAnfitrion ? 'Anfitrión' : 'Invitado', style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text('Ronda ${e.ronda}/${e.rondasTotales} · Objetivo ${t.target} · Fallos ${e.fallosRonda}/$maxFallosRonda'),
              Semantics(
                liveRegion: true,
                child: Text(
                  e.terminada
                      ? 'Partida terminada'
                      : sesion.esperandoConfirmacion
                      ? 'Enviando jugada…'
                      : sesion.esMiTurno
                      ? 'Tu turno · suma $suma'
                      : 'Turno de ${e.nombres[e.turno]}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text('Partida ${e.idPartida.substring(0, 6)} · versión ${e.version} · duplicados ignorados ${sesion.duplicadosIgnorados}',
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
      if (movimiento?.activo ?? false)
        Text(movimiento!.resumen, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: t.tiles.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: t.size,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
            ),
            itemBuilder: (context, i) {
              final tile = t.tiles[i];
              final sel = seleccion.contains(i);
              final ultima = e.ultimaRuta.contains(i) && seleccion.isEmpty;
              final cursor = (movimiento?.activo ?? false) && movimiento!.cursor == i;
              return Semantics(
                button: true,
                label: tile.blocked ? 'Casilla bloqueada' : 'Casilla ${i + 1}, valor ${tile.value}${sel ? ', seleccionada' : ''}',
                child: InkWell(
                  onTap: tile.blocked ? null : () => _tocar(i),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tile.blocked
                          ? Colors.grey.shade700
                          : sel
                          ? esquema.primary
                          : ultima
                          ? esquema.tertiaryContainer
                          : esquema.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: cursor ? Colors.orange.shade700 : Colors.transparent, width: 4),
                    ),
                    child: tile.blocked
                        ? const Icon(Icons.block, color: Colors.white)
                        : Text(
                            '${tile.value}',
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: sel ? esquema.onPrimary : null,
                            ),
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (!e.terminada)
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: <Widget>[
            FilledButton.icon(
              onPressed: sesion.esMiTurno && seleccion.length >= 2 && enlace.estado.conectado ? _enviar : null,
              icon: const Icon(Icons.send),
              label: const Text('Enviar ruta'),
            ),
            OutlinedButton(
              onPressed: seleccion.isEmpty ? null : () => setState(seleccion.removeLast),
              child: const Text('Deshacer'),
            ),
            OutlinedButton(
              onPressed: seleccion.isEmpty ? null : () => setState(seleccion.clear),
              child: const Text('Limpiar'),
            ),
          ],
        )
      else
        _resultado(context, e),
    ];
  }

  Widget _resultado(BuildContext context, EstadoDuelo e) {
    final g = e.ganador;
    final texto = e.fase == FaseDuelo.abandonada
        ? 'Partida abandonada: ${e.motivoFin ?? ''}'
        : g == null
        ? 'Empate ${e.puntos[0]}-${e.puntos[1]}'
        : g == sesion.jugadorLocal
        ? '¡Ganaste! ${e.puntos[g]} puntos'
        : 'Ganó ${e.nombres[g]} con ${e.puntos[g]} puntos';
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: <Widget>[
            Text(texto, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Volver')),
          ],
        ),
      ),
    );
  }
}
