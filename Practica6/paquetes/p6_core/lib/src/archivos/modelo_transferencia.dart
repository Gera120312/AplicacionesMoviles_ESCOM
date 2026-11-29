import 'dart:convert';

/// Formatos admitidos por la transferencia.
abstract final class FormatosTransferencia {
  static const Map<String, String> mime = <String, String>{
    'txt': 'text/plain',
    'json': 'application/json',
    'xml': 'application/xml',
    'jpg': 'image/jpeg',
  };

  static String? tipoDesdeNombre(String nombre) {
    final punto = nombre.lastIndexOf('.');
    if (punto < 0) return null;
    var ext = nombre.substring(punto + 1).toLowerCase();
    if (ext == 'jpeg') ext = 'jpg';
    return mime.containsKey(ext) ? ext : null;
  }
}

/// Límite didáctico: 1 MiB. BLE entrega del orden de 5–40 KB/s según MTU y
/// dispositivo; un archivo de 1 MiB puede tardar minutos. No se promete el
/// rendimiento de Wi-Fi.
const int limiteTransferenciaBytes = 1024 * 1024;

/// Bytes de datos por bloque antes de Base64.
const int tamanoBloqueTransferencia = 4 * 1024;

class ValidacionException implements Exception {
  const ValidacionException(this.codigo, this.mensaje);

  final String codigo;
  final String mensaje;

  @override
  String toString() => mensaje;
}

/// Reglas comunes a emisor y receptor.
abstract final class ValidadorArchivo {
  static final RegExp _permitidos = RegExp(r'[^A-Za-z0-9 ._\-()áéíóúÁÉÍÓÚñÑüÜ]');

  /// Reduce un nombre recibido a un nombre de archivo simple y seguro.
  /// Nunca se usa una ruta enviada por el otro extremo como destino.
  static String nombreSeguro(String nombre, String tipo) {
    var base = nombre.replaceAll('\\', '/').split('/').last;
    base = base.replaceAll(_permitidos, '_').trim();
    while (base.startsWith('.')) {
      base = base.substring(1);
    }
    final punto = base.lastIndexOf('.');
    var raiz = punto > 0 ? base.substring(0, punto) : base;
    if (raiz.isEmpty || raiz == '..') raiz = 'recibido';
    if (raiz.length > 60) raiz = raiz.substring(0, 60);
    return '$raiz.$tipo';
  }

  static void validarMetadatos(MetadatosArchivo m) {
    if (!FormatosTransferencia.mime.containsKey(m.tipo)) {
      throw const ValidacionException('TIPO', 'Formato no admitido');
    }
    if (FormatosTransferencia.tipoDesdeNombre(m.nombre) != m.tipo) {
      throw const ValidacionException(
        'NOMBRE',
        'La extensión no coincide con el tipo',
      );
    }
    if (m.nombre.isEmpty || m.nombre.length > 120) {
      throw const ValidacionException('NOMBRE', 'Nombre inválido');
    }
    if (m.longitud <= 0) {
      throw const ValidacionException('TAMANO', 'Archivo vacío');
    }
    if (m.longitud > limiteTransferenciaBytes) {
      throw const ValidacionException(
        'TAMANO',
        'Supera el límite didáctico de 1 MiB',
      );
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(m.sha256)) {
      throw const ValidacionException('HASH', 'Suma SHA-256 inválida');
    }
    if (m.tamanoBloque <= 0 || m.tamanoBloque > 16 * 1024) {
      throw const ValidacionException('BLOQUE', 'Tamaño de bloque inválido');
    }
    final esperado = (m.longitud + m.tamanoBloque - 1) ~/ m.tamanoBloque;
    if (m.bloques != esperado) {
      throw const ValidacionException('BLOQUE', 'Número de bloques incoherente');
    }
  }
}

class MetadatosArchivo {
  const MetadatosArchivo({
    required this.id,
    required this.nombre,
    required this.tipo,
    required this.longitud,
    required this.sha256,
    required this.tamanoBloque,
    required this.bloques,
  });

  final String id;

  /// Nombre lógico (sin ruta).
  final String nombre;
  final String tipo;
  final int longitud;
  final String sha256;
  final int tamanoBloque;
  final int bloques;

  String get mime => FormatosTransferencia.mime[tipo] ?? 'application/octet-stream';

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'nombre': nombre,
    'tipo': tipo,
    'mime': mime,
    'longitud': longitud,
    'sha256': sha256,
    'tamBloque': tamanoBloque,
    'bloques': bloques,
  };

  static MetadatosArchivo fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final nombre = json['nombre'];
    final tipo = json['tipo'];
    final longitud = json['longitud'];
    final sha = json['sha256'];
    final tamBloque = json['tamBloque'];
    final bloques = json['bloques'];
    if (id is! String ||
        nombre is! String ||
        tipo is! String ||
        longitud is! int ||
        sha is! String ||
        tamBloque is! int ||
        bloques is! int) {
      throw const ValidacionException('FORMATO', 'Metadatos incompletos');
    }
    return MetadatosArchivo(
      id: id,
      nombre: nombre,
      tipo: tipo,
      longitud: longitud,
      sha256: sha,
      tamanoBloque: tamBloque,
      bloques: bloques,
    );
  }
}

enum EstadoTransferencia { pendiente, enCurso, completado, cancelado, fallido }

