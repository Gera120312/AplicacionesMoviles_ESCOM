import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../app_controller.dart';

/// Pantalla de administración. El backend valida el rol en cada petición;
/// ocultar el botón no es la única protección.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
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
                const Text('Historial', style: TextStyle(fontWeight: FontWeight.bold)),
                if (historyItems.isEmpty) const Text('Sin búsquedas'),
                for (final h in historyItems)
                  Text('• ${h is Map ? h['query'] : h}'),
                const SizedBox(height: 12),
                const Text('Favoritos', style: TextStyle(fontWeight: FontWeight.bold)),
                if (favoriteItems.isEmpty) const Text('Sin favoritos'),
                for (final f in favoriteItems)
                  Text('• ${f is Map ? f['title'] : f}'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
          ],
        ),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Administración')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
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
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final users = snap.data!;
          return ListView.builder(
            itemCount: users.length,
            itemBuilder: (context, i) {
              final u = users[i];
              final id = u['id'];
              final name = '${u['username']}';
              return ListTile(
                leading: Icon(u['is_admin'] == true ? Icons.shield : Icons.person_outline),
                title: Text(name),
                subtitle: Text(u['is_admin'] == true ? 'Administrador' : 'Usuario'),
                onTap: id is int ? () => _openUser(id, name) : null,
              );
            },
          );
        },
      ),
    );
  }
}
