import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../app_controller.dart';
import '../models.dart';
import '../repository.dart';
import '../widgets/work_tile.dart';

/// Búsqueda pública (Open Library), historial y favoritos.
class SearchTab extends StatefulWidget {
  const SearchTab({super.key, required this.controller});

  final AppController controller;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  final _text = TextEditingController();
  bool _loading = false;
  String? _error;
  String _lastTerm = '';
  SearchOutcome? _outcome;
  List<String> _history = [];
  Set<String> _favKeys = {};

  AppRepository get _repo => widget.controller.repo;

  @override
  void initState() {
    super.initState();
    _reloadLocal();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _reloadLocal() async {
    final history = await _repo.history();
    final favorites = await _repo.favorites();
    if (!mounted) return;
    setState(() {
      _history = history;
      _favKeys = favorites.map((w) => w.key).toSet();
    });
  }

  Future<void> _search([String? term]) async {
    final query = (term ?? _text.text).trim();
    if (query.length < 2) {
      setState(() => _error = 'Escribe al menos 2 caracteres.');
      return;
    }
    _text.text = query;
    setState(() {
      _loading = true;
      _error = null;
      _lastTerm = query;
    });
    try {
      await _repo.recordSearch(query);
      final outcome = await _repo.search(query);
      if (mounted) setState(() => _outcome = outcome);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _outcome = null;
          _error = e.message;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    await _reloadLocal();
    await widget.controller.afterLocalChange();
  }

  Future<void> _toggleFavorite(Work work) async {
    final wasFavorite = _favKeys.contains(work.key);
    await _repo.setFavorite(work, favorite: !wasFavorite);
    setState(() {
      if (wasFavorite) {
        _favKeys.remove(work.key);
      } else {
        _favKeys.add(work.key);
      }
    });
    await widget.controller.afterLocalChange();
  }

  Future<void> _clearHistory() async {
    await _repo.clearHistory();
    await _reloadLocal();
    await widget.controller.afterLocalChange();
  }

  @override
  Widget build(BuildContext context) {
    final outcome = _outcome;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _text,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Buscar libros o autores (Open Library)',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_forward),
                onPressed: () => _search(),
              ),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        if (_history.isNotEmpty)
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final term in _history)
                        Padding(
                          padding: const EdgeInsets.only(right: 8, top: 8, bottom: 8),
                          child: ActionChip(
                            label: Text(term),
                            onPressed: () => _search(term),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Borrar historial',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: _clearHistory,
              ),
            ],
          ),
        if (_loading) const LinearProgressIndicator(),
        if (outcome != null && outcome.fromCache)
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.secondaryContainer,
            padding: const EdgeInsets.all(8),
            child: Text(
              'Sin conexión: mostrando resultados guardados el '
              '${_fmtDate(outcome.updatedAt)}.',
            ),
          ),
        if (outcome != null && !_loading)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${outcome.works.length} resultado(s) en ${outcome.elapsedMs} ms'
                '${outcome.fromCache ? ' (caché local)' : ' (Open Library)'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        Expanded(child: _results(outcome)),
      ],
    );
  }

  static String _fmtDate(String? iso) {
    final d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (d == null) return 'fecha desconocida';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  Widget _results(SearchOutcome? outcome) {
    if (outcome == null) {
      return const Center(child: Text('Busca un libro o autor para empezar.'));
    }
    if (outcome.works.isEmpty) {
      return Center(child: Text('Sin resultados para "$_lastTerm".'));
    }
    return ListView.builder(
      itemCount: outcome.works.length,
      itemBuilder: (context, i) {
        final work = outcome.works[i];
        final isFavorite = _favKeys.contains(work.key);
        return WorkTile(
          work: work,
          onTap: () => showWorkDetail(context, work, _repo),
          trailing: IconButton(
            tooltip: isFavorite ? 'Quitar de favoritos' : 'Agregar a favoritos',
            icon: Icon(isFavorite ? Icons.favorite : Icons.favorite_border),
            onPressed: () => _toggleFavorite(work),
          ),
        );
      },
    );
  }
}
