import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:http/http.dart' as http;

import '../services/session_store.dart';

/// Error controlado: se muestra en la UI sin cerrar la app.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  bool get isUnauthorized => statusCode == 401;

  /// Sin red, timeout, 408, 429 o 5xx: se puede reintentar más tarde.
  bool get isRetryable =>
      statusCode == null || statusCode == 408 || statusCode == 429 || statusCode! >= 500;

  @override
  String toString() => message;
}

/// Cliente HTTP para la API REST del inventario (HTTPS en producción).
class ApiClient {
  ApiClient({required this.baseUrl, required this.session, http.Client? client})
      : _client = client ?? http.Client();

  final String baseUrl;
  final SessionStore session;
  final http.Client _client;

  static const _timeout = Duration(seconds: 15);

  Future<dynamic> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool auth = true,
  }) async {
    // En builds release solo se permite HTTPS (requisito de la práctica).
    if (kReleaseMode && !baseUrl.startsWith('https://')) {
      throw ApiException('La URL de la API debe usar HTTPS en la versión release');
    }
    final req = http.Request(method, Uri.parse('$baseUrl$path'))
      ..headers['Accept'] = 'application/json';
    if (headers != null) req.headers.addAll(headers);
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    if (auth) {
      final token = await session.readToken();
      if (token != null) req.headers['Authorization'] = 'Bearer $token';
    }

    final resp = await _send(req);

    dynamic data;
    if (resp.bodyBytes.isNotEmpty) {
      try {
        data = jsonDecode(utf8.decode(resp.bodyBytes));
      } catch (_) {
        throw ApiException('Respuesta malformada del servidor', statusCode: resp.statusCode);
      }
    }

    if (resp.statusCode >= 200 && resp.statusCode < 300) return data;

    final message = data is Map && data['message'] is String
        ? data['message'] as String
        : 'Error HTTP ${resp.statusCode}';
    throw ApiException(message, statusCode: resp.statusCode);
  }

  Future<http.Response> _send(http.Request req) async {
    try {
      final streamed = await _client.send(req).timeout(_timeout);
      return await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw ApiException('El servidor tardó demasiado en responder');
    } catch (_) {
      throw ApiException('Sin conexión con el servidor');
    }
  }

  void close() => _client.close();
}
