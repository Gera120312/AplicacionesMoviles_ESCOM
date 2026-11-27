import 'dart:convert';

import 'api/api_client.dart';
import 'api/open_library.dart';
import 'db/local_db.dart';
import 'models.dart';
import 'recommender.dart';
import 'services/session_store.dart';

enum SyncStatus { ok, offline, error, unauthenticated, busy }

class SyncReport {
  const SyncReport(this.status, [this.message = '']);

  final SyncStatus status;
  final String message;
}

class SearchOutcome {
  SearchOutcome(this.works, {this.fromCache = false, this.updatedAt});

  final List<Work> works;
  final bool fromCache;
  final String? updatedAt;
}

class RecommendationOutcome {
  RecommendationOutcome({
    required this.works,
    this.explanation = '',
    this.message,
    this.fromCache = false,
  });

  final List<Work> works;
  final String explanation;
  final String? message;
  final bool fromCache;
}

/// Punto único de acceso a datos: escribe primero en local, encola la operación
/// y la envía al servidor en la sincronización. Las lecturas siempre usan la base local.
class AppRepository {
  AppRepository({
    required this.db,
    required this.api,
    required this.openLibrary,
    required this.session,
  });

  final LocalDb db;
  final ApiClient api;
  final OpenLibraryClient openLibrary;
  final SessionStore session;

  bool _syncing = false;

  static String _now() => DateTime.now().toIso8601String();

  // ---------- Lecturas locales (sin Internet) ----------
  Future<List<Product>> products() => db.products();

  Future<List<Work>> favorites() => db.favorites();

  Future<List<String>> history() => db.history();

  Future<int> pendingCount() => db.pendingCount();

  Future<String?> lastSync() => db.meta('last_sync');

  Future<String?> owner() => db.meta('owner');

  /// Cambia de cuenta: borra la copia local de la cuenta anterior.
  Future<void> switchOwner(String user) async {
    await db.clearAll();
    await db.setMeta('owner', user);
  }

  // ---------- Inventario ----------
  Future<void> createProduct(String name, int quantity, double price) async {
    final tempId = -DateTime.now().millisecondsSinceEpoch;
    await db.putProduct(Product(id: tempId, name: name, quantity: quantity, price: price));
    await db.enqueue(
      method: 'POST',
      path: '/products',
      at: _now(),
      body: {'name': name, 'quantity': quantity, 'price': price},
      opKey: 'create:$tempId',
    );
  }

  Future<void> updateProduct(Product product) async {
    await db.putProduct(product);
    await db.enqueue(
      method: 'PUT',
      path: '/products/${product.id}',
      at: _now(),
      body: {'name': product.name, 'quantity': product.quantity, 'price': product.price},
    );
  }

  Future<void> deleteProduct(int id) async {
    await db.deleteProduct(id);
    if (id < 0) {
      await db.dropPendingForTemp(id);
      return;
    }
    await db.enqueue(method: 'DELETE', path: '/products/$id', at: _now());
  }

  // ---------- Favoritos (estado final; la cola evita duplicados) ----------
  Future<void> setFavorite(Work work, {required bool favorite}) async {
    final at = _now();
    if (favorite) {
      await db.putFavorite(work);
      await db.enqueue(
        method: 'POST',
        path: '/favorites',
        at: at,
        body: {
          'work_key': work.key,
          'title': work.title,
          'author': work.author,
          'year': work.year,
          'cover_id': work.coverId,
        },
        opKey: 'fav:${work.key}',
      );
    } else {
      await db.deleteFavorite(work.key);
      await db.enqueue(
        method: 'DELETE',
        path: '/favorites?work_key=${Uri.encodeQueryComponent(work.key)}',
        at: at,
        opKey: 'fav:${work.key}',
      );
    }
  }

  // ---------- Historial ----------
  Future<void> recordSearch(String term) async {
    final at = _now();
    await db.putHistory(term, at);
    await db.enqueue(
      method: 'POST',
      path: '/history',
      at: at,
      body: {'query': term},
      opKey: 'hist:$term',
    );
  }

  Future<void> clearHistory() async {
    await db.clearHistory();
    await db.enqueue(method: 'DELETE', path: '/history', at: _now(), opKey: 'hist:clear');
  }

  // ---------- Búsqueda pública (con caché offline) ----------
  Future<SearchOutcome> search(String term) async {
    final query = term.trim();
    try {
      final works = await openLibrary.search(query);
      await db.putSearch(query, works, _now());
      return SearchOutcome(works);
    } on ApiException {
      final cached = await db.cachedSearch(query);
      if (cached == null) rethrow;
      return SearchOutcome(cached.works, fromCache: true, updatedAt: cached.updatedAt);
    }
  }

