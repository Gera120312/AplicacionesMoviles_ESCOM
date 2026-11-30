import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../app_controller.dart';
import 'bandeja_screen.dart' show formatoFecha;
import 'envio.dart';

/// Panel de envío: el administrador elige uno, varios o todos los usuarios autorizados y
/// redacta título y cuerpo. El backend verifica identidad y rol antes de enviar.
class EnvioTab extends StatefulWidget {
  const EnvioTab({super.key, required this.controller});

  final AppController controller;

  @override
  State<EnvioTab> createState() => _EnvioTabState();
}

class _EnvioTabState extends State<EnvioTab> {
  final _titulo = TextEditingController();
  final _cuerpo = TextEditingController();
  BorradorEnvio _borrador = BorradorEnvio();
  late Future<List<Destinatario>> _destinatarios;
  bool _enviando = false;
  String? _error;
  Map<String, dynamic>? _resultado;

  ApiClient get _api => widget.controller.api;

  @override
  void initState() {
    super.initState();
    _destinatarios = _cargar();
  }

  @override
  void dispose() {
    _titulo.dispose();
    _cuerpo.dispose();
    super.dispose();
  }

  Future<List<Destinatario>> _cargar() async {
    final data = await _api.request('GET', '/admin/recipients');
    final lista = data is Map && data['recipients'] is List ? data['recipients'] as List : const [];
    return lista.whereType<Map<String, dynamic>>().map(Destinatario.desdeJson).toList()
      ..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
  }

  void _cambio(void Function(BorradorEnvio b) f) => setState(() {
        _borrador.cambiar(f);
        _resultado = null;
        _error = null;
      });

  /// Envía (o reintenta) con el ID actual del borrador. Si falla la red, el mismo botón
  /// reintenta con el mismo ID y el backend no duplica los mensajes ya aceptados.
  Future<void> _enviar() async {
    final error = _borrador.validar();
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await _api.request('POST', '/admin/notifications', body: _borrador.aJson());
      setState(() => _resultado = r is Map<String, dynamic> ? r : null);
    } on ApiException catch (e) {
      setState(() => _error = '${e.message}${e.isRetryable ? ' · Puedes reintentar: se usará el mismo ID.' : ''}');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _nuevo() => setState(() {
        _borrador = BorradorEnvio();
        _titulo.clear();
        _cuerpo.clear();
        _resultado = null;
        _error = null;
      });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Destinatario>>(
      future: _destinatarios,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${snap.error}', textAlign: TextAlign.center),
                TextButton(onPressed: () => setState(() => _destinatarios = _cargar()), child: const Text('Reintentar')),
              ]),
            ),
          );
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final usuarios = snap.data!;
        final nombres = {for (final u in usuarios) u.uid: u.nombre};
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<ModoEnvio>(
              segments: const [
                ButtonSegment(value: ModoEnvio.uno, label: Text('Uno'), icon: Icon(Icons.person)),
                ButtonSegment(value: ModoEnvio.varios, label: Text('Varios'), icon: Icon(Icons.group)),
                ButtonSegment(value: ModoEnvio.todos, label: Text('Todos'), icon: Icon(Icons.groups)),
              ],
              selected: {_borrador.modo},
              onSelectionChanged: (s) => _cambio((b) {
                b.modo = s.first;
                if (b.modo == ModoEnvio.uno && b.seleccion.length > 1) b.seleccion.clear();
              }),
            ),
            const SizedBox(height: 8),
            if (_borrador.modo == ModoEnvio.todos)
              Text('Se enviará a los ${usuarios.length} usuarios autorizados.')
            else
              Card(
                child: Column(children: [
                  for (final u in usuarios)
                    CheckboxListTile(
                      value: _borrador.seleccion.contains(u.uid),
                      title: Text(u.nombre),
                      subtitle: Text('${u.dispositivos} dispositivo(s) · ${u.uid.substring(0, u.uid.length.clamp(0, 10))}…'),
                      onChanged: (v) => _cambio((b) {
                        if (b.modo == ModoEnvio.uno) b.seleccion.clear();
                        if (v == true) {
                          b.seleccion.add(u.uid);
                        } else {
                          b.seleccion.remove(u.uid);
                        }
                      }),
                    ),
                ]),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _titulo,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Título', border: OutlineInputBorder()),
              onChanged: (v) => _cambio((b) => b.titulo = v),
            ),
            TextField(
              controller: _cuerpo,
              maxLength: 500,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Mensaje', border: OutlineInputBorder()),
              onChanged: (v) => _cambio((b) => b.cuerpo = v),
            ),
            Text(
              'La notificación visible es genérica ("Tienes un aviso nuevo"). El título y el mensaje '
              'sólo se ven dentro de la app, en la bandeja del destinatario.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(children: [
              FilledButton.icon(
                onPressed: _enviando ? null : _enviar,
                icon: _enviando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send),
                label: Text(_resultado != null || _error != null ? 'Reintentar envío' : 'Enviar'),
              ),
              const SizedBox(width: 8),
              if (_resultado != null) OutlinedButton(onPressed: _nuevo, child: const Text('Nuevo aviso')),
            ]),
            const SizedBox(height: 4),
            Text('ID del aviso: ${_borrador.id}', style: Theme.of(context).textTheme.bodySmall),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (_resultado != null) _ResultadoEnvio(resultado: _resultado!, nombres: nombres),
          ],
        );
      },
    );
  }
}

