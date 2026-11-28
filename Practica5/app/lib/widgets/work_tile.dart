import 'package:flutter/material.dart';

import '../models.dart';
import '../repository.dart';

/// Fila de un libro o autor de Open Library.
class WorkTile extends StatelessWidget {
  const WorkTile({super.key, required this.work, this.trailing, this.onTap});

  final Work work;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final details = [
      work.author,
      if (work.year != null) '${work.year}',
    ].where((s) => s.isNotEmpty).join(' · ');

    return ListTile(
      leading: SizedBox(width: 40, height: 56, child: _cover()),
      title: Text(work.title),
      subtitle: Text(details.isEmpty ? 'Sin datos de autor' : details),
      trailing: trailing,
      onTap: onTap,
    );
  }

  Widget _cover() {
    final url = work.coverUrl;
    if (url == null) return const Icon(Icons.menu_book);
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stack) => const Icon(Icons.menu_book),
    );
  }
}

/// Detalle de una obra en una hoja inferior. Descarga descripción y temas de Open Library
/// y, sin conexión, muestra la copia guardada si ya se había consultado.
void showWorkDetail(BuildContext context, Work work, AppRepository repo) {
  final future = repo.workDetail(work);
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(work.title, style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text("Autor(es): ${work.author.isEmpty ? "desconocido" : work.author}"),
          Text("Primera publicación: ${work.year ?? "desconocida"}"),
          Text("Identificador: ${work.key}"),
          const SizedBox(height: 12),
          FutureBuilder<DetailOutcome>(
            future: future,
            builder: (ctx, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snap.hasError) {
                return Text(
                  'No se pudo cargar el detalle: ${snap.error}',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                );
              }
              final outcome = snap.data!;
              final d = outcome.detail;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    outcome.fromCache
                        ? 'Sin conexión: detalle guardado en el dispositivo'
                        : 'Cargado en ${outcome.elapsedMs} ms',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Text(d.description.isEmpty ? 'Sin descripción disponible.' : d.description),
                  if (d.subjects.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [for (final s in d.subjects) Chip(label: Text(s))],
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}
