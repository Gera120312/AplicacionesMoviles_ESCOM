import 'package:flutter/material.dart';
import 'package:p6_core/p6_core.dart';

import '../controllers/app_settings.dart';
import '../duelo/almacen_duelo_prefs.dart';
import '../duelo/duelo_logica.dart';
import '../duelo/sesion_duelo.dart';
import '../models/game_models.dart';
import 'duelo_screen.dart';

/// Elección de rol: el **anfitrión** inicia la partida y anuncia una sala; el
/// **invitado** busca salas y solicita unirse. El anfitrión acepta o rechaza.
class DueloLobbyScreen extends StatefulWidget {
  const DueloLobbyScreen({required this.settings, super.key});

  final AppSettings settings;

  @override
  State<DueloLobbyScreen> createState() => _DueloLobbyScreenState();
}

class _DueloLobbyScreenState extends State<DueloLobbyScreen> {
  final AlmacenDuelo almacen = AlmacenDueloPrefs();
  final TextEditingController nombre = TextEditingController(text: 'Jugador');
  Difficulty dificultad = Difficulty.basic;
  PartidaGuardada? pendiente;
  bool cargando = true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final p = await PartidaGuardada.cargar(almacen);
    if (!mounted) return;
    setState(() {
      pendiente = p;
      cargando = false;
    });
  }

  @override
  void dispose() {
    nombre.dispose();
    super.dispose();
  }

  void _abrir(RolEnlace rol, {PartidaGuardada? reanudar}) {
    final alias = nombre.text.trim().isEmpty ? 'Jugador' : nombre.text.trim();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DueloScreen(
          rol: rol,
          nombre: alias.length > 20 ? alias.substring(0, 20) : alias,
          dificultad: dificultad,
          settings: widget.settings,
          almacen: almacen,
          reanudar: reanudar,
        ),
      ),
    ).then((_) => _cargar());
  }

  @override
  Widget build(BuildContext context) {
    final p = pendiente;
    return Scaffold(
      appBar: AppBar(title: const Text('Duelo por Bluetooth')),
      body: cargando
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                if (p != null)
                  Card(
                    color: Theme.of(context).colorScheme.tertiaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('Partida pendiente', style: Theme.of(context).textTheme.titleMedium),
                          Text(
                            '${p.estado.nombres[0]} vs ${p.estado.nombres[1]} · ronda '
                            '${p.estado.ronda}/${p.estado.rondasTotales} · '
                            '${p.estado.puntos[0]}-${p.estado.puntos[1]} · eras '
                            '${p.rol == RolEnlace.anfitrion ? 'anfitrión' : 'invitado'}',
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: <Widget>[
                              FilledButton.icon(
                                onPressed: () => _abrir(p.rol, reanudar: p),
                                icon: const Icon(Icons.restore),
                                label: const Text('Reanudar'),
                              ),
                              OutlinedButton(
                                onPressed: () async {
                                  await almacen.guardar(null);
                                  await _cargar();
                                },
                                child: const Text('Descartar'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: nombre,
                  maxLength: 20,
                  decoration: const InputDecoration(
                    labelText: 'Tu alias en la partida',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Text('Anfitrión', style: Theme.of(context).textTheme.titleLarge),
                const Text(
                  'Inicia la partida, anuncia una sala Bluetooth LE (periférico GATT), '
                  'acepta al invitado y tiene el primer turno. Valida todas las jugadas.',
                ),
                const SizedBox(height: 8),
                SegmentedButton<Difficulty>(
                  segments: const <ButtonSegment<Difficulty>>[
                    ButtonSegment(value: Difficulty.basic, label: Text('Básico 4×4')),
                    ButtonSegment(value: Difficulty.advanced, label: Text('Avanzado 5×5')),
                  ],
                  selected: <Difficulty>{dificultad},
                  onSelectionChanged: (s) => setState(() => dificultad = s.first),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => _abrir(RolEnlace.anfitrion),
                  icon: const Icon(Icons.wifi_tethering),
                  label: const Text('Crear partida (anfitrión)'),
                ),
                const Divider(height: 32),
                Text('Invitado', style: Theme.of(context).textTheme.titleLarge),
                const Text(
                  'Busca salas cercanas (central GATT), solicita unirse y espera la '
                  'aceptación del anfitrión.',
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: () => _abrir(RolEnlace.cliente),
                  icon: const Icon(Icons.bluetooth_searching),
                  label: const Text('Buscar partida (invitado)'),
                ),
                const SizedBox(height: 24),
                Text(
                  'Funciona sólo con Bluetooth LE: no usa Wi-Fi, Internet ni Firebase. '
                  'Rondas por partida: 6. Fallos por ronda antes de pasar: $maxFallosRonda.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
    );
  }
}
