import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models.dart';
import '../widgets/work_tile.dart';

/// Favoritos del usuario, disponibles sin conexión.
class FavoritesTab extends StatelessWidget {
  const FavoritesTab({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FutureBuilder<List<Work>>(
        future: controller.repo.favorites(),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final items = snap.data!;
          if (items.isEmpty) {
            return const Center(
              child: Text('Aún no tienes favoritos. Márcalos desde la pestaña Buscar.'),
            );
          }
          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final work = items[i];
              return WorkTile(
                work: work,
                onTap: () => showWorkDetail(context, work, controller.repo),
                trailing: IconButton(
                  tooltip: 'Quitar de favoritos',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    await controller.repo.setFavorite(work, favorite: false);
                    await controller.afterLocalChange();
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
