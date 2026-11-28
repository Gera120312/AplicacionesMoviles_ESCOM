import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'api_client.dart';

/// Cliente de la API pública de Open Library (HTTPS, sin llave).
/// Documentación: https://openlibrary.org/developers/api
class OpenLibraryClient {
  OpenLibraryClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _fields = 'key,title,author_name,first_publish_year,cover_i';

  Future<List<Work>> search(String text) => _query({'q': text});

  Future<List<Work>> searchByAuthor(String author) => _query({'author': author});

  /// Detalle de una obra. Solo acepta claves con formato /works/OL...W.
  Future<WorkDetail> workDetail(String workKey) async {
    if (!RegExp(r'^/works/OL\d+W$').hasMatch(workKey)) {
      throw ApiException('Identificador de obra no válido');
    }
    final resp = await _get(Uri.https('openlibrary.org', '$workKey.json'));
    if (resp.statusCode == 429) {
      throw ApiException(
        'Se alcanzó el límite de consultas de Open Library; intenta más tarde',
        statusCode: 429,
      );
    }
    if (resp.statusCode != 200) {
      throw ApiException(
        'Open Library respondió con error ${resp.statusCode}',
        statusCode: resp.statusCode,
      );
    }
    final data = _decode(resp);
    if (data is! Map<String, dynamic>) {
      throw ApiException('Respuesta malformada de Open Library');
    }
    return WorkDetail.fromJson(data);
  }

  Future<List<Work>> _query(Map<String, String> filters) async {
    final uri = Uri.https('openlibrary.org', '/search.json', {
      ...filters,
      'limit': '20',
      'fields': _fields,
    });

    final resp = await _get(uri);

    if (resp.statusCode == 429) {
      throw ApiException(
        'Se alcanzó el límite de consultas de Open Library; intenta más tarde',
        statusCode: 429,
      );
    }
    if (resp.statusCode != 200) {
      throw ApiException(
        'Open Library respondió con error ${resp.statusCode}',
        statusCode: resp.statusCode,
      );
    }

    final data = _decode(resp);
    if (data is! Map || data['docs'] is! List) {
      throw ApiException('Respuesta malformada de Open Library');
    }

    final works = <Work>[];
    for (final doc in data['docs'] as List) {
      if (doc is! Map<String, dynamic>) continue;
      try {
        works.add(Work.fromJson(doc));
      } on FormatException {
        continue; // Se omite el documento malformado; el resto se muestra.
      }
    }
    return works;
  }

  Future<http.Response> _get(Uri uri) async {
    try {
      return await _client.get(uri).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw ApiException('Open Library tardó demasiado en responder');
    } catch (_) {
      throw ApiException('Sin conexión con Open Library');
    }
  }

  dynamic _decode(http.Response resp) {
    try {
      return jsonDecode(utf8.decode(resp.bodyBytes));
    } catch (_) {
      throw ApiException('Respuesta malformada de Open Library');
    }
  }
}
