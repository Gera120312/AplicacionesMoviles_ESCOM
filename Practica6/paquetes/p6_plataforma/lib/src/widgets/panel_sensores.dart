import 'package:flutter/material.dart';
import 'package:p6_core/p6_core.dart';

import '../sensores/fuentes_fisicas.dart';

String _hora(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
    '${t.second.toString().padLeft(2, '0')}.${t.millisecond.toString().padLeft(3, '0')}';

/// Pantalla de diagnóstico: valor, unidad, instante, estado y origen de cada
/// sensor, con bitácora de pausa/reanudación.
class PantallaSensores extends StatefulWidget {
  const PantallaSensores({this.fabricaFuente, super.key});

  /// Permite inyectar fuentes (pruebas de widget).
  final FuenteSensor Function(TipoSensor tipo, bool simulado)? fabricaFuente;

  @override
  State<PantallaSensores> createState() => _PantallaSensoresState();
}

class _PantallaSensoresState extends State<PantallaSensores> with WidgetsBindingObserver {
  bool _simulado = false;
  late List<MonitorSensor> _monitores;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _crear();
  }

  void _crear() {
    FuenteSensor fabrica(TipoSensor t) =>
        widget.fabricaFuente?.call(t, _simulado) ?? (_simulado ? FuenteSimulada(t) : fuenteFisica(t));
    _monitores = [
      for (final tipo in TipoSensor.values)
        MonitorSensor(fabrica(tipo), alCambiar: () {
          if (mounted) setState(() {});
        })..iniciar(),
    ];
  }

  Future<void> _cambiarModo(bool simulado) async {
    for (final m in _monitores) {
      await m.dispose();
    }
    setState(() {
      _simulado = simulado;
      _crear();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    for (final m in _monitores) {
      if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
        m.pausar();
      } else if (state == AppLifecycleState.resumed) {
        m.reanudar();
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final m in _monitores) {
      m.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bitacora = [for (final m in _monitores) ...m.bitacora.map((e) => (m.fuente.tipo, e))]
      ..sort((a, b) => b.$2.instante.compareTo(a.$2.instante));
    return Scaffold(
      appBar: AppBar(title: const Text('Sensores')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('Modo simulado'),
            subtitle: const Text('Para pruebas; las lecturas se marcan como SIMULADAS'),
            value: _simulado,
            onChanged: _cambiarModo,
          ),
          const SizedBox(height: 8),
          for (final m in _monitores) ...[_TarjetaSensor(monitor: m), const SizedBox(height: 12)],
          Text('Frecuencia: 10 Hz (100 ms). Las suscripciones se cancelan al salir de esta pantalla '
              'o al pasar la app a segundo plano.', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 16),
          Text('Bitácora de ciclo de vida', style: Theme.of(context).textTheme.titleMedium),
          if (bitacora.isEmpty) const Text('Sin eventos'),
          for (final (tipo, e) in bitacora.take(20))
            ListTile(
              dense: true,
              leading: const Icon(Icons.history),
              title: Text('${tipo.nombre}: ${e.descripcion}'),
              subtitle: Text(_hora(e.instante)),
            ),
        ],
      ),
    );
  }
}

class _TarjetaSensor extends StatelessWidget {
  const _TarjetaSensor({required this.monitor});

  final MonitorSensor monitor;

  @override
  Widget build(BuildContext context) {
    final l = monitor.ultima;
    final tipo = monitor.fuente.tipo;
    final simulado = monitor.fuente.origen == OrigenLectura.simulado;
    final esquema = Theme.of(context).colorScheme;
    final ausente = monitor.estado == EstadoSensor.noDisponible;
    String v(double x) => x.toStringAsFixed(2).padLeft(7);
    return Card(
      color: ausente ? esquema.errorContainer : esquema.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Semantics(
          container: true,
          label: '${tipo.nombre}. Estado: ${monitor.estado.etiqueta}. '
              '${l == null ? 'Sin lectura' : 'x ${l.x.toStringAsFixed(1)}, y ${l.y.toStringAsFixed(1)}, z ${l.z.toStringAsFixed(1)} ${tipo.unidad}'}'
              '${simulado ? '. Simulado' : ''}',
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(tipo == TipoSensor.acelerometro ? Icons.open_with : Icons.threesixty),
                    const SizedBox(width: 8),
                    Expanded(child: Text(tipo.nombre, style: Theme.of(context).textTheme.titleMedium)),
                    Chip(
                      label: Text(simulado ? 'SIMULADO' : 'FÍSICO'),
                      backgroundColor: simulado ? Colors.amber.shade200 : Colors.green.shade100,
                      labelStyle: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                Text('Estado: ${monitor.estado.etiqueta}'),
                if (ausente) Text(monitor.detalleError ?? 'El dispositivo no tiene este sensor'),
                if (l != null) ...[
                  const SizedBox(height: 8),
                  Text('x ${v(l.x)}   y ${v(l.y)}   z ${v(l.z)}  ${tipo.unidad}',
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 16)),
                  Text('|v| = ${l.magnitud.toStringAsFixed(2)} ${tipo.unidad}'),
                  Text('Instante: ${_hora(l.instante)}'),
                ],
                Text('Lecturas: ${monitor.lecturasRecibidas} · descartadas: ${monitor.lecturasDescartadas}',
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
