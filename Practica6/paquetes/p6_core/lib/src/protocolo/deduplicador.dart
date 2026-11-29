import 'dart:collection';

/// Recuerda identificadores ya procesados para que un mensaje repetido
/// (retransmisión, reconexión o error del transporte) no repita su efecto.
///
/// Mantiene una ventana acotada para no crecer sin límite.
class Deduplicador {
  Deduplicador({this.capacidad = 512});

  final int capacidad;
  final LinkedHashSet<String> _vistos = LinkedHashSet<String>();

  /// Devuelve `true` la primera vez que aparece la clave y `false` después.
  bool primeraVez(String clave) {
    if (_vistos.contains(clave)) return false;
    _vistos.add(clave);
    while (_vistos.length > capacidad) {
      _vistos.remove(_vistos.first);
    }
    return true;
  }

  bool visto(String clave) => _vistos.contains(clave);

  void limpiar() => _vistos.clear();

  int get tamano => _vistos.length;
}