class _ResultadoEnvio extends StatelessWidget {
  const _ResultadoEnvio({required this.resultado, required this.nombres});

  final Map<String, dynamic> resultado;
  final Map<String, String> nombres;

  @override
  Widget build(BuildContext context) {
    final resumen = (resultado['summary'] as Map?) ?? {};
    final entregas = (resultado['deliveries'] as List?) ?? const [];
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            resultado['reintento'] == true
                ? 'Reintento del aviso ${resultado['id']}: ${resultado['omitidos']} destinatario(s) ya atendidos, no se reenviaron.'
                : 'Aviso ${resultado['id']} registrado y enviado.',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text('Aceptadas por FCM: ${resumen['aceptadas']} · Sin dispositivos: ${resumen['sin_dispositivos']} · '
              'Fallidas: ${resumen['fallidas']}'),
          const Divider(),
          for (final e in entregas.whereType<Map>())
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(e['status'] == 'aceptada' ? Icons.cloud_done : Icons.cloud_off),
              title: Text(nombres[e['uid']] ?? '${e['uid']}'),
              subtitle: Text('${describirEntrega('${e['status']}')}'
                  '${e['omitida'] == true ? ' · omitida en este reintento' : ''}'
                  ' · ${(e['tokens'] as List?)?.length ?? 0} token(s)'),
            ),
        ]),
      ),
    );
  }
}

/// Historial de envíos (`notifications`), visible sólo para administradores por las reglas.
class HistorialEnviosTab extends StatelessWidget {
  const HistorialEnviosTab({super.key});

  @override
  Widget build(BuildContext context) {
    final q = FirebaseFirestore.instance.collection('notifications').orderBy('createdAt', descending: true).limit(50);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: q.snapshots(includeMetadataChanges: true),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snap.data!.docs;
        if (docs.isEmpty) return const Center(child: Text('Sin envíos.'));
        return ListView.separated(
          itemCount: docs.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final d = docs[i].data();
            final s = (d['summary'] as Map?) ?? {};
            return ListTile(
              title: Text('${d['title']}'),
              subtitle: Text('${formatoFecha(d['createdAt'])} · ${d['mode']} · ${(d['recipients'] as List?)?.length ?? 0} destinatario(s)\n'
                  '${d['status']} · aceptadas ${s['aceptadas'] ?? 0}, sin disp. ${s['sin_dispositivos'] ?? 0}, fallidas ${s['fallidas'] ?? 0}'),
              isThreeLine: true,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => _DetalleEnvio(nid: docs[i].id, titulo: '${d['title']}'),
              )),
            );
          },
        );
      },
    );
  }
}

class _DetalleEnvio extends StatelessWidget {
  const _DetalleEnvio({required this.nid, required this.titulo});

  final String nid;
  final String titulo;

  @override
  Widget build(BuildContext context) {
    final q = FirebaseFirestore.instance.collection('notifications').doc(nid).collection('deliveries');
    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: q.snapshots(),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.all(8),
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text('ID $nid. "Aceptada" significa que FCM recibió el mensaje para el dispositivo; '
                    'no confirma que el usuario lo haya visto o leído.'),
              ),
              for (final e in snap.data!.docs)
                Card(
                  child: ListTile(
                    title: Text('UID ${e.id}'),
                    subtitle: Text('${describirEntrega('${e.data()['status']}')} · intentos: ${e.data()['intentos']}\n'
                        '${((e.data()['tokens'] as List?) ?? const []).map((t) => '${t['plataforma']}: ${t['resultado']}${t['codigo'] != null ? ' (${t['codigo']})' : ''}').join('\n')}'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
