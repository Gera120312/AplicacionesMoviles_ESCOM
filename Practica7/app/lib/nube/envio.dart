import 'dart:math';

/// Modelo del borrador de envío del panel de administración (lógica pura, probada).
enum ModoEnvio { uno, varios, todos }

class Destinatario {
  const Destinatario({required this.uid, required this.nombre, required this.dispositivos});

  final String uid;
  final String nombre;
  final int dispositivos;

  factory Destinatario.desdeJson(Map<String, dynamic> j) => Destinatario(
        uid: j['uid'] as String,
        nombre: (j['displayName'] as String?)?.trim().isNotEmpty == true
            ? j['displayName'] as String
            : '(sin nombre)',
        dispositivos: (j['devices'] as num?)?.toInt() ?? 0,
      );
}

/// Genera un ID estable para la notificación. Se conserva mientras el borrador no cambie:
/// reintentar el envío con el mismo ID no duplica mensajes (el backend lo reconoce).
String nuevoIdAviso([Random? r]) {
  final rnd = r ?? Random.secure();
  const abc = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return 'av-${List.generate(20, (_) => abc[rnd.nextInt(abc.length)]).join()}';
}

class BorradorEnvio {
  BorradorEnvio({Random? random}) : _random = random, id = nuevoIdAviso(random);

  final Random? _random;
  String id;
  ModoEnvio modo = ModoEnvio.uno;
  final Set<String> seleccion = {};
  String titulo = '';
  String cuerpo = '';

  /// Cualquier cambio de contenido es un aviso distinto: nuevo ID.
  void cambiar(void Function(BorradorEnvio b) f) {
    f(this);
    id = nuevoIdAviso(_random);
  }

  String? validar() {
    if (titulo.trim().isEmpty || titulo.trim().length > 80) return 'El título debe tener de 1 a 80 caracteres.';
    if (cuerpo.trim().isEmpty || cuerpo.trim().length > 500) return 'El mensaje debe tener de 1 a 500 caracteres.';
    switch (modo) {
      case ModoEnvio.uno:
        if (seleccion.length != 1) return 'Elige exactamente un destinatario.';
      case ModoEnvio.varios:
        if (seleccion.length < 2) return 'Elige al menos dos destinatarios.';
      case ModoEnvio.todos:
        break;
    }
    return null;
  }

  Map<String, dynamic> aJson() => {
        'id': id,
        'title': titulo.trim(),
        'body': cuerpo.trim(),
        'mode': modo.name,
        'recipients': modo == ModoEnvio.todos ? <String>[] : (seleccion.toList()..sort()),
      };
}

/// Texto para el resultado por destinatario. "Aceptada" es aceptación de FCM, no lectura.
String describirEntrega(String estado) => switch (estado) {
      'aceptada' => 'Aceptada por FCM (no implica que se haya leído)',
      'sin_dispositivos' => 'Sin dispositivos registrados (queda en su bandeja)',
      'fallida' => 'Falló el envío; se puede reintentar',
      'pendiente' => 'Pendiente',
      _ => estado,
    };
