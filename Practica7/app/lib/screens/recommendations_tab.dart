import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../repository.dart';
import '../widgets/work_tile.dart';

/// Recomendaciones con criterio explicado. Usa la última respuesta guardada sin conexión.
class RecommendationsTab extends StatefulWidget {
  const RecommendationsTab({super.key, required this.controller});

  final AppController controller;

  @override
  State<RecommendationsTab> createState() => _RecommendationsTabState();
}

class _RecommendationsTabState extends State<RecommendationsTab> {
  late Future<RecommendationOutcome> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<RecommendationOutcome> _load() => widget.controller.repo.recommendations();

  void _refresh() {
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          title: const Text('Para ti'),
          subtitle: const Text('Basadas en tu historial de búsquedas y tus favoritos'),
          trailing: IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ),
        Expanded(
          child: FutureBuilder<RecommendationOutcome>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Text('${snap.error}'));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final r = snap.data!;
              if (r.works.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      r.message ?? 'Sin recomendaciones por ahora.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return ListView(
                children: [
                  if (r.explanation.isNotEmpty)
                    Card(
                      margin: const EdgeInsets.all(12),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(r.explanation),
                      ),
                    ),
                  if (r.fromCache)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text('Sin conexión: mostrando las últimas recomendaciones guardadas.'),
                    ),
                  if (r.message != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(r.message!),
                    ),
                  for (final work in r.works)
                    WorkTile(work: work, onTap: () => showWorkDetail(context, work, widget.controller.repo)),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
