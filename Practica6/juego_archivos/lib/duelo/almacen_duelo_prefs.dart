import 'package:shared_preferences/shared_preferences.dart';

import 'sesion_duelo.dart';

class AlmacenDueloPrefs implements AlmacenDuelo {
  static const _clave = 'p6_duelo_bluetooth';

  @override
  Future<String?> leer() async => (await SharedPreferences.getInstance()).getString(_clave);

  @override
  Future<void> guardar(String? json) async {
    final prefs = await SharedPreferences.getInstance();
    if (json == null) {
      await prefs.remove(_clave);
    } else {
      await prefs.setString(_clave, json);
    }
  }
}
