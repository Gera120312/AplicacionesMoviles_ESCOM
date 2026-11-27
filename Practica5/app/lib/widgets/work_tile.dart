import 'package:flutter/material.dart';

import '../models.dart';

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

/// Detalle de una obra en una hoja inferior.
void showWorkDetail(BuildContext context, Work work) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(work.title, style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text("Autor(es): ${work.author.isEmpty ? "desconocido" : work.author}"),
          Text("Primera publicación: ${work.year ?? "desconocida"}"),
          Text("Identificador: ${work.key}"),
        ],
      ),
    ),
  );
}
