import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models.dart';

/// Operación pendiente de enviar al servidor (cola offline).
class PendingOp {
  PendingOp({
    required this.id,
    required this.method,
    required this.path,
    this.body,
    this.opKey,
  });

  final int id;
  final String method;
  final String path;
  final Map<String, dynamic>? body;

  /// Clave lógica: si llega otra operación con la misma clave, la reemplaza
  /// (evita duplicados en la cola). Ej.: `fav:<key>`, `create:<idTemporal>`.
  final String? opKey;
}

/// Resultado guardado de una búsqueda pública.
class CachedSearch {
  CachedSearch(this.works, this.updatedAt);

  final List<Work> works;
  final String updatedAt;
}

/// Base de datos local (SQLite). Es la copia que se ve sin Internet.
class LocalDb {
  LocalDb._(this._db);

  final Database _db;

  static const _schema = <String>[
    'CREATE TABLE products (id INTEGER PRIMARY KEY, name TEXT NOT NULL, '
        'quantity INTEGER NOT NULL, price REAL NOT NULL)',
    'CREATE TABLE favorites (work_key TEXT PRIMARY KEY, title TEXT NOT NULL, '
        'author TEXT NOT NULL, year INTEGER, cover_id INTEGER)',
    'CREATE TABLE history (term TEXT PRIMARY KEY, searched_at TEXT NOT NULL)',
    'CREATE TABLE search_cache (term TEXT PRIMARY KEY, body TEXT NOT NULL, '
        'updated_at TEXT NOT NULL)',
    'CREATE TABLE pending_ops (id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'method TEXT NOT NULL, path TEXT NOT NULL, body TEXT, op_key TEXT, '
        'created_at TEXT NOT NULL)',
    'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  ];

  static Future<LocalDb> open() async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, 'inventario_offline.db'),
      version: 1,
      onCreate: (d, version) async {
        for (final sql in _schema) {
          await d.execute(sql);
        }
      },
    );
    return LocalDb._(db);
  }

  // ---------- Inventario ----------
  Future<List<Product>> products() async {
    final rows = await _db.query('products', orderBy: 'name COLLATE NOCASE');
    return rows.map(_productFromRow).toList();
  }

  Future<void> putProduct(Product product) => _db.insert(
        'products',
        _productRow(product),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> deleteProduct(int id) =>
      _db.delete('products', where: 'id = ?', whereArgs: [id]);

  Product _productFromRow(Map<String, Object?> r) => Product(
        id: r['id'] as int,
        name: r['name'] as String,
        quantity: r['quantity'] as int,
        price: (r['price'] as num).toDouble(),
      );

  Map<String, Object?> _productRow(Product product) => {
        'id': product.id,
        'name': product.name,
        'quantity': product.quantity,
        'price': product.price,
      };

  // ---------- Favoritos ----------
  Future<List<Work>> favorites() async {
    final rows = await _db.query('favorites', orderBy: 'title COLLATE NOCASE');
    return rows.map(_workFromRow).toList();
  }

  Future<void> putFavorite(Work work) => _db.insert(
        'favorites',
        _workRow(work),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> deleteFavorite(String key) =>
      _db.delete('favorites', where: 'work_key = ?', whereArgs: [key]);

  Work _workFromRow(Map<String, Object?> r) => Work(
        key: r['work_key'] as String,
        title: r['title'] as String,
        author: r['author'] as String,
        year: r['year'] as int?,
        coverId: r['cover_id'] as int?,
      );

  Map<String, Object?> _workRow(Work work) => {
        'work_key': work.key,
        'title': work.title,
        'author': work.author,
        'year': work.year,
        'cover_id': work.coverId,
      };

  // ---------- Historial ----------
  Future<List<String>> history({int limit = 10}) async {
    final rows = await _db.query('history', orderBy: 'searched_at DESC', limit: limit);
    return rows.map((r) => r['term'] as String).toList();
  }

  Future<void> putHistory(String term, String at) => _db.insert(
        'history',
        {'term': term, 'searched_at': at},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> clearHistory() => _db.delete('history');

  // ---------- Caché de búsquedas ----------
  Future<CachedSearch?> cachedSearch(String term) async {
    final rows = await _db.query(
      'search_cache',
      where: 'term = ?',
      whereArgs: [term],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final list = jsonDecode(rows.first['body'] as String) as List;
      final works = list
          .whereType<Map<String, dynamic>>()
          .map((m) => Work.fromJson(m))
          .toList();
      return CachedSearch(works, rows.first['updated_at'] as String);
    } on FormatException {
      return null;
    }
  }

  Future<void> putSearch(String term, List<Work> works, String at) => _db.insert(
        'search_cache',
        {
          'term': term,
          'body': jsonEncode(works.map((w) => w.toJson()).toList()),
          'updated_at': at,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  // ---------- Cola de operaciones pendientes ----------
  Future<void> enqueue({
    required String method,
    required String path,
    required String at,
    Map<String, dynamic>? body,
    String? opKey,
  }) {
    return _db.transaction((txn) async {
      if (opKey != null) {
        await txn.delete('pending_ops', where: 'op_key = ?', whereArgs: [opKey]);
      }
      await txn.insert('pending_ops', {
        'method': method,
        'path': path,
        'body': body == null ? null : jsonEncode(body),
        'op_key': opKey,
        'created_at': at,
      });
    });
  }

  Future<PendingOp?> nextPendingOp() async {
    final rows = await _db.query('pending_ops', orderBy: 'id ASC', limit: 1);
    if (rows.isEmpty) return null;
    return _opFromRow(rows.first);
  }

  PendingOp _opFromRow(Map<String, Object?> r) {
    final rawBody = r['body'] as String?;
    return PendingOp(
      id: r['id'] as int,
      method: r['method'] as String,
      path: r['path'] as String,
      body: rawBody == null ? null : (jsonDecode(rawBody) as Map<String, dynamic>),
      opKey: r['op_key'] as String?,
    );
  }

  Future<void> removeOp(int id) =>
      _db.delete('pending_ops', where: 'id = ?', whereArgs: [id]);

  Future<int> pendingCount() async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM pending_ops')) ?? 0;

  /// Tras crear un producto en el servidor, cambia el id temporal por el real
  /// en las operaciones pendientes y en la tabla local.
  Future<void> remapProductId(int tempId, int realId) => _db.transaction((txn) async {
        await txn.update(
          'pending_ops',
          {'path': '/products/$realId'},
          where: 'path = ?',
          whereArgs: ['/products/$tempId'],
        );
        await txn.update(
          'products',
          {'id': realId},
          where: 'id = ?',
          whereArgs: [tempId],
        );
      });

  /// Si se elimina un producto que nunca llegó al servidor, se descartan sus operaciones.
  Future<void> dropPendingForTemp(int tempId) => _db.delete(
        'pending_ops',
        where: 'op_key = ? OR path = ?',
        whereArgs: ['create:$tempId', '/products/$tempId'],
      );

  // ---------- Datos de sesión y metadatos ----------
  Future<String?> meta(String key) async {
    final rows = await _db.query('meta', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setMeta(String key, String value) => _db.insert(
        'meta',
        {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  /// Reemplaza el estado local por el del servidor (solo sin cambios pendientes).
  Future<void> replaceUserData({
    required List<Product> products,
    required List<Work> favorites,
    required List<Map<String, Object?>> history,
  }) {
    return _db.transaction((txn) async {
      await txn.delete('products');
      for (final product in products) {
        await txn.insert('products', _productRow(product));
      }
      await txn.delete('favorites');
      for (final work in favorites) {
        await txn.insert('favorites', _workRow(work),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await txn.delete('history');
      for (final row in history) {
        await txn.insert('history', row, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  /// Borra todo el contenido local (al cambiar de cuenta).
  Future<void> clearAll() => _db.transaction((txn) async {
        for (final table in const [
          'products',
          'favorites',
          'history',
          'search_cache',
          'pending_ops',
          'meta',
        ]) {
          await txn.delete(table);
        }
      });
}
