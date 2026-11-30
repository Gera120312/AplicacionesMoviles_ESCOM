import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../app_controller.dart';
import '../nube/admin_envio_screen.dart';

/// Pantalla de administración. El backend y las reglas de Firestore validan el rol (claim
/// `admin`) en cada petición; ocultar el botón no es la protección.
/// Práctica 7: pestañas de envío e historial. Práctica 5: pestaña de usuarios.
class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Administración'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.send), text: 'Enviar'),
              Tab(icon: Icon(Icons.history), text: 'Historial'),
              Tab(icon: Icon(Icons.people), text: 'Usuarios'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            EnvioTab(controller: controller),
            const HistorialEnviosTab(),
            UsuariosTab(controller: controller),
          ],
        ),
      ),
    );
  }
}

/// Usuarios del inventario y su actividad (Práctica 5).
class UsuariosTab extends StatefulWidget {
  const UsuariosTab({super.key, required this.controller});

  final AppController controller;

  @override
  State<UsuariosTab> createState() => _UsuariosTabState();
}

class _UsuariosTabState extends State<UsuariosTab> {
  late Future<List<Map<String, dynamic>>> _users;

  @override
  void initState() {
    super.initState();
    _users = _loadUsers();
  }

  Future<List<Map<String, dynamic>>> _loadUsers() async {
    final data = await widget.controller.api.request('GET', '/admin/users');
    if (data is! Map || data['users'] is! List) {
      throw const FormatException('Respuesta de usuarios malformada');
    }
    return (data['users'] as List).whereType<Map<String, dynamic>>().toList();
  }

  Future<void> _openUser(int id, String username) async {
    final api = widget.controller.api;
    try {
      final history = await api.request('GET', '/admin/users/$id/history');
      final favorites = await api.request('GET', '/admin/users/$id/favorites');
      if (!mounted) return;

      final historyItems = history is Map && history['history'] is List
          ? history['history'] as List
          : const <dynamic>[];
      final favoriteItems = favorites is Map && favorites['favorites'] is List
          ? favorites['favorites'] as List
          : const <dynamic>[];

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Datos de $username'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                const Text(
                  'Historial',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                if (historyItems.isEmpty) const Text('Sin búsquedas'),
                for (final h in historyItems)
                  Text('• ${h is Map ? h['query'] : h}'),
                const SizedBox(height: 12),
                const Text(
                  'Favoritos',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                if (favoriteItems.isEmpty) const Text('Sin favoritos'),
                for (final f in favoriteItems)
                  Text('• ${f is Map ? f['title'] : f}'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _users,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('${snap.error}', textAlign: TextAlign.center),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final users = snap.data!;
        return ListView.builder(
          itemCount: users.length,
          itemBuilder: (context, i) {
            final u = users[i];
            final id = u['id'];
            final name = '${u['username']}';
            return ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(name),
              subtitle: const Text('Ver historial y favoritos'),
              onTap: id is int ? () => _openUser(id, name) : null,
            );
          },
        );
      },
    );
  }
}
