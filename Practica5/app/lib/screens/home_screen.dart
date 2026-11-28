import 'package:flutter/material.dart';

import '../app_controller.dart';
import 'admin_screen.dart';
import 'favorites_tab.dart';
import 'products_tab.dart';
import 'recommendations_tab.dart';
import 'search_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  AppController get _c => widget.controller;

  Future<void> _confirmLogout() async {
    final pending = _c.pending;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: Text(
          pending > 0
              ? 'Tienes $pending cambio(s) sin sincronizar. Se subirán la próxima vez '
                  'que inicies sesión con esta cuenta. ¿Continuar?'
              : '¿Seguro que quieres cerrar sesión?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (ok == true) await _c.logout();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text('Hola, ${_c.username ?? ""}'),
          actions: [
            IconButton(
              tooltip: 'Sincronizar',
              onPressed: _c.syncing ? null : () => _c.sync(),
              icon: _c.syncing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync),
            ),
            if (_c.isAdmin)
              IconButton(
                tooltip: 'Administración',
                icon: const Icon(Icons.admin_panel_settings),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => AdminScreen(controller: _c)),
                ),
              ),
            IconButton(
              tooltip: 'Cerrar sesión',
              icon: const Icon(Icons.logout),
              onPressed: _confirmLogout,
            ),
          ],
        ),
        body: Column(
          children: [
            _StatusBanner(controller: _c),
            Expanded(
              child: IndexedStack(
                index: _index,
                children: [
                  ProductsTab(controller: _c),
                  SearchTab(controller: _c),
                  FavoritesTab(controller: _c),
                  RecommendationsTab(controller: _c),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'Inventario'),
            NavigationDestination(icon: Icon(Icons.search), label: 'Buscar'),
            NavigationDestination(icon: Icon(Icons.favorite_border), label: 'Favoritos'),
            NavigationDestination(icon: Icon(Icons.auto_awesome), label: 'Para ti'),
          ],
        ),
      ),
    );
  }
}

/// Indica conexión, cambios pendientes y última sincronización.
class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final c = controller;
        final color = c.online ? scheme.secondaryContainer : scheme.errorContainer;
        final net = c.online ? 'En línea' : 'Sin conexión: mostrando datos guardados';
        final last = c.lastSync == null ? 'Sin sincronizar' : 'Última sincronización: ${_fmt(c.lastSync!)}';
        final msg = (c.lastMessage ?? '').isEmpty ? '' : '\n${c.lastMessage}';
        return Container(
          width: double.infinity,
          color: color,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            '$net · ${c.pending} pendiente(s) · $last$msg',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        );
      },
    );
  }

  static String _fmt(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return iso;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }
}