  // ---------- Recomendaciones ----------
  Future<RecommendationOutcome> recommendations() async {
    final favorites = await db.favorites();
    final searches = await db.history(limit: 20);
    final profile = RecommendationEngine.buildProfile(favorites: favorites, searches: searches);
    if (profile.isEmpty) {
      return RecommendationOutcome(
        works: const [],
        message: 'Marca favoritos o realiza búsquedas para recibir recomendaciones.',
      );
    }
    final explanation = RecommendationEngine.explain(profile);
    try {
      final candidates = <Work>[];
      for (final author in profile.topAuthors(2)) {
        candidates.addAll(await openLibrary.searchByAuthor(author));
      }
      for (final term in profile.topTerms(2)) {
        candidates.addAll(await openLibrary.search(term));
      }
      final ranked = RecommendationEngine.rank(
        candidates,
        profile,
        exclude: favorites.map((w) => w.key).toSet(),
      );
      await db.setMeta(
        'recommendations',
        jsonEncode(ranked.map((w) => w.toJson()).toList()),
      );
      return RecommendationOutcome(
        works: ranked,
        explanation: explanation,
        message: ranked.length < 3
            ? 'Solo encontramos ${ranked.length} recomendaciones con tus datos actuales.'
            : null,
      );
    } on ApiException {
      final cached = await db.meta('recommendations');
      if (cached == null) rethrow;
      return RecommendationOutcome(
        works: _decodeWorks(cached),
        explanation: explanation,
        fromCache: true,
      );
    }
  }

  List<Work> _decodeWorks(String raw) {
    try {
      final list = jsonDecode(raw) as List;
      return list.whereType<Map<String, dynamic>>().map((m) => Work.fromJson(m)).toList();
    } on FormatException {
      return const [];
    }
  }

  // ---------- Sincronización ----------
  Future<SyncReport> syncNow() async {
    if (_syncing) return const SyncReport(SyncStatus.busy);
    _syncing = true;
    try {
      return await _sync();
    } finally {
      _syncing = false;
    }
  }

  Future<SyncReport> _sync() async {
    if (await session.readToken() == null) {
      return const SyncReport(SyncStatus.unauthenticated);
    }

    // 1) Enviar la cola en orden. Un error de red detiene la cola; se reintenta después.
    var rejected = 0;
    String rejectedMessage = '';
    while (true) {
      final op = await db.nextPendingOp();
      if (op == null) break;
      try {
        final response = await api.request(op.method, op.path, body: op.body);
        final key = op.opKey;
        if (key != null && key.startsWith('create:')) {
          final tempId = int.parse(key.substring('create:'.length));
          final realId = response is Map ? response['product_id'] : null;
          if (realId is! int) {
            return const SyncReport(SyncStatus.error, 'El servidor no devolvió el id del producto');
          }
          await db.remapProductId(tempId, realId);
        }
        await db.removeOp(op.id);
      } on ApiException catch (e) {
        if (e.isUnauthorized) {
          return const SyncReport(SyncStatus.unauthenticated);
        }
        if (e.isRetryable) {
          return SyncReport(SyncStatus.offline, e.message);
        }
        // Rechazo definitivo (400/404): se descarta y se informa al usuario.
        await db.removeOp(op.id);
        rejected++;
        rejectedMessage = e.message;
      }
    }

    // 2) Descargar el estado del servidor solo si no quedaron cambios locales.
    if (await db.pendingCount() > 0) {
      return const SyncReport(SyncStatus.offline, 'Quedan cambios pendientes');
    }
    try {
      final productsJson = await api.request('GET', '/products');
      final favoritesJson = await api.request('GET', '/favorites');
      final historyJson = await api.request('GET', '/history');
      await db.replaceUserData(
        products: _parseList(productsJson, 'products', Product.fromJson),
        favorites: _parseList(favoritesJson, 'favorites', Work.fromJson),
        history: _parseHistory(historyJson),
      );
      await db.setMeta('last_sync', _now());
      final message = rejected > 0
          ? '$rejected cambio(s) rechazado(s) por el servidor: $rejectedMessage'
          : 'Sincronizado';
      return SyncReport(SyncStatus.ok, message);
    } on ApiException catch (e) {
      if (e.isUnauthorized) return const SyncReport(SyncStatus.unauthenticated);
      return SyncReport(e.isRetryable ? SyncStatus.offline : SyncStatus.error, e.message);
    } on FormatException catch (e) {
      return SyncReport(SyncStatus.error, 'Datos malformados del servidor: ${e.message}');
    }
  }

  /// Parsea una lista del servidor; omite elementos malformados sin cerrar la app.
  List<T> _parseList<T>(
    dynamic body,
    String key,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (body is! Map || body[key] is! List) {
      throw const FormatException('Respuesta sin la lista esperada');
    }
    final out = <T>[];
    for (final item in body[key] as List) {
      if (item is! Map<String, dynamic>) continue;
      try {
        out.add(fromJson(item));
      } on FormatException {
        continue;
      }
    }
    return out;
  }

  List<Map<String, Object?>> _parseHistory(dynamic body) {
    if (body is! Map || body['history'] is! List) {
      throw const FormatException('Respuesta de historial malformada');
    }
    final out = <Map<String, Object?>>[];
    for (final item in body['history'] as List) {
      if (item is Map && item['query'] is String && item['searched_at'] is String) {
        out.add({'term': item['query'], 'searched_at': item['searched_at']});
      }
    }
    return out;
  }
}
