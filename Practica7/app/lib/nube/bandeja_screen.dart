import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import 'push_service.dart';

/// Historial de avisos del usuario (`users/{uid}/inbox`).
///
/// Sigue disponible aunque se haya negado el permiso de notificaciones y también sin red:
/// Firestore guarda la última copia en el dispositivo y la sincroniza al reconectar.
class BandejaTab extends StatelessWidget {
  const BandejaTab({super.key, required this.controller});

  final AppController controller;

  static Query<Map<String, dynamic>> consulta(String uid) => FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('inbox')
      .orderBy('createdAt', descending: true)
      .limit(100);

  @override
  Widget build(BuildContext context) {
    final uid = controller.uid!;
    return Column(
      children: [
        _AvisoPermiso(push: controller.push),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: consulta(uid).snapshots(includeMetadataChanges: true),
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${snap.error}')));
              }
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final docs = snap.data!.docs;
              final cache = snap.data!.metadata.isFromCache;
              return Column(
                children: [
                  if (cache)
                    Container(
                      width: double.infinity,
                      color: Theme.of(context).colorScheme.errorContainer,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: const Text('Mostrando el historial guardado en el teléfono (sin conexión con Firestore).'),
                    ),
                  Expanded(
                    child: docs.isEmpty
                        ? const Center(child: Text('Aún no tienes avisos.'))
                        : ListView.separated(
                            itemCount: docs.length,
                            separatorBuilder: (_, _) => const Divider(height: 1),
                            itemBuilder: (context, i) {
                              final d = docs[i];
                              // readAt usa la hora del servidor: mientras está pendiente vale null
                              // localmente, pero el usuario ya lo leyó en este teléfono.
                              final leido = d.data()['readAt'] != null || d.metadata.hasPendingWrites;
                              return ListTile(
                                leading: Icon(
                                  leido ? Icons.drafts_outlined : Icons.mark_email_unread,
                                  semanticLabel: leido ? 'Leído' : 'No leído',
                                ),
                                title: Text(
                                  '${d.data()['title'] ?? ''}',
                                  style: TextStyle(fontWeight: leido ? FontWeight.normal : FontWeight.bold),
                                ),
                                subtitle: Text(
                                  '${formatoFecha(d.data()['createdAt'])}${d.metadata.hasPendingWrites ? ' · pendiente de sincronizar' : ''}',
                                ),
                                onTap: () => abrirAviso(context, uid, d.id),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

String formatoFecha(Object? v) {
  DateTime? d;
  if (v is Timestamp) d = v.toDate();
  if (v is String) d = DateTime.tryParse(v);
  if (d == null) return '';
  d = d.toLocal();
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${dos(d.day)}/${dos(d.month)}/${d.year} ${dos(d.hour)}:${dos(d.minute)}';
}

Future<void> abrirAviso(BuildContext context, String uid, String nid) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => DetalleAvisoScreen(uid: uid, nid: nid)));

/// Detalle de un aviso. Lee el documento de la bandeja del usuario actual: si el ID no existe o
/// no le pertenece (reglas de Firestore), se muestra un error y no se revela contenido.
class DetalleAvisoScreen extends StatefulWidget {
  const DetalleAvisoScreen({super.key, required this.uid, required this.nid});

  final String uid;
  final String nid;

  @override
  State<DetalleAvisoScreen> createState() => _DetalleAvisoScreenState();
}

class _DetalleAvisoScreenState extends State<DetalleAvisoScreen> {
  late final Future<DocumentSnapshot<Map<String, dynamic>>> _doc;

  DocumentReference<Map<String, dynamic>> get _ref =>
      FirebaseFirestore.instance.collection('users').doc(widget.uid).collection('inbox').doc(widget.nid);

  @override
  void initState() {
    super.initState();
    _doc = _cargar();
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> _cargar() async {
    DocumentSnapshot<Map<String, dynamic>> snap;
    try {
      snap = await _ref.get();
    } on FirebaseException catch (e) {
      if (e.code != 'unavailable') rethrow;
      snap = await _ref.get(const GetOptions(source: Source.cache));
    }
    if (snap.exists && snap.data()?['readAt'] == null) {
      // Lectura real del usuario (distinta de la aceptación por FCM). Sin red queda en cola.
      _ref.update({'readAt': FieldValue.serverTimestamp()}).ignore();
    }
    return snap;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Aviso')),
      body: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        future: _doc,
        builder: (context, snap) {
          if (snap.hasError) {
            final e = snap.error;
            final msg = e is FirebaseException && e.code == 'permission-denied'
                ? 'No tienes permiso para ver este aviso.'
                : 'No se pudo cargar el aviso: $e';
            return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(msg)));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final d = snap.data!;
          if (!d.exists) {
            return const Center(child: Text('El aviso no existe o no pertenece a esta cuenta.'));
          }
          final data = d.data()!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('${data['title'] ?? ''}', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(formatoFecha(data['createdAt']), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              SelectableText('${data['body'] ?? ''}', style: Theme.of(context).textTheme.bodyLarge),
              const SizedBox(height: 24),
              Text('ID: ${widget.nid}', style: Theme.of(context).textTheme.bodySmall),
            ],
          );
        },
      ),
    );
  }
}

/// Estado del permiso con acciones para activarlo o ir a Ajustes.
class _AvisoPermiso extends StatelessWidget {
  const _AvisoPermiso({required this.push});

  final PushService push;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: push,
      builder: (context, _) {
        if (push.permiso == EstadoPermiso.concedido || push.permiso == EstadoPermiso.provisional) {
          return const SizedBox.shrink();
        }
        return Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              switch (push.permiso) {
                EstadoPermiso.noDisponible =>
                  'Las notificaciones push no están disponibles en este modo (emuladores de Firebase). Tu historial sí.',
                EstadoPermiso.denegado =>
                  'Las notificaciones están desactivadas. Puedes seguir consultando tus avisos aquí; actívalas desde Perfil.',
                _ => 'Activa las notificaciones desde Perfil para enterarte de avisos nuevos.',
              },
            ),
          ),
        );
      },
    );
  }
}
