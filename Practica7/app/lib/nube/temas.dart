import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tema Guinda IPN y Tema Azul ESCOM, cada uno en claro, oscuro o según el sistema.
enum Paleta { guindaIpn, azulEscom }

const guindaIpn = Color(0xFF6C1D45);
const azulEscom = Color(0xFF1B3F8B);

extension PaletaInfo on Paleta {
  String get nombre => this == Paleta.guindaIpn ? 'Guinda IPN' : 'Azul ESCOM';
  Color get color => this == Paleta.guindaIpn ? guindaIpn : azulEscom;
}

ThemeData construirTema(Paleta paleta, Brightness brillo) {
  final esquema = ColorScheme.fromSeed(
    seedColor: paleta.color,
    brightness: brillo,
    // "fidelity" conserva el color institucional como primario en modo claro.
    dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
  );
  return ThemeData(
    colorScheme: esquema,
    useMaterial3: true,
    appBarTheme: AppBarTheme(
      backgroundColor: brillo == Brightness.light ? paleta.color : esquema.surfaceContainer,
      foregroundColor: brillo == Brightness.light ? Colors.white : esquema.onSurface,
    ),
    // Pestañas legibles sobre la barra de color institucional.
    tabBarTheme: TabBarThemeData(
      labelColor: brillo == Brightness.light ? Colors.white : esquema.primary,
      unselectedLabelColor: brillo == Brightness.light ? Colors.white70 : esquema.onSurfaceVariant,
      indicatorColor: brillo == Brightness.light ? Colors.white : esquema.primary,
    ),
    // Áreas táctiles de al menos 48 dp.
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
  );
}

class TemaController extends ChangeNotifier {
  TemaController(this._prefs)
      : paleta = Paleta.values.asNameMap()[_prefs.getString('paleta')] ?? Paleta.guindaIpn,
        modo = ThemeMode.values.asNameMap()[_prefs.getString('modo')] ?? ThemeMode.system;

  final SharedPreferences _prefs;
  Paleta paleta;
  ThemeMode modo;

  ThemeData get claro => construirTema(paleta, Brightness.light);
  ThemeData get oscuro => construirTema(paleta, Brightness.dark);

  Future<void> cambiarPaleta(Paleta p) async {
    paleta = p;
    notifyListeners();
    await _prefs.setString('paleta', p.name);
  }

  Future<void> cambiarModo(ThemeMode m) async {
    modo = m;
    notifyListeners();
    await _prefs.setString('modo', m.name);
  }
}