extension EstadoTransferenciaTexto on EstadoTransferencia {
  String get etiqueta => switch (this) {
    EstadoTransferencia.pendiente => 'Pendiente',
    EstadoTransferencia.enCurso => 'En curso',
    EstadoTransferencia.completado => 'Completado',
    EstadoTransferencia.cancelado => 'Cancelado',
    EstadoTransferencia.fallido => 'Fallido',
  };

  bool get terminal =>
      this == EstadoTransferencia.completado ||
      this == EstadoTransferencia.cancelado ||
      this == EstadoTransferencia.fallido;
}

enum DireccionTransferencia { enviado, recibido }

class RegistroTransferencia {
  RegistroTransferencia({
    required this.id,
    required this.direccion,
    required this.nombre,
    required this.tipo,
    required this.longitud,
    required this.sha256,
    required this.estado,
    required this.creado,
    DateTime? actualizado,
    this.bytesTransferidos = 0,
    this.dispositivo,
    this.detalle,
    this.rutaLocal,
  }) : actualizado = actualizado ?? creado;

  final String id;
  final DireccionTransferencia direccion;
  final String nombre;
  final String tipo;
  final int longitud;
  final String sha256;
  EstadoTransferencia estado;
  final DateTime creado;
  DateTime actualizado;
  int bytesTransferidos;
  String? dispositivo;
  String? detalle;

  /// Sólo para archivos recibidos completos: ruta privada del archivo final.
  String? rutaLocal;

  double get progreso =>
      longitud == 0 ? 0 : (bytesTransferidos / longitud).clamp(0, 1).toDouble();

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'direccion': direccion.name,
    'nombre': nombre,
    'tipo': tipo,
    'longitud': longitud,
    'sha256': sha256,
    'estado': estado.name,
    'creado': creado.toUtc().toIso8601String(),
    'actualizado': actualizado.toUtc().toIso8601String(),
    'bytes': bytesTransferidos,
    'dispositivo': dispositivo,
    'detalle': detalle,
    'ruta': rutaLocal,
  };

  static RegistroTransferencia fromJson(Map<String, Object?> json) =>
      RegistroTransferencia(
        id: json['id']! as String,
        direccion: DireccionTransferencia.values.byName(
          json['direccion']! as String,
        ),
        nombre: json['nombre']! as String,
        tipo: json['tipo']! as String,
        longitud: json['longitud']! as int,
        sha256: json['sha256']! as String,
        estado: EstadoTransferencia.values.byName(json['estado']! as String),
        creado: DateTime.parse(json['creado']! as String).toLocal(),
        actualizado: DateTime.parse(json['actualizado']! as String).toLocal(),
        bytesTransferidos: (json['bytes'] as int?) ?? 0,
        dispositivo: json['dispositivo'] as String?,
        detalle: json['detalle'] as String?,
        rutaLocal: json['ruta'] as String?,
      );
}

/// Historial persistente de enviados y recibidos.
class HistorialTransferencias {
  HistorialTransferencias({this.capacidad = 50});

  final int capacidad;
  final List<RegistroTransferencia> registros = <RegistroTransferencia>[];

  void agregar(RegistroTransferencia registro) {
    registros.removeWhere((r) => r.id == registro.id && r.direccion == registro.direccion);
    registros.insert(0, registro);
    while (registros.length > capacidad) {
      registros.removeLast();
    }
  }

  RegistroTransferencia? buscar(String id, DireccionTransferencia direccion) {
    for (final r in registros) {
      if (r.id == id && r.direccion == direccion) return r;
    }
    return null;
  }

  String serializar() =>
      jsonEncode(registros.map((r) => r.toJson()).toList());

  /// Restaura el historial. Una transferencia que estaba pendiente o en curso
  /// cuando la app se cerró **nunca** se convierte en completada: se marca
  /// como fallida por interrupción.
  void restaurar(String? json) {
    registros.clear();
    if (json == null || json.isEmpty) return;
    try {
      final lista = jsonDecode(json);
      if (lista is! List) return;
      for (final item in lista) {
        if (item is! Map<String, Object?>) continue;
        try {
          final registro = RegistroTransferencia.fromJson(item);
          if (!registro.estado.terminal) {
            registro.estado = EstadoTransferencia.fallido;
            registro.detalle = 'Interrumpida al cerrar la app';
            registro.rutaLocal = null;
          }
          if (registro.estado == EstadoTransferencia.completado &&
              registro.bytesTransferidos != registro.longitud) {
            registro.estado = EstadoTransferencia.fallido;
            registro.detalle = 'Registro incoherente';
          }
          registros.add(registro);
        } on Object {
          // Entrada corrupta: se ignora sin cerrar la app.
        }
      }
    } on FormatException {
      registros.clear();
    }
  }
}

/// Cola acotada de envíos pendientes.
class ColaEnvios<T> {
  ColaEnvios({this.capacidad = 5});

  final int capacidad;
  final List<T> _elementos = <T>[];

  List<T> get elementos => List<T>.unmodifiable(_elementos);
  bool get llena => _elementos.length >= capacidad;
  bool get vacia => _elementos.isEmpty;
  int get longitud => _elementos.length;

  /// Devuelve `false` si la cola ya alcanzó su capacidad.
  bool agregar(T elemento) {
    if (llena) return false;
    _elementos.add(elemento);
    return true;
  }

  T? tomar() => _elementos.isEmpty ? null : _elementos.removeAt(0);

  bool quitar(T elemento) => _elementos.remove(elemento);

  void limpiar() => _elementos.clear();
}
