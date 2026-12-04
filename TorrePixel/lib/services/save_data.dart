import 'package:shared_preferences/shared_preferences.dart';

/// Progreso del jugador guardado en el dispositivo: récord, monedas
/// acumuladas y aspectos comprados.
class SaveData {
  static const _kHighScore = 'torre_pixel_high_score';
  static const _kWallet = 'torre_pixel_wallet';
  static const _kOwned = 'torre_pixel_owned_skins';
  static const _kSelected = 'torre_pixel_selected_skin';

  int highScore = 0;
  int wallet = 0;
  Set<String> owned = {'clasico'};
  String selected = 'clasico';

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      highScore = prefs.getInt(_kHighScore) ?? 0;
      wallet = prefs.getInt(_kWallet) ?? 0;
      owned = {'clasico', ...?prefs.getStringList(_kOwned)};
      selected = prefs.getString(_kSelected) ?? 'clasico';
      if (!owned.contains(selected)) selected = 'clasico';
    } catch (_) {
      // Si no se puede leer, se empieza de cero.
    }
  }

  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kHighScore, highScore);
      await prefs.setInt(_kWallet, wallet);
      await prefs.setStringList(_kOwned, owned.toList());
      await prefs.setString(_kSelected, selected);
    } catch (_) {
      // Si falla el guardado, el juego sigue funcionando.
    }
  }
}
